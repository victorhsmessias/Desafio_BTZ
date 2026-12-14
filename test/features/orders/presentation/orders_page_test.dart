import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/app/widgets/offline_bar.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_envelope.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_input.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_conflict_page.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_detail_page.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_error_messages.dart';
import 'package:pedidos_em_campo/features/orders/presentation/widgets/orders_header.dart';
import 'package:pedidos_em_campo/features/orders/presentation/widgets/orders_skeleton.dart';
import 'package:pedidos_em_campo/features/orders/presentation/widgets/sync_button.dart';

import '../../../helpers/conflict_fixtures.dart';
import '../../../helpers/fake_network.dart';
import '../../../helpers/order_fixtures.dart';
import '../../../helpers/orders_test_app.dart';
import '../../../helpers/sync_test_setup.dart';

const _networkError = ApiException(kind: ApiErrorKind.network);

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

  void answerPage(
    int page,
    FutureOr<Paged<OrderDto>> Function() answer, {
    OrderStatus? status,
  }) {
    when(
      () => api.list(
        page: page,
        perPage: any(named: 'perPage'),
        status: any(
          named: 'status',
          that: status == null ? isNull : equals(status),
        ),
      ),
    ).thenAnswer((_) async => answer());
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    bool asAdmin = false,
    FakeNetwork? network,
  }) => pumpOrdersApp(
    tester,
    db: db,
    ordersApi: api,
    catalogApi: catalog,
    now: now,
    user: asAdmin ? admin : seller,
    network: network,
  );

  Future<void> seedPending(WidgetTester tester, int count) =>
      tester.runAsync(() async {
        final repository = ordersRepository(
          api: MockOrdersApi(),
          db: db,
          clock: () => now,
        );
        for (var i = 1; i <= count; i++) {
          await repository.createOrder(
            ownerUuid: seller.uuid,
            input: OrderInput(
              customer: OrderCustomer(uuid: 'c-$i', name: 'Pendente $i Ltda'),
              items: const [
                OrderLineInput(
                  productUuid: 'prod-1',
                  productName: 'Café Torrado 500g',
                  quantity: 1,
                  unitPriceCents: 1890,
                ),
              ],
            ),
          );
        }
      });

  Finder headerChip(String label) => find.descendant(
    of: find.byType(OrdersHeader),
    matching: find.text(label),
  );

  Future<void> tapChip(WidgetTester tester, String label) async {
    await tester.ensureVisible(headerChip(label));
    await tester.pump();
    await tester.tap(headerChip(label));
  }

  testWidgets('mostra o skeleton na primeira carga e depois os pedidos', (
    tester,
  ) async {
    final firstPage = Completer<Paged<OrderDto>>();
    answerPage(1, () => firstPage.future);

    await pumpPage(tester);
    await settle(tester, frames: 3);

    expect(find.byType(OrdersSkeleton), findsOneWidget);
    expect(find.bySemanticsLabel('Carregando pedidos'), findsOneWidget);
    expect(find.text('Novo pedido'), findsNothing);

    firstPage.complete(pageOf(orderDtos(1, 3)));
    await settle(tester);

    expect(find.byType(OrdersSkeleton), findsNothing);
    expect(find.text('Cliente 1 Ltda'), findsOneWidget);
    expect(find.text('Cliente 3 Ltda'), findsOneWidget);
    expect(find.text('HOJE'), findsOneWidget);
    expect(find.text('Atualizado agora'), findsOneWidget);
    expect(find.text('Novo pedido'), findsOneWidget);
    expect(headerChip('Todos · 3'), findsOneWidget);
  });

  testWidgets(
    'lista vazia mostra "Nenhum pedido ainda" com o CTA "Criar primeiro pedido"',
    (tester) async {
      answerPage(1, () => pageOf(const []));

      await pumpPage(tester);
      await settle(tester);

      expect(find.text('Nenhum pedido ainda'), findsOneWidget);
      expect(find.text('Criar primeiro pedido'), findsOneWidget);
      expect(find.text('Novo pedido'), findsNothing);

      await tester.tap(find.text('Criar primeiro pedido'));
      await settle(tester);

      expect(find.text('Novo pedido'), findsOneWidget);
      expect(find.text('Salvar pedido'), findsOneWidget);
    },
  );

  testWidgets(
    'erro na primeira carga mostra a tela de erro e "Tentar de novo" chama a '
    'API de novo',
    (tester) async {
      var calls = 0;
      answerPage(1, () {
        if (calls++ == 0) throw _networkError;
        return pageOf(orderDtos(1, 2));
      });

      await pumpPage(tester);
      await settle(tester);

      expect(find.text('Não foi possível carregar'), findsOneWidget);
      expect(find.text('Tentar de novo'), findsOneWidget);
      expect(find.text('Cliente 1 Ltda'), findsNothing);

      await tester.tap(find.text('Tentar de novo'));
      await settle(tester);

      expect(find.text('Não foi possível carregar'), findsNothing);
      expect(find.text('Cliente 1 Ltda'), findsOneWidget);
      expect(find.text('Cliente 2 Ltda'), findsOneWidget);
      verify(
        () => api.list(
          page: 1,
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).called(2);
    },
  );

  for (final (cause, error, message) in [
    (
      'o servidor falha (500)',
      httpError(500),
      'O servidor está com problemas. Tente de novo em instantes.',
    ),
    (
      'o servidor falha (503)',
      httpError(503),
      'O servidor está com problemas. Tente de novo em instantes.',
    ),
    (
      'não há rede',
      _networkError,
      'Ainda não há pedidos salvos no aparelho. Confira a conexão e tente de '
          'novo.',
    ),
    (
      'a API não responde a tempo',
      const ApiException(kind: ApiErrorKind.timeout),
      'Ainda não há pedidos salvos no aparelho. Confira a conexão e tente de '
          'novo.',
    ),
  ]) {
    testWidgets('primeira carga sem nada salvo, quando $cause: a mensagem diz '
        'a causa', (tester) async {
      answerPage(1, () => throw error);

      await pumpPage(tester);
      await settle(tester);

      expect(find.text('Não foi possível carregar'), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      expect(
        find.byIcon(
          isOfflineError(error) ? Icons.wifi_off_rounded : Icons.error_outline,
        ),
        findsOneWidget,
      );
    });
  }

  for (final (count, label) in [
    (1, 'Rascunho, 1 pedido'),
    (2, 'Rascunho, 2 pedidos'),
  ]) {
    testWidgets('chip de filtro pelo leitor de tela: o toque troca o filtro e '
        'ele diz "$label"', (tester) async {
      final semantics = tester.ensureSemantics();
      final drafts = orderDtos(1, count);
      answerPage(
        1,
        () => pageOf([...drafts, orderDto(9, status: OrderStatus.sent)]),
      );
      answerPage(1, () => pageOf(drafts), status: OrderStatus.draft);
      await pumpPage(tester);
      await settle(tester);
      expect(
        find.semantics.byLabel('Todos, ${count + 1} pedidos'),
        isSemantics(isButton: true, isSelected: true, hasTapAction: true),
      );
      expect(
        find.semantics.byLabel('Rascunho'),
        isSemantics(isButton: true, isSelected: false, hasTapAction: true),
      );

      tester.semantics.tap(find.semantics.byLabel('Rascunho'));
      await settle(tester);

      expect(
        find.semantics.byLabel(label),
        isSemantics(isButton: true, isSelected: true, hasTapAction: true),
      );
      expect(
        find.semantics.byLabel('Todos'),
        isSemantics(isButton: true, isSelected: false, hasTapAction: true),
      );
      expect(find.text('Cliente 9 Ltda'), findsNothing);
      expect(find.text('Cliente 1 Ltda'), findsOneWidget);
      semantics.dispose();
    });
  }

  testWidgets(
    'erro ao carregar a próxima página mostra o rodapé com retry e mantém os '
    'pedidos',
    (tester) async {
      answerPage(1, () => pageOf(orderDtos(1, 2), last: 2, total: 4));
      var page2Calls = 0;
      answerPage(2, () {
        if (page2Calls++ == 0) throw _networkError;
        return pageOf(orderDtos(3, 4), current: 2, last: 2, total: 4);
      });

      await pumpPage(tester);
      await settle(tester);

      expect(find.text('Não carregou a página 2'), findsOneWidget);
      expect(find.text('Cliente 1 Ltda'), findsOneWidget);
      expect(find.text('Cliente 2 Ltda'), findsOneWidget);

      await tester.tap(find.text('Tentar de novo'));
      await settle(tester);

      expect(find.text('Não carregou a página 2'), findsNothing);
      expect(find.text('Cliente 3 Ltda'), findsOneWidget);
      expect(find.text('Cliente 4 Ltda'), findsOneWidget);
      expect(find.text('Cliente 1 Ltda'), findsOneWidget);
      verify(
        () => api.list(
          page: 2,
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).called(2);
      verifyNever(
        () => api.list(
          page: 3,
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      );
    },
  );

  testWidgets(
    'chip "Enviado" busca a página do status e mostra só os enviados',
    (tester) async {
      final draft = orderDto(1);
      final sent2 = orderDto(2, status: OrderStatus.sent);
      final sent3 = orderDto(3, status: OrderStatus.sent);
      answerPage(1, () => pageOf([draft, sent2, sent3]));
      answerPage(1, () => pageOf([sent2, sent3]), status: OrderStatus.sent);

      await pumpPage(tester);
      await settle(tester);
      expect(find.text('Cliente 1 Ltda'), findsOneWidget);

      await tapChip(tester, 'Enviado');
      await settle(tester);

      expect(headerChip('Enviado · 2'), findsOneWidget);
      expect(headerChip('Todos'), findsOneWidget);
      expect(find.text('Cliente 1 Ltda'), findsNothing);
      expect(find.text('Cliente 2 Ltda'), findsOneWidget);
      expect(find.text('Cliente 3 Ltda'), findsOneWidget);
      verify(
        () => api.list(
          page: 1,
          perPage: any(named: 'perPage'),
          status: OrderStatus.sent,
        ),
      ).called(1);
    },
  );

  testWidgets(
    'filtro sem resultados mostra "Nenhum pedido encontrado" e mantém o FAB',
    (tester) async {
      answerPage(1, () => pageOf(orderDtos(1, 2)));
      answerPage(1, () => pageOf(const []), status: OrderStatus.invoiced);

      await pumpPage(tester);
      await settle(tester);
      await tapChip(tester, 'Faturado');
      await settle(tester);

      expect(find.text('Nenhum pedido encontrado'), findsOneWidget);
      expect(find.text('Criar primeiro pedido'), findsNothing);
      expect(find.text('Novo pedido'), findsOneWidget);
    },
  );

  testWidgets('busca por cliente ou CNPJ filtra no aparelho depois de 300 ms', (
    tester,
  ) async {
    answerPage(
      1,
      () => pageOf([
        orderDto(1, customerName: 'Mercado Bom Preço'),
        orderDto(
          2,
          customerName: 'Padaria Central',
          document: '44.555.666/0001-77',
        ),
        orderDto(3, customerName: 'Mercearia Sol'),
      ]),
    );

    await pumpPage(tester);
    await settle(tester);
    final search = find.byType(TextField);

    await tester.enterText(search, 'padaria');
    await tester.pump(const Duration(milliseconds: 299));
    expect(find.text('Mercado Bom Preço'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1));
    await settle(tester, frames: 3);
    expect(find.text('Padaria Central'), findsOneWidget);
    expect(find.text('Mercado Bom Preço'), findsNothing);
    expect(find.text('Mercearia Sol'), findsNothing);

    await tester.enterText(search, '44555666');
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester, frames: 3);
    expect(find.text('Padaria Central'), findsOneWidget);
    expect(find.text('Mercearia Sol'), findsNothing);

    await tester.enterText(search, 'farmácia');
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester, frames: 3);
    expect(find.text('Nenhum pedido encontrado'), findsOneWidget);

    await tester.tap(find.byTooltip('Limpar busca'));
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester, frames: 3);
    expect(find.text('Mercado Bom Preço'), findsOneWidget);
    expect(find.text('Padaria Central'), findsOneWidget);
    expect(find.text('Mercearia Sol'), findsOneWidget);

    verify(
      () => api.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    ).called(1);
  });

  testWidgets(
    'com busca ativa a próxima página só vem pelo botão, sem encadear',
    (tester) async {
      final firstPage = Completer<Paged<OrderDto>>();
      answerPage(1, () => firstPage.future);
      answerPage(
        2,
        () => pageOf(orderDtos(3, 4), current: 2, last: 2, total: 4),
      );

      await pumpPage(tester);
      await settle(tester, frames: 3);
      await tester.enterText(find.byType(TextField), 'cliente 1');
      await tester.pump(const Duration(milliseconds: 300));
      firstPage.complete(pageOf(orderDtos(1, 2), last: 2, total: 4));
      await settle(tester);

      expect(find.text('Cliente 1 Ltda'), findsOneWidget);
      expect(find.text('Buscar em mais pedidos'), findsOneWidget);
      verifyNever(
        () => api.list(
          page: 2,
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      );

      await tester.tap(find.text('Buscar em mais pedidos'));
      await settle(tester);

      expect(find.text('Buscar em mais pedidos'), findsNothing);
      verify(
        () => api.list(
          page: 2,
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).called(1);
    },
  );

  testWidgets(
    'busca sem resultado no aparelho oferece buscar nas próximas páginas',
    (tester) async {
      final firstPage = Completer<Paged<OrderDto>>();
      answerPage(1, () => firstPage.future);
      answerPage(
        2,
        () => pageOf(orderDtos(3, 4), current: 2, last: 2, total: 4),
      );

      await pumpPage(tester);
      await settle(tester, frames: 3);
      await tester.enterText(find.byType(TextField), 'cliente 4');
      await tester.pump(const Duration(milliseconds: 300));
      firstPage.complete(pageOf(orderDtos(1, 2), last: 2, total: 4));
      await settle(tester);

      expect(find.text('Nenhum pedido encontrado'), findsOneWidget);
      await tester.tap(find.text('Buscar em mais pedidos'));
      await settle(tester);

      expect(find.text('Cliente 4 Ltda'), findsOneWidget);
      expect(find.text('Nenhum pedido encontrado'), findsNothing);
    },
  );

  testWidgets('admin vê o título "Pedidos" e o vendedor no card', (
    tester,
  ) async {
    answerPage(1, () => pageOf([orderDto(1)]));

    await pumpPage(tester, asAdmin: true);
    await settle(tester);

    expect(find.text('Pedidos'), findsOneWidget);
    expect(find.text('Meus pedidos'), findsNothing);
    expect(find.text('11.222.333/0001-01 · Bia Vendedora'), findsOneWidget);
    expect(find.text('AA'), findsOneWidget);
  });

  testWidgets('vendedor vê "Meus pedidos" e o card sem o nome do vendedor', (
    tester,
  ) async {
    answerPage(1, () => pageOf([orderDto(1)]));

    await pumpPage(tester);
    await settle(tester);

    expect(find.text('Meus pedidos'), findsOneWidget);
    expect(find.text('11.222.333/0001-01'), findsOneWidget);
    expect(find.textContaining('Bia Vendedora'), findsNothing);
  });

  testWidgets('tocar no card abre o detalhe do pedido', (tester) async {
    answerPage(1, () => pageOf(orderDtos(1, 2)));
    when(() => api.get('srv-1'))
        .thenAnswer((_) async => orderDto(1, items: const [coffee, sugar]));

    final router = await pumpOrdersApp(
      tester,
      db: db,
      ordersApi: api,
      catalogApi: catalog,
      now: now,
    );
    await settle(tester);

    await tester.tap(find.text('Cliente 1 Ltda'));
    await settle(tester);

    expect(router.state.uri.path, '/pedidos/local-1');
    expect(find.byType(OrderDetailPage), findsOneWidget);
    expect(find.text('Café Torrado 500g'), findsOneWidget);
    verify(() => api.get('srv-1')).called(1);
  });

  Future<void> seedSynced(WidgetTester tester) async {
    await tester.runAsync(() async {
      final seedApi = MockOrdersApi();
      when(
        () => seedApi.list(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) async => pageOf(orderDtos(1, 2)));
      await ordersRepository(
        api: seedApi,
        db: db,
      ).fetchPage(ownerUuid: seller.uuid, page: 1);
    });
  }

  Future<void> refreshFailsWithCache(
    WidgetTester tester, {
    required Duration? latency,
  }) async {
    await seedSynced(tester);
    answerPage(1, () async {
      if (latency != null) await Future<void>.delayed(latency);
      throw _networkError;
    });

    await pumpPage(tester);
    await settle(tester);

    expect(find.text('Cliente 1 Ltda'), findsOneWidget);
    expect(find.text('Cliente 2 Ltda'), findsOneWidget);
    expect(find.text('Não foi possível carregar'), findsNothing);
    expect(
      find.text(
        'Não foi possível atualizar. Mostrando os pedidos salvos no '
        'aparelho.',
      ),
      findsOneWidget,
    );
  }

  testWidgets(
    'falha ao atualizar com pedidos salvos mostra a lista e avisa por snackbar',
    (tester) => refreshFailsWithCache(
      tester,
      latency: const Duration(milliseconds: 100),
    ),
  );

  testWidgets(
    'falha imediata ao atualizar (antes do banco responder) também avisa por '
    'snackbar',
    (tester) => refreshFailsWithCache(tester, latency: null),
  );

  group('offline', () {
    testWidgets('sem pendências: faixa, rodapé e nenhum snackbar', (
      tester,
    ) async {
      await seedSynced(tester);
      answerPage(1, () => throw _networkError);
      await pumpPage(tester, network: FakeNetwork(up: false));
      await settle(tester);

      expect(
        find.textContaining('Você está offline.', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text(
          'Mostrando os pedidos salvos no aparelho. Conecte-se para carregar '
          'mais.',
        ),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Sincronizado'), findsNWidgets(2));
    });

    for (final (count, message) in [
      (1, '1 alteração será enviada quando a conexão voltar.'),
      (3, '3 alterações serão enviadas quando a conexão voltar.'),
    ]) {
      testWidgets('$count na fila: conta na faixa e no botão', (tester) async {
        await seedPending(tester, count);
        answerPage(1, () => throw _networkError);
        await pumpPage(tester, network: FakeNetwork(up: false));
        await settle(tester);

        expect(
          find.textContaining(message, findRichText: true),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(SyncButton),
            matching: find.text('$count'),
          ),
          findsOneWidget,
        );
        expect(find.text('Pendente'), findsNWidgets(count));
      });
    }

    testWidgets('a rede volta: a faixa some e a fila sobe sozinha', (
      tester,
    ) async {
      await seedPending(tester, 1);
      answerPage(1, () => throw _networkError);
      final network = FakeNetwork(up: false);
      await pumpPage(tester, network: network);
      await settle(tester);
      verifyNever(() => api.create(any()));

      final created = orderDto(1, customerName: 'Pendente 1 Ltda');
      when(() => api.create(any())).thenAnswer((_) async => created);
      answerPage(1, () => pageOf([created]));
      network.change(up: true);
      await settle(tester);

      verify(() => api.create(any())).called(1);
      expect(find.byType(OfflineBar), findsNothing);
      expect(find.text('Pendente'), findsNothing);
      expect(find.text('Sincronizado'), findsOneWidget);
      expect(find.byTooltip('Sincronizar agora'), findsOneWidget);
    });

    testWidgets('tocar em sincronizar explica que falta internet', (
      tester,
    ) async {
      await seedPending(tester, 1);
      answerPage(1, () => throw _networkError);
      await pumpPage(tester, network: FakeNetwork(up: false));
      await settle(tester);

      await tester.tap(find.byType(SyncButton));
      await settle(tester, frames: 3);

      expect(find.textContaining('Sem conexão.'), findsOneWidget);
      verifyNever(() => api.create(any()));
    });

    testWidgets('servidor que voltou: tocar em sincronizar confere na hora e '
        'envia', (tester) async {
      await seedPending(tester, 1);
      var reachable = false;
      answerPage(1, () => throw _networkError);
      when(() => api.create(any())).thenThrow(_networkError);
      await pumpOrdersApp(
        tester,
        db: db,
        ordersApi: api,
        catalogApi: catalog,
        now: now,
        serverProbe: () async => reachable,
      );
      await settle(tester);
      expect(find.byType(OfflineBar), findsOneWidget);

      reachable = true;
      final created = orderDto(1, customerName: 'Pendente 1 Ltda');
      when(() => api.create(any())).thenAnswer((_) async => created);
      answerPage(1, () => pageOf([created]));
      await tester.tap(find.byType(SyncButton));
      await settle(tester);

      expect(find.byType(OfflineBar), findsNothing);
      expect(find.text('Sincronizado'), findsOneWidget);
    });

    testWidgets('sair com pendências pede confirmação', (tester) async {
      await seedPending(tester, 2);
      answerPage(1, () => throw _networkError);
      await pumpPage(tester, network: FakeNetwork(up: false));
      await settle(tester);

      await tester.tap(find.byTooltip('Conta de Bia Vendedora'));
      await settle(tester);
      await tester.tap(find.text('Sair'));
      await settle(tester);

      expect(find.text('Sair com pedidos pendentes?'), findsOneWidget);
      expect(
        find.textContaining('2 pedidos ainda não foram enviados'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancelar'));
      await settle(tester);
      expect(find.text('Meus pedidos'), findsOneWidget);
    });
  });

  group('conflitos', () {
    Future<List<String>> seedConflicts(WidgetTester tester, int count) async {
      final ids = <String>[];
      await tester.runAsync(() async {
        for (var n = 1; n <= count; n++) {
          ids.add(
            await seedConflict(
              db,
              base: orderDto(n, items: const [coffee]),
              change: (r, id) => r.updateOrder(
                ownerUuid: seller.uuid,
                localId: id,
                input: coffeeInput(2),
              ),
              error: httpError(409),
              server: orderDto(n, version: 2, items: const [sugar]),
            ),
          );
        }
      });
      return ids;
    }

    Future<GoRouter> open(WidgetTester tester) async {
      final router = await pumpOrdersApp(
        tester,
        db: db,
        ordersApi: api,
        catalogApi: catalog,
        now: now,
      );
      await settle(tester);
      return router;
    }

    testWidgets('o card em conflito abre a tela de conflito; o sincronizado, o '
        'detalhe', (tester) async {
      final ids = await seedConflicts(tester, 1);
      final synced = orderDto(5, customerName: 'Padaria Central');
      answerPage(1, () => pageOf([orderDto(1, version: 2), synced]));
      when(() => api.get('srv-5')).thenAnswer((_) async => synced);
      final router = await open(tester);
      expect(find.text('Conflito'), findsOneWidget);

      await tester.tap(find.text('Cliente 1 Ltda'));
      await settle(tester);
      expect(router.state.uri.path, '/pedidos/${ids.single}/conflito');
      expect(find.byType(OrderConflictPage), findsOneWidget);

      router.pop();
      await settle(tester, frames: 20);
      await tester.tap(find.text('Padaria Central'));
      await settle(tester);
      expect(find.byType(OrderDetailPage), findsOneWidget);
    });

    testWidgets('o banner conta os conflitos, "Resolver" abre o mais recente e '
        'ele some quando não há mais nenhum', (tester) async {
      final ids = await seedConflicts(tester, 2);
      answerPage(
        1,
        () => pageOf([orderDto(1, version: 2), orderDto(2, version: 2)]),
      );
      final router = await open(tester);
      expect(find.text('2 pedidos com conflito'), findsOneWidget);

      await tester.tap(find.text('Resolver'));
      await settle(tester);
      expect(router.state.uri.path, '/pedidos/${ids.first}/conflito');
      await tester.tap(find.text('Usar a do servidor'));
      await settle(tester, frames: 20);
      expect(find.text('1 pedido com conflito'), findsOneWidget);

      await tester.tap(find.text('Resolver'));
      await settle(tester);
      expect(router.state.uri.path, '/pedidos/${ids.last}/conflito');
      await tester.tap(find.text('Usar a do servidor'));
      await settle(tester);
      expect(find.textContaining('com conflito'), findsNothing);
      expect(find.text('Resolver'), findsNothing);
      expect(find.text('Conflito'), findsNothing);
    });

    testWidgets('sem conflitos não há banner', (tester) async {
      await seedPending(tester, 1);
      answerPage(1, () => pageOf(const []));
      when(() => api.create(any())).thenThrow(httpError(503));
      await open(tester);

      expect(find.text('Pendente'), findsOneWidget);
      expect(find.text('Resolver'), findsNothing);
    });

    testWidgets('o contador só mostra as pendências, e sair conta pendências e '
        'conflitos', (tester) async {
      await seedConflicts(tester, 1);
      await seedPending(tester, 2);
      answerPage(1, () => throw _networkError);
      await pumpPage(tester, network: FakeNetwork(up: false));
      await settle(tester);

      expect(
        find.descendant(of: find.byType(SyncButton), matching: find.text('2')),
        findsOneWidget,
      );
      expect(
        find.textContaining('2 alterações serão enviadas', findRichText: true),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Conta de Bia Vendedora'));
      await settle(tester);
      await tester.tap(find.text('Sair'));
      await settle(tester);
      expect(
        find.textContaining('3 pedidos ainda não foram enviados'),
        findsOneWidget,
      );
    });

    testWidgets('só com conflito, sair também pede confirmação', (
      tester,
    ) async {
      await seedConflicts(tester, 1);
      answerPage(1, () => pageOf([orderDto(1, version: 2)]));
      await open(tester);

      await tester.tap(find.byTooltip('Conta de Bia Vendedora'));
      await settle(tester);
      await tester.tap(find.text('Sair'));
      await settle(tester);

      expect(
        find.textContaining('1 pedido ainda não foi enviado'),
        findsOneWidget,
      );
    });

    testWidgets('puxar para atualizar não reenvia nem apaga o pedido em '
        'conflito', (tester) async {
      await seedConflicts(tester, 1);
      answerPage(1, () => pageOf([orderDto(1, version: 2)]));
      await open(tester);

      await tester.fling(
        find.text('Cliente 1 Ltda'),
        const Offset(0, 400),
        1000,
      );
      await settle(tester, frames: 40);

      expect(find.text('Conflito'), findsOneWidget);
      verifyNever(
        () => api.update(any(), any(), version: any(named: 'version')),
      );
    });
  });

  testWidgets('tocar em sincronizar envia agora o pedido em backoff', (
    tester,
  ) async {
    await seedPending(tester, 1);
    answerPage(1, () => pageOf(const []));
    when(
      () => api.create(any()),
    ).thenThrow(const ApiException(kind: ApiErrorKind.http, statusCode: 429));
    await pumpPage(tester);
    await settle(tester);
    verify(() => api.create(any())).called(1);
    expect(find.text('Pendente'), findsOneWidget);

    final created = orderDto(1, customerName: 'Pendente 1 Ltda');
    when(() => api.create(any())).thenAnswer((_) async => created);
    answerPage(1, () => pageOf([created]));
    await tester.tap(find.byType(SyncButton));
    await settle(tester);

    verify(() => api.create(any())).called(1);
    expect(find.text('Sincronizado'), findsOneWidget);
    expect(find.text('Pendente'), findsNothing);
  });

  testWidgets('puxar para atualizar busca a primeira página de novo', (
    tester,
  ) async {
    answerPage(1, () => pageOf(orderDtos(1, 2)));

    await pumpPage(tester);
    await settle(tester);

    await tester.fling(find.text('Cliente 1 Ltda'), const Offset(0, 400), 1000);
    await settle(tester, frames: 40);

    verify(
      () => api.list(
        page: 1,
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    ).called(2);
  });
}
