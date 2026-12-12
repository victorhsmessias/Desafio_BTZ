import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart' show ButtonStyleButton, TextField;
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/app/router.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_input.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_item.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

import '../../../helpers/fake_network.dart';
import '../../../helpers/order_fixtures.dart';
import '../../../helpers/orders_test_app.dart';
import '../../../helpers/sync_test_setup.dart';

void main() {
  final now = DateTime.utc(2026, 12, 11, 15, 30);
  late AppDatabase db;
  late MockOrdersApi api;
  late MockCatalogApi catalog;

  setUpAll(() async {
    registerFallbackValue(OrderStatus.draft);
    registerFallbackValue(
      const OrderInput(
        customer: OrderCustomer(uuid: 'x', name: 'x'),
        items: [],
      ),
    );
    await initializeDateFormatting(Formatters.locale);
  });

  setUp(() {
    db = memoryDatabase();
    api = MockOrdersApi();
    catalog = MockCatalogApi();
    stubEmptyCatalog(catalog);
  });
  tearDown(() => db.close());

  Future<void> seedCatalog(WidgetTester tester) async {
    await tester.runAsync(() async {
      await db
          .into(db.customers)
          .insert(
            CustomersCompanion.insert(
              uuid: 'cust-1',
              name: 'Mercearia Dona Rosa Ltda',
              document: '67.890.123/0001-55',
              city: 'Cambé',
              state: 'PR',
              cachedAt: now,
            ),
          );
      for (final (uuid, sku, name, price, active) in [
        ('prod-1', 'CAFE-500', 'Café Torrado 500g', 1890, true),
        ('prod-2', 'FEIJ-1KG', 'Feijão Carioca 1kg', 849, true),
        ('prod-9', 'OLD-1', 'Produto Inativo', 500, false),
      ]) {
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                uuid: uuid,
                sku: sku,
                name: name,
                unit: 'UN',
                priceCents: price,
                active: Value(active),
                cachedAt: now,
              ),
            );
      }
    });
  }

  Future<void> pumpForm(
    WidgetTester tester, {
    String location = AppRoutes.newOrder,
    FakeNetwork? network,
  }) => pumpOrdersApp(
    tester,
    db: db,
    ordersApi: api,
    catalogApi: catalog,
    now: now,
    initialLocation: location,
    network: network,
  );

  Future<void> pickCustomer(WidgetTester tester) async {
    await tester.tap(find.text('Escolher cliente'));
    await settle(tester);
    await tester.tap(find.text('Mercearia Dona Rosa Ltda'));
    await settle(tester);
  }

  Future<void> addProduct(WidgetTester tester, String name) async {
    await tester.tap(find.text('Adicionar produto'));
    await settle(tester);
    await tester.tap(find.text(name));
    await settle(tester);
  }

  testWidgets('mostra o formulário vazio com total zero', (tester) async {
    await seedCatalog(tester);
    await pumpForm(tester);
    await settle(tester);

    expect(find.text('Novo pedido'), findsOneWidget);
    expect(find.text('Rascunho'), findsOneWidget);
    expect(find.text('CLIENTE'), findsOneWidget);
    expect(find.text('ITENS'), findsOneWidget);
    expect(find.text('0 de no máximo 100'), findsOneWidget);
    expect(find.text('OBSERVAÇÃO'), findsOneWidget);
    expect(find.text('Total estimado'), findsOneWidget);
    expect(find.text(Formatters.cents(0)), findsOneWidget);
    expect(find.text('Salvar pedido'), findsOneWidget);
  });

  testWidgets('salvar vazio mostra os erros e não chama a API', (tester) async {
    await seedCatalog(tester);
    await pumpForm(tester);
    await settle(tester);

    await tester.tap(find.text('Salvar pedido'));
    await settle(tester);

    expect(find.text('Escolha o cliente do pedido.'), findsOneWidget);
    expect(find.text('Adicione pelo menos um produto.'), findsOneWidget);
    verifyNever(() => api.create(any()));
  });

  testWidgets(
    'escolher cliente e produto, usar o stepper e salvar abre o detalhe',
    (tester) async {
      await seedCatalog(tester);
      const coffeeItem = OrderItem(
        productUuid: 'prod-1',
        productName: 'Café Torrado 500g',
        quantity: 2,
        unitPriceCents: 1890,
        totalCents: 3780,
        position: 1,
      );
      final created = orderDto(
        1,
        customerName: 'Mercearia Dona Rosa Ltda',
        totalCents: 3780,
        items: const [coffeeItem],
      );
      when(() => api.create(any())).thenAnswer((_) async => created);
      when(() => api.get('srv-1')).thenAnswer((_) async => created);

      await pumpForm(tester);
      await settle(tester);

      await pickCustomer(tester);
      expect(find.text('Mercearia Dona Rosa Ltda'), findsOneWidget);
      expect(find.text('67.890.123/0001-55 · Cambé, PR'), findsOneWidget);
      expect(find.text('Trocar'), findsOneWidget);

      await tester.tap(find.text('Adicionar produto'));
      await settle(tester);
      expect(find.text('Café Torrado 500g'), findsOneWidget);
      expect(find.text('Produto Inativo'), findsNothing);
      await tester.tap(find.text('Café Torrado 500g'));
      await settle(tester);

      expect(find.text('1 de no máximo 100'), findsOneWidget);
      expect(
        find.text('CAFE-500 · ${Formatters.cents(1890)}/un'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Aumentar Café Torrado 500g'));
      await settle(tester);

      expect(find.text(Formatters.cents(3780)), findsNWidgets(2));
      expect(find.text('1 produto · 2 unidades'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Ex.: entregar pela manhã'),
        'Cliente pediu nota com CNPJ da matriz.',
      );
      await settle(tester);
      expect(find.text('38/1000'), findsOneWidget);

      await tester.tap(find.text('Salvar pedido'));
      await settle(tester);

      final input =
          verify(() => api.create(captureAny())).captured.single as OrderInput;
      expect(input.customer.uuid, 'cust-1');
      expect(input.notes, 'Cliente pediu nota com CNPJ da matriz.');
      expect(input.items.single.productUuid, 'prod-1');
      expect(input.items.single.quantity, 2);

      expect(find.text('Pedido criado.'), findsOneWidget);
      expect(find.text('Pedido'), findsOneWidget);
      expect(find.text('Enviar pedido'), findsOneWidget);
    },
  );

  testWidgets(
    'recusa do servidor (422): o pedido fica salvo e o detalhe mostra '
    'o motivo',
    (tester) async {
      await seedCatalog(tester);
      when(() => api.create(any())).thenThrow(
        const ApiException(
          kind: ApiErrorKind.http,
          statusCode: 422,
          message: 'Dados inválidos.',
          fieldErrors: {
            'items.0.product_uuid': ['O produto selecionado está inativo.'],
          },
        ),
      );

      await pumpForm(tester);
      await settle(tester);
      await pickCustomer(tester);
      await addProduct(tester, 'Café Torrado 500g');
      await tester.tap(find.text('Salvar pedido'));
      await settle(tester);

      expect(find.text('Editar'), findsOneWidget);
      expect(find.text('Não foi possível sincronizar'), findsOneWidget);
      bool enabled(String label) => tester
          .widget<ButtonStyleButton>(
            find.ancestor(
              of: find.text(label),
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            ),
          )
          .enabled;
      expect(enabled('Editar'), isTrue);
      expect(enabled('Enviar pedido'), isFalse);
      expect(
        find.textContaining('O produto selecionado está inativo.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('offline: mostra a faixa, salva no aparelho e avisa', (
    tester,
  ) async {
    await seedCatalog(tester);
    await pumpForm(tester, network: FakeNetwork(up: false));
    await settle(tester);
    expect(
      find.text('Sem conexão · o pedido será salvo no aparelho'),
      findsOneWidget,
    );

    await pickCustomer(tester);
    await addProduct(tester, 'Café Torrado 500g');
    await tester.tap(find.text('Salvar pedido'));
    await settle(tester, frames: 20);

    verifyNever(() => api.create(any()));
    expect(
      find.text(
        'Pedido salvo no aparelho. Será enviado quando houver internet.',
      ),
      findsOneWidget,
    );
    expect(find.text('Salvo no aparelho'), findsOneWidget);
    expect(find.text('Pendente'), findsOneWidget);
    expect(find.text('Café Torrado 500g'), findsOneWidget);
  });

  testWidgets('no 1, o − vira lixeira e remove o item com "Desfazer"', (
    tester,
  ) async {
    await seedCatalog(tester);
    await pumpForm(tester);
    await settle(tester);
    await addProduct(tester, 'Café Torrado 500g');

    await tester.tap(find.byTooltip('Remover Café Torrado 500g'));
    await settle(tester);

    expect(find.text('0 de no máximo 100'), findsOneWidget);
    expect(find.text('Café Torrado 500g removido.'), findsOneWidget);

    await tester.tap(find.text('Desfazer'));
    await settle(tester);

    expect(find.text('1 de no máximo 100'), findsOneWidget);
  });

  testWidgets('fechar com alterações pede confirmação', (tester) async {
    await seedCatalog(tester);
    await pumpForm(tester);
    await settle(tester);
    await addProduct(tester, 'Café Torrado 500g');

    await tester.tap(find.byTooltip('Fechar'));
    await settle(tester);
    expect(find.text('Descartar alterações?'), findsOneWidget);

    await tester.tap(find.text('Continuar editando'));
    await settle(tester);
    expect(find.text('Novo pedido'), findsOneWidget);
  });

  testWidgets('editar abre preenchido com o rascunho em cache', (tester) async {
    await seedCatalog(tester);
    await tester.runAsync(() async {
      final seedApi = MockOrdersApi();
      final dto = orderDto(
        1,
        customerName: 'Mercearia Dona Rosa Ltda',
        items: const [coffee],
      );
      when(
        () => seedApi.list(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) async => pageOf([dto]));
      when(() => seedApi.get('srv-1')).thenAnswer((_) async => dto);
      final repository = ordersRepository(api: seedApi, db: db);
      await repository.fetchPage(ownerUuid: seller.uuid, page: 1);
      await repository.fetchDetail(ownerUuid: seller.uuid, localId: 'local-1');
    });

    await pumpForm(tester, location: AppRoutes.editOrderPath('local-1'));
    await settle(tester);

    expect(find.text('Editar pedido'), findsOneWidget);
    expect(find.text('Mercearia Dona Rosa Ltda'), findsOneWidget);
    expect(find.text('Café Torrado 500g'), findsOneWidget);
    expect(find.text('Pedido 1'), findsOneWidget);
    expect(find.text(Formatters.cents(22680)), findsNWidgets(2));
  });
}
