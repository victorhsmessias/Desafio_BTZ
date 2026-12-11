import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/app/router.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/orders_page.dart';

import '../../../helpers/order_fixtures.dart';
import '../../../helpers/orders_test_app.dart';

const _networkError = ApiException(kind: ApiErrorKind.network);
const _notFound = ApiException(kind: ApiErrorKind.http, statusCode: 404);

/// Total do pedido com [coffee] e [sugar] (22680 + 4392).
const _total = 27072;

void main() {
  final now = DateTime.utc(2026, 12, 11, 15, 30);
  late AppDatabase db;
  late MockOrdersApi api;
  late MockCatalogApi catalog;

  setUpAll(() async {
    registerFallbackValue(OrderStatus.draft);
    await initializeDateFormatting(Formatters.locale);
  });

  setUp(() {
    db = memoryDatabase();
    api = MockOrdersApi();
    catalog = MockCatalogApi();
    stubEmptyCatalog(catalog);
  });
  tearDown(() => db.close());

  OrderDto withItems() =>
      orderDto(1, totalCents: _total, items: const [coffee, sugar]);

  /// Grava no banco o pedido `srv-1` (`local-1`) como veio da lista; com
  /// [itemsCached], também o detalhe com os itens. Grava ainda o cliente e
  /// os produtos no cache do catálogo.
  Future<void> seed(WidgetTester tester, {bool itemsCached = false}) async {
    await tester.runAsync(() async {
      final seedApi = MockOrdersApi();
      when(
        () => seedApi.list(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) async => pageOf([orderDto(1, totalCents: _total)]));
      when(() => seedApi.get('srv-1')).thenAnswer((_) async => withItems());
      final repository = OrdersRepository(
        api: seedApi,
        db: db,
        newId: sequentialIds(),
      );
      await repository.fetchPage(ownerUuid: seller.uuid, page: 1);
      if (itemsCached) {
        await repository.fetchDetail(
          ownerUuid: seller.uuid,
          localId: 'local-1',
        );
      }

      await db
          .into(db.customers)
          .insert(
            CustomersCompanion.insert(
              uuid: 'cust-1',
              name: 'Cliente 1 Ltda',
              document: '11.222.333/0001-01',
              city: 'Londrina',
              state: 'PR',
              cachedAt: now,
            ),
          );
      for (final (uuid, sku, name) in [
        ('prod-1', 'CAF-500', 'Café Torrado 500g'),
        ('prod-2', 'ACU-1KG', 'Açúcar Refinado 1kg'),
      ]) {
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                uuid: uuid,
                sku: sku,
                name: name,
                unit: 'un',
                priceCents: 1000,
                cachedAt: now,
              ),
            );
      }
    });
  }

  Future<void> pumpDetail(WidgetTester tester, {String localId = 'local-1'}) =>
      pumpOrdersApp(
        tester,
        db: db,
        ordersApi: api,
        catalogApi: catalog,
        now: now,
        initialLocation: AppRoutes.orderDetailPath(localId),
      );

  testWidgets(
    'mostra itens com "SKU · qtd × preço", cidade/UF do cliente, observação '
    'e total',
    (tester) async {
      await seed(tester);
      when(() => api.get('srv-1')).thenAnswer((_) async => withItems());

      await pumpDetail(tester);
      await settle(tester);

      expect(find.text('Pedido'), findsOneWidget);
      expect(find.text('Cliente 1 Ltda'), findsOneWidget);
      expect(find.text('11.222.333/0001-01 · Londrina, PR'), findsOneWidget);
      expect(find.text('Rascunho'), findsOneWidget);

      expect(find.text('Itens'), findsOneWidget);
      expect(find.text('2 produtos · 20 un.'), findsOneWidget);
      expect(find.text('Café Torrado 500g'), findsOneWidget);
      expect(
        find.text('CAF-500 · 12 × ${Formatters.cents(1890)}'),
        findsOneWidget,
      );
      expect(find.text(Formatters.cents(22680)), findsOneWidget);
      expect(find.text('Açúcar Refinado 1kg'), findsOneWidget);
      expect(
        find.text('ACU-1KG · 8 × ${Formatters.cents(549)}'),
        findsOneWidget,
      );
      expect(find.text(Formatters.cents(4392)), findsOneWidget);

      expect(find.text('OBSERVAÇÃO'), findsOneWidget);
      expect(find.text('Pedido 1'), findsOneWidget);

      expect(find.text('Total'), findsOneWidget);
      expect(find.text(Formatters.cents(_total)), findsOneWidget);
      expect(find.textContaining('Bia Vendedora'), findsOneWidget);
    },
  );

  testWidgets('enquanto baixa os itens mostra o skeleton dos itens', (
    tester,
  ) async {
    await seed(tester);
    final detail = Completer<OrderDto>();
    when(() => api.get('srv-1')).thenAnswer((_) => detail.future);

    await pumpDetail(tester);
    await settle(tester, frames: 3);

    expect(find.text('Cliente 1 Ltda'), findsOneWidget);
    expect(find.bySemanticsLabel('Carregando itens'), findsOneWidget);
    expect(find.text('Café Torrado 500g'), findsNothing);

    detail.complete(withItems());
    await settle(tester);

    expect(find.bySemanticsLabel('Carregando itens'), findsNothing);
    expect(find.text('Café Torrado 500g'), findsOneWidget);
  });

  testWidgets(
    'itens não baixados e sem rede mostra o erro e "Tentar de novo" refaz a '
    'busca',
    (tester) async {
      await seed(tester);
      var calls = 0;
      when(() => api.get('srv-1')).thenAnswer((_) async {
        if (calls++ == 0) throw _networkError;
        return withItems();
      });

      await pumpDetail(tester);
      await settle(tester);

      expect(find.text('Não foi possível carregar os itens'), findsOneWidget);
      expect(find.text('Cliente 1 Ltda'), findsOneWidget);
      expect(find.text(Formatters.cents(_total)), findsOneWidget);
      // Sem itens no aparelho não há o que mostrar: não é só um aviso.
      expect(
        find.text(
          'Não foi possível atualizar. Mostrando o pedido salvo no aparelho.',
        ),
        findsNothing,
      );

      await tester.tap(find.text('Tentar de novo'));
      await settle(tester);

      expect(find.text('Não foi possível carregar os itens'), findsNothing);
      expect(find.text('Café Torrado 500g'), findsOneWidget);
      expect(find.text('Açúcar Refinado 1kg'), findsOneWidget);
      verify(() => api.get('srv-1')).called(2);
    },
  );

  /// Itens em cache e `GET /orders/{uuid}` falhando depois de [latency]
  /// (`null` = falha imediata, antes de o banco responder).
  Future<void> fetchFailsWithCache(
    WidgetTester tester, {
    required Duration? latency,
  }) async {
    await seed(tester, itemsCached: true);
    when(() => api.get('srv-1')).thenAnswer((_) async {
      if (latency != null) await Future<void>.delayed(latency);
      throw _networkError;
    });

    await pumpDetail(tester);
    await settle(tester);

    expect(find.text('Café Torrado 500g'), findsOneWidget);
    expect(find.text('Não foi possível carregar os itens'), findsNothing);
    expect(
      find.text(
        'Não foi possível atualizar. Mostrando o pedido salvo no aparelho.',
      ),
      findsOneWidget,
    );
  }

  testWidgets(
    'com os itens em cache, a falha da rede mostra o pedido e avisa por '
    'snackbar',
    (tester) =>
        fetchFailsWithCache(tester, latency: const Duration(milliseconds: 100)),
  );

  testWidgets(
    'com os itens em cache, a falha imediata da rede (antes do banco '
    'responder) também avisa por snackbar',
    (tester) => fetchFailsWithCache(tester, latency: null),
  );

  testWidgets(
    '404 mostra "Pedido não encontrado", remove o pedido e volta para a lista',
    (tester) async {
      await seed(tester);
      when(() => api.get('srv-1')).thenAnswer((_) async => throw _notFound);
      when(
        () => api.list(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) async => pageOf(const []));

      await pumpDetail(tester);
      await settle(tester);

      expect(find.text('Pedido não encontrado'), findsOneWidget);
      expect(
        find.text('Ele pode ter sido excluído no servidor.'),
        findsOneWidget,
      );
      final remaining = await tester.runAsync(() => db.select(db.orders).get());
      expect(remaining, isEmpty);

      await tester.tap(find.text('Voltar para a lista'));
      await settle(tester);

      expect(find.byType(OrdersPage), findsOneWidget);
    },
  );

  testWidgets(
    'pedido que não está no aparelho mostra "Pedido não encontrado" sem chamar '
    'a API',
    (tester) async {
      await pumpDetail(tester, localId: 'nao-existe');
      await settle(tester);

      expect(find.text('Pedido não encontrado'), findsOneWidget);
      expect(
        find.text('Ele pode ter sido excluído no servidor.'),
        findsOneWidget,
      );
      verifyNever(() => api.get(any()));
    },
  );
}
