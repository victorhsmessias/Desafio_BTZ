import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart' show Column, TextField;
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/app/router.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_envelope.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/sync/sync_status.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';
import 'package:pedidos_em_campo/features/catalog/domain/product.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_input.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_item.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_detail_page.dart';

import '../../../helpers/conflict_fixtures.dart';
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

  testWidgets(
    'cartão do cliente: o leitor de tela anuncia um botão, com a dica '
    'de trocar',
    (tester) async {
      final semantics = tester.ensureSemantics();
      FinderBase<SemanticsNode> announced(String name) =>
          find.semantics.byPredicate(
            (node) =>
                !node.isMergedIntoParent &&
                node.getSemanticsData().label.startsWith(name),
          );
      await seedCatalog(tester);
      await pumpForm(tester);
      await settle(tester);
      expect(
        announced('Escolher cliente'),
        isSemantics(isButton: true, hasTapAction: true, hint: ''),
      );

      await pickCustomer(tester);

      expect(
        announced('Mercearia Dona Rosa Ltda'),
        isSemantics(
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
          hint: 'Toque para trocar o cliente',
        ),
      );
      semantics.dispose();
    },
  );

  for (final (state, typed) in [
    ('vazia', ''),
    ('preenchida', 'Entregar pela manhã'),
  ]) {
    testWidgets('observação $state: o rótulo fica no próprio nó do campo de '
        'texto', (tester) async {
      final semantics = tester.ensureSemantics();
      await seedCatalog(tester);
      await pumpForm(tester);
      await settle(tester);
      await tester.enterText(find.byType(TextField), typed);
      await settle(tester);

      final field = find.semantics.byFlag(SemanticsFlag.isTextField);
      expect(field, findsOne);
      final node = field.evaluate().single;
      expect(node.label.split('\n').first, 'Observação');
      expect(node.value, typed);
      expect(
        find.semantics.byPredicate(
          (node) => node.label.split('\n').contains('Observação'),
        ),
        findsOne,
      );
      semantics.dispose();
    });
  }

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
    'recusa do servidor (422): o pedido fica salvo em conflito e o detalhe '
    'mostra o motivo',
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

      expect(find.byType(OrderDetailPage), findsOneWidget);
      expect(find.text('Conflito com o servidor'), findsOneWidget);
      expect(find.text('Resolver conflito'), findsOneWidget);
      expect(find.text('Editar'), findsNothing);
      expect(find.text('Enviar pedido'), findsNothing);
      final row = await tester.runAsync(() => db.select(db.orders).getSingle());
      expect(row!.syncStatus, SyncStatus.conflict);
      expect(row.conflictReason, 'invalid');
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

  group('pedido em conflito', () {
    const twoItems = OrderInput(
      customer: OrderCustomer(uuid: 'cust-1', name: 'Mercearia Dona Rosa Ltda'),
      notes: 'Entregar cedo',
      items: [
        OrderLineInput(
          productUuid: 'prod-1',
          productName: 'Café Torrado 500g',
          quantity: 2,
          unitPriceCents: 1890,
        ),
        OrderLineInput(
          productUuid: 'prod-2',
          productName: 'Feijão Carioca 1kg',
          quantity: 5,
          unitPriceCents: 849,
        ),
      ],
    );

    Future<String> seedRefused(WidgetTester tester) async {
      await seedCatalog(tester);
      final localId = await tester.runAsync(
        () => seedRefusedCreate(
          db,
          input: twoItems,
          fields: const {
            'items.1.product_uuid': ['O produto foi desativado.'],
          },
        ),
      );
      return localId!;
    }

    Finder lineOf(String product) =>
        find.ancestor(of: find.text(product), matching: find.byType(Column));

    testWidgets('recusado na validação: abre com o erro na linha do item certo '
        'e atualiza o catálogo', (tester) async {
      final localId = await seedRefused(tester);
      await pumpForm(tester, location: AppRoutes.editOrderPath(localId));
      await settle(tester);

      expect(find.text('O servidor recusou o pedido'), findsOneWidget);
      expect(find.text('O produto foi desativado.'), findsOneWidget);
      expect(
        find.descendant(
          of: lineOf('Feijão Carioca 1kg').first,
          matching: find.text('O produto foi desativado.'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: lineOf('Café Torrado 500g').first,
          matching: find.text('O produto foi desativado.'),
        ),
        findsNothing,
      );
      verify(() => catalog.products(page: any(named: 'page')))
          .called(greaterThanOrEqualTo(1));
      verifyNever(() => api.create(any()));
    });

    testWidgets('mexer no item limpa o erro dele, e salvar a correção envia o '
        'pedido', (tester) async {
      final localId = await seedRefused(tester);
      when(() => api.create(any())).thenAnswer((_) async => orderDto(1));
      when(
        () => api.list(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) async => pageOf([orderDto(1)]));
      await pumpForm(tester, location: AppRoutes.editOrderPath(localId));
      await settle(tester);

      await tester.tap(find.byTooltip('Diminuir Feijão Carioca 1kg'));
      await settle(tester);
      expect(find.text('O produto foi desativado.'), findsNothing);

      await tester.tap(find.text('Salvar pedido'));
      await settle(tester);

      final input =
          verify(() => api.create(captureAny())).captured.single as OrderInput;
      expect(input.items.map((i) => i.quantity), [2, 4]);
      final row = await tester.runAsync(() => db.select(db.orders).getSingle());
      expect(row!.syncStatus, SyncStatus.synced);
      expect(row.localId, localId);
      expect(row.conflictReason, isNull);
    });

    testWidgets('salvar a correção sem rede: volta a pendente, na fila e sem '
        'conflito', (tester) async {
      final localId = await seedRefused(tester);
      await pumpForm(
        tester,
        location: AppRoutes.editOrderPath(localId),
        network: FakeNetwork(up: false),
      );
      await settle(tester);

      await tester.tap(find.byTooltip('Aumentar Feijão Carioca 1kg'));
      await settle(tester);
      await tester.tap(find.text('Salvar pedido'));
      await settle(tester);

      final (row, item) = (await tester.runAsync(
        () async => (
          await db.select(db.orders).getSingle(),
          await db.select(db.syncQueue).getSingle(),
        ),
      ))!;
      expect(row.syncStatus, SyncStatus.pending);
      expect(row.conflictReason, isNull);
      expect(row.conflictServerJson, isNull);
      expect(row.lastError, isNull);
      expect(item.operation, SyncOperation.create);
      expect(item.lastError, isNull);
      expect(item.attempts, 0);
      verifyNever(() => api.create(any()));
    });

    testWidgets('já marcado como enviado no aparelho, também abre para '
        'correção', (tester) async {
      await seedCatalog(tester);
      final localId = (await tester.runAsync(
        () => seedConflict(
          db,
          base: orderDto(1, items: const [coffee]),
          change: (r, id) async {
            await r.updateOrder(
              ownerUuid: seller.uuid,
              localId: id,
              input: coffeeInput(2),
            );
            await r.changeStatus(
              ownerUuid: seller.uuid,
              localId: id,
              target: OrderStatus.sent,
            );
          },
          error: httpError(
            422,
            fields: const {
              'notes': ['Observação inválida.'],
            },
          ),
          server: orderDto(1, items: const [coffee]),
        ),
      ))!;
      await pumpForm(tester, location: AppRoutes.editOrderPath(localId));
      await settle(tester);

      expect(find.text('Salvar pedido'), findsOneWidget);
      expect(find.text('Observação inválida.'), findsOneWidget);
    });

    testWidgets('produto inativado no servidor fica marcado quando o catálogo '
        'termina de atualizar', (tester) async {
      final localId = await seedRefused(tester);
      const meta = PageMeta(
        currentPage: 1,
        perPage: 100,
        total: 2,
        lastPage: 1,
      );
      when(() => catalog.products(page: any(named: 'page'))).thenAnswer(
        (_) async => const Paged(
          items: [
            Product(
              uuid: 'prod-1',
              sku: 'CAFE-500',
              name: 'Café Torrado 500g',
              unit: ProductUnit.un,
              priceCents: 1890,
              active: true,
            ),
            Product(
              uuid: 'prod-2',
              sku: 'FEIJ-1KG',
              name: 'Feijão Carioca 1kg',
              unit: ProductUnit.un,
              priceCents: 849,
              active: false,
            ),
          ],
          meta: meta,
        ),
      );
      await pumpForm(tester, location: AppRoutes.editOrderPath(localId));
      await settle(tester, frames: 20);

      await tester.tap(find.byTooltip('Diminuir Feijão Carioca 1kg'));
      await settle(tester);
      await tester.tap(find.text('Salvar pedido'));
      await settle(tester);

      verifyNever(() => api.create(any()));
      expect(find.text('Salvar pedido'), findsOneWidget);
    });

    testWidgets('conflito que surge com o formulário aberto: salvar guarda o '
        'que foi digitado e abre a tela de conflito', (tester) async {
      await seedCatalog(tester);
      final base = orderDto(1, items: const [coffee]);
      final server = orderDto(1, version: 2, items: const [sugar]);
      when(() => api.get('srv-1')).thenAnswer((_) async => base);
      final localId = (await tester.runAsync(() async {
        when(
          () => api.list(
            page: any(named: 'page'),
            perPage: any(named: 'perPage'),
            status: any(named: 'status'),
          ),
        ).thenAnswer((_) async => pageOf([base]));
        final repository = ordersRepository(api: api, db: db);
        await repository.fetchPage(ownerUuid: seller.uuid, page: 1);
        final row = await db.select(db.orders).getSingle();
        await repository.fetchDetail(
          ownerUuid: seller.uuid,
          localId: row.localId,
        );
        return row.localId;
      }))!;
      await pumpForm(tester, location: AppRoutes.editOrderPath(localId));
      await settle(tester);
      await tester.tap(find.byTooltip('Aumentar Café Torrado 500g'));
      await settle(tester);

      var inConflict = false;
      unawaited(
        seedConflict(
          db,
          base: base,
          change: (r, id) => r.updateOrder(
            ownerUuid: seller.uuid,
            localId: id,
            input: coffeeInput(2),
          ),
          error: httpError(409),
          server: server,
        ).then((_) => inConflict = true),
      );
      await settle(tester, frames: 40);
      expect(inConflict, isTrue);
      await settle(tester);
      await tester.tap(find.text('Salvar pedido'));
      await settle(tester, frames: 20);

      expect(find.text('Resolver conflito'), findsOneWidget);
      expect(
        find.text(
          'Alterações salvas no aparelho. Resolva o conflito para enviar.',
        ),
        findsOneWidget,
      );
      final (row, item) = (await tester.runAsync(
        () async => (
          await db.select(db.orders).getSingle(),
          await db.select(db.orderItems).getSingle(),
        ),
      ))!;
      expect(row.syncStatus, SyncStatus.conflict);
      expect(item.quantity, coffee.quantity + 1);
    });

    for (final (name, error, server) in [
      (
        'mudou no servidor',
        httpError(409),
        orderDto(1, version: 2, items: const [sugar]),
      ),
      ('excluído no servidor', httpError(404), null),
    ]) {
      testWidgets('$name: não abre para edição e pede para resolver '
          'antes', (tester) async {
        await seedCatalog(tester);
        final localId = (await tester.runAsync(
          () => seedConflict(
            db,
            base: orderDto(1, items: const [coffee]),
            change: (r, id) => r.updateOrder(
              ownerUuid: seller.uuid,
              localId: id,
              input: coffeeInput(2),
            ),
            error: error,
            server: server,
          ),
        ))!;
        await pumpForm(tester, location: AppRoutes.editOrderPath(localId));
        await settle(tester);

        expect(find.text('Salvar pedido'), findsNothing);
        expect(
          find.text(
            'Este pedido está em conflito com o servidor. Resolva o conflito '
            'antes de continuar.',
          ),
          findsOneWidget,
        );
      });
    }
  });
}
