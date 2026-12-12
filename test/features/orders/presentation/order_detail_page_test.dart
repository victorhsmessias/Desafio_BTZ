import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart' show ButtonStyleButton;
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/app/router.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_failures.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_error_messages.dart';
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

  OrderDto withItems({
    OrderStatus status = OrderStatus.draft,
    int version = 1,
  }) => orderDto(
    1,
    status: status,
    version: version,
    totalCents: _total,
    items: const [coffee, sugar],
  );

  /// Grava no banco o pedido `srv-1` (`local-1`) como veio da lista; com
  /// [itemsCached], também o detalhe com os itens. Grava ainda o cliente e
  /// os produtos no cache do catálogo. [owner] é o usuário logado dono do
  /// cache.
  Future<void> seed(
    WidgetTester tester, {
    bool itemsCached = false,
    OrderStatus status = OrderStatus.draft,
    AuthUser owner = seller,
  }) async {
    await tester.runAsync(() async {
      final seedApi = MockOrdersApi();
      when(
        () => seedApi.list(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).thenAnswer(
        (_) async => pageOf([orderDto(1, status: status, totalCents: _total)]),
      );
      when(() => seedApi.get('srv-1'))
          .thenAnswer((_) async => withItems(status: status));
      final repository = OrdersRepository(
        api: seedApi,
        db: db,
        newId: sequentialIds(),
      );
      await repository.fetchPage(ownerUuid: owner.uuid, page: 1);
      if (itemsCached) {
        await repository.fetchDetail(ownerUuid: owner.uuid, localId: 'local-1');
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

  Future<void> pumpDetail(
    WidgetTester tester, {
    String localId = 'local-1',
    AuthUser user = seller,
  }) => pumpOrdersApp(
    tester,
    db: db,
    ordersApi: api,
    catalogApi: catalog,
    now: now,
    user: user,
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

  group('ações', () {
    /// Botão (Outlined/Filled) com o rótulo [label].
    Finder button(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );

    bool isEnabled(WidgetTester tester, String label) =>
        tester.widget<ButtonStyleButton>(button(label)).enabled;

    testWidgets(
      'vendedor com rascunho vê "Editar" e "Enviar pedido" habilitados e não '
      'vê "Faturar pedido"',
      (tester) async {
        await seed(tester, itemsCached: true);
        when(() => api.get('srv-1')).thenAnswer((_) async => withItems());

        await pumpDetail(tester);
        await settle(tester);

        expect(button('Editar'), findsOneWidget);
        expect(button('Enviar pedido'), findsOneWidget);
        expect(isEnabled(tester, 'Editar'), isTrue);
        expect(isEnabled(tester, 'Enviar pedido'), isTrue);
        expect(find.text('Faturar pedido'), findsNothing);
        expect(find.byTooltip('Mais opções'), findsOneWidget);
      },
    );

    testWidgets('admin com pedido enviado vê só "Faturar pedido"', (
      tester,
    ) async {
      await seed(
        tester,
        itemsCached: true,
        status: OrderStatus.sent,
        owner: admin,
      );
      when(() => api.get('srv-1'))
          .thenAnswer((_) async => withItems(status: OrderStatus.sent));

      await pumpDetail(tester, user: admin);
      await settle(tester);

      expect(find.text('Enviado'), findsOneWidget);
      expect(button('Faturar pedido'), findsOneWidget);
      expect(isEnabled(tester, 'Faturar pedido'), isTrue);
      expect(find.text('Editar'), findsNothing);
      expect(find.text('Enviar pedido'), findsNothing);
      expect(find.byTooltip('Mais opções'), findsNothing);
    });

    testWidgets(
      'vendedor com pedido enviado não vê nenhum botão de ação, só o total',
      (tester) async {
        await seed(tester, itemsCached: true, status: OrderStatus.sent);
        when(() => api.get('srv-1'))
            .thenAnswer((_) async => withItems(status: OrderStatus.sent));

        await pumpDetail(tester);
        await settle(tester);

        expect(find.text('Enviado'), findsOneWidget);
        expect(find.text('Total'), findsOneWidget);
        expect(find.text('Editar'), findsNothing);
        expect(find.text('Enviar pedido'), findsNothing);
        expect(find.text('Faturar pedido'), findsNothing);
        expect(find.byTooltip('Mais opções'), findsNothing);
      },
    );

    testWidgets(
      '"Editar" fica desabilitado quando os itens não estão no aparelho',
      (tester) async {
        await seed(tester);
        when(() => api.get('srv-1'))
            .thenAnswer((_) async => throw _networkError);

        await pumpDetail(tester);
        await settle(tester);

        expect(find.text('Não foi possível carregar os itens'), findsOneWidget);
        expect(button('Editar'), findsOneWidget);
        expect(isEnabled(tester, 'Editar'), isFalse);
        // Enviar não depende dos itens.
        expect(isEnabled(tester, 'Enviar pedido'), isTrue);
      },
    );

    testWidgets(
      '"Enviar pedido" confirma, chama a API com a version e mostra "Enviado"',
      (tester) async {
        await seed(tester, itemsCached: true);
        when(() => api.get('srv-1')).thenAnswer((_) async => withItems());
        when(() => api.changeStatus('srv-1', OrderStatus.sent, version: 1))
            .thenAnswer(
              (_) async => withItems(status: OrderStatus.sent, version: 2),
            );

        await pumpDetail(tester);
        await settle(tester);
        expect(find.text('Rascunho'), findsOneWidget);

        await tester.tap(find.text('Enviar pedido'));
        await settle(tester);

        expect(find.text('Enviar pedido?'), findsOneWidget);
        verifyNever(
          () => api.changeStatus(any(), any(), version: any(named: 'version')),
        );

        await tester.tap(find.text('Enviar'));
        await settle(tester);

        verify(() => api.changeStatus('srv-1', OrderStatus.sent, version: 1))
            .called(1);
        expect(find.text('Enviar pedido?'), findsNothing);
        expect(find.text('Enviado'), findsOneWidget);
        expect(find.text('Rascunho'), findsNothing);
        expect(find.text('Pedido enviado.'), findsOneWidget);
        // Enviado: o vendedor não tem mais ações.
        expect(find.text('Enviar pedido'), findsNothing);
        expect(find.text('Editar'), findsNothing);

        final row = await tester.runAsync(
          () => db.select(db.orders).getSingle(),
        );
        expect(row!.status, OrderStatus.sent);
        expect(row.version, 2);
      },
    );

    testWidgets('"Cancelar" no diálogo de envio não chama a API', (
      tester,
    ) async {
      await seed(tester, itemsCached: true);
      when(() => api.get('srv-1')).thenAnswer((_) async => withItems());

      await pumpDetail(tester);
      await settle(tester);

      await tester.tap(find.text('Enviar pedido'));
      await settle(tester);
      await tester.tap(find.text('Cancelar'));
      await settle(tester);

      expect(find.text('Enviar pedido?'), findsNothing);
      expect(find.text('Rascunho'), findsOneWidget);
      verifyNever(
        () => api.changeStatus(any(), any(), version: any(named: 'version')),
      );
    });

    testWidgets(
      '409 ao enviar mostra a mensagem de conflito e a versão do servidor',
      (tester) async {
        await seed(tester, itemsCached: true);
        var gets = 0;
        // Primeira leitura (abertura): versão 1; releitura após o 409: o
        // pedido mudou no servidor (versão 2, ainda rascunho → E35).
        when(() => api.get('srv-1')).thenAnswer(
          (_) async => gets++ == 0 ? withItems() : withItems(version: 2),
        );
        when(() => api.changeStatus('srv-1', OrderStatus.sent, version: 1))
            .thenThrow(
              const ApiException(
                kind: ApiErrorKind.http,
                statusCode: 409,
                message: 'Versão desatualizada.',
              ),
            );

        await pumpDetail(tester);
        await settle(tester);

        await tester.tap(find.text('Enviar pedido'));
        await settle(tester);
        await tester.tap(find.text('Enviar'));
        await settle(tester);

        expect(
          find.text(
            orderErrorMessage(
              const OrderConflictException(
                localId: 'local-1',
                kind: OrderConflictKind.staleVersion,
              ),
            ),
          ),
          findsOneWidget,
        );
        expect(find.text('Pedido enviado.'), findsNothing);
        expect(find.text('Rascunho'), findsOneWidget);
        // As ações voltam a ficar disponíveis.
        expect(isEnabled(tester, 'Enviar pedido'), isTrue);

        final row = await tester.runAsync(
          () => db.select(db.orders).getSingle(),
        );
        expect(row!.version, 2);
      },
    );

    testWidgets('admin fatura o pedido enviado: confirma, chama a API e mostra '
        '"Faturado"', (tester) async {
      await seed(
        tester,
        itemsCached: true,
        status: OrderStatus.sent,
        owner: admin,
      );
      when(() => api.get('srv-1'))
          .thenAnswer((_) async => withItems(status: OrderStatus.sent));
      when(() => api.changeStatus('srv-1', OrderStatus.invoiced, version: 1))
          .thenAnswer(
            (_) async => withItems(status: OrderStatus.invoiced, version: 2),
          );

      await pumpDetail(tester, user: admin);
      await settle(tester);

      await tester.tap(find.text('Faturar pedido'));
      await settle(tester);
      expect(find.text('Faturar pedido?'), findsOneWidget);

      await tester.tap(find.text('Faturar'));
      await settle(tester);

      verify(() => api.changeStatus('srv-1', OrderStatus.invoiced, version: 1))
          .called(1);
      expect(find.text('Faturado'), findsOneWidget);
      expect(find.text('Pedido faturado.'), findsOneWidget);
      expect(find.text('Faturar pedido'), findsNothing);
    });

    testWidgets(
      '"Mais opções" → "Excluir pedido" confirma, chama a API com a version e '
      'volta para a lista',
      (tester) async {
        await seed(tester, itemsCached: true);
        when(() => api.get('srv-1')).thenAnswer((_) async => withItems());
        when(() => api.delete('srv-1', version: 1)).thenAnswer((_) async {});
        when(
          () => api.list(
            page: any(named: 'page'),
            perPage: any(named: 'perPage'),
            status: any(named: 'status'),
          ),
        ).thenAnswer((_) async => pageOf(const []));

        await pumpDetail(tester);
        await settle(tester);

        await tester.tap(find.byTooltip('Mais opções'));
        await settle(tester);
        await tester.tap(find.text('Excluir pedido'));
        await settle(tester);

        expect(find.text('Excluir rascunho?'), findsOneWidget);
        verifyNever(() => api.delete(any(), version: any(named: 'version')));

        await tester.tap(find.text('Excluir'));
        await settle(tester);

        verify(() => api.delete('srv-1', version: 1)).called(1);
        expect(find.byType(OrdersPage), findsOneWidget);
        expect(find.text('Pedido excluído.'), findsOneWidget);
        final remaining = await tester.runAsync(
          () => db.select(db.orders).get(),
        );
        expect(remaining, isEmpty);
      },
    );

    testWidgets('falha de rede ao excluir avisa e mantém o pedido na tela', (
      tester,
    ) async {
      await seed(tester, itemsCached: true);
      when(() => api.get('srv-1')).thenAnswer((_) async => withItems());
      when(() => api.delete('srv-1', version: 1)).thenThrow(_networkError);

      await pumpDetail(tester);
      await settle(tester);

      await tester.tap(find.byTooltip('Mais opções'));
      await settle(tester);
      await tester.tap(find.text('Excluir pedido'));
      await settle(tester);
      await tester.tap(find.text('Excluir'));
      await settle(tester);

      expect(find.text(orderErrorMessage(_networkError)), findsOneWidget);
      expect(find.text('Pedido excluído.'), findsNothing);
      expect(find.byType(OrdersPage), findsNothing);
      expect(find.text('Cliente 1 Ltda'), findsOneWidget);
      final remaining = await tester.runAsync(() => db.select(db.orders).get());
      expect(remaining, hasLength(1));
    });
  });
}
