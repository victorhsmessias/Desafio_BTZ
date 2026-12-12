import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/app/router.dart';
import 'package:pedidos_em_campo/app/theme/app_palette.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/sync/sync_status.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_item.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_detail_page.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_form_page.dart';
import 'package:pedidos_em_campo/features/orders/presentation/orders_page.dart';

import '../../../helpers/conflict_fixtures.dart';
import '../../../helpers/fake_network.dart';
import '../../../helpers/order_fixtures.dart';
import '../../../helpers/orders_test_app.dart';

const _keepMine = 'Manter a minha';
const _deleteAnyway = 'Excluir mesmo assim';
const _saveAsDraft = 'Salvar como novo rascunho';
const _fix = 'Corrigir pedido';
const _useServer = 'Usar a do servidor';
const _discard = 'Descartar pedido';
const _allActions = [
  _keepMine,
  _deleteAnyway,
  _saveAsDraft,
  _fix,
  _useServer,
  _discard,
];

const _threeCoffees = OrderItem(
  productUuid: 'prod-1',
  productName: 'Café Torrado 500g',
  quantity: 3,
  unitPriceCents: 1890,
  totalCents: 5670,
  position: 1,
);

void main() {
  final now = DateTime.utc(2026, 12, 11, 15, 30);
  late AppDatabase db;
  late MockOrdersApi api;
  late MockCatalogApi catalog;
  late List<OrderDto> serverList;

  setUpAll(() async {
    registerFallbackValue(OrderStatus.draft);
    registerFallbackValue(coffeeInput(1));
    await initializeDateFormatting(Formatters.locale);
  });

  setUp(() {
    db = memoryDatabase();
    api = MockOrdersApi();
    catalog = MockCatalogApi();
    stubEmptyCatalog(catalog);
    when(
      () => api.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    ).thenAnswer((_) async => pageOf(serverList));
    serverList = const [];
  });
  tearDown(() => db.close());

  Future<void> editTo2(OrdersRepository r, String id) =>
      r.updateOrder(ownerUuid: seller.uuid, localId: id, input: coffeeInput(2));

  Future<void> remove(OrdersRepository r, String id) =>
      r.deleteOrder(ownerUuid: seller.uuid, localId: id);

  final changedOnServer = orderDto(
    1,
    version: 5,
    totalCents: 10062,
    items: const [_threeCoffees, sugar],
  );
  final alreadySent = orderDto(
    1,
    version: 5,
    status: OrderStatus.sent,
    items: const [_threeCoffees],
  );

  Future<String> seed(
    WidgetTester tester, {
    LocalChange? change,
    ApiException? error,
    required OrderDto? server,
  }) async {
    serverList = [?server];
    final localId = await tester.runAsync(
      () => seedConflict(
        db,
        base: orderDto(1, items: const [coffee]),
        change: change ?? editTo2,
        error: error ?? httpError(409, message: 'Versão desatualizada.'),
        server: server,
      ),
    );
    return localId!;
  }

  Future<String> seedRefused(WidgetTester tester) async =>
      (await tester.runAsync(
        () => seedRefusedCreate(
          db,
          input: coffeeInput(2),
          fields: const {
            'items.0.product_uuid': ['O produto foi excluído.'],
          },
        ),
      ))!;

  Future<GoRouter> pump(
    WidgetTester tester,
    String localId, {
    FakeNetwork? network,
    String? location,
  }) async {
    final router = await pumpOrdersApp(
      tester,
      db: db,
      ordersApi: api,
      catalogApi: catalog,
      now: now,
      network: network,
      initialLocation: location ?? AppRoutes.orderConflictPath(localId),
    );
    await settle(tester);
    return router;
  }

  Future<T> query<T>(WidgetTester tester, Future<T> Function() run) async =>
      (await tester.runAsync(run)) as T;

  Future<OrderRow> order(WidgetTester tester, String localId) => query(
    tester,
    () => (db.select(
      db.orders,
    )..where((o) => o.localId.equals(localId))).getSingle(),
  );

  Future<List<OrderRow>> orders(WidgetTester tester) =>
      query(tester, () => db.select(db.orders).get());

  Future<List<SyncQueueRow>> queue(WidgetTester tester) =>
      query(tester, () => db.select(db.syncQueue).get());

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await settle(tester);
  }

  void expectActions(List<String> visible) {
    for (final action in _allActions) {
      expect(
        find.text(action),
        visible.contains(action) ? findsOneWidget : findsNothing,
        reason: action,
      );
    }
  }

  Finder tableRow(String label) => find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.label == label,
  );

  void expectCompared(String label, String mine, String server, bool differs) =>
      expect(
        tableRow(
          '$label: sua versão $mine, servidor $server'
          '${differs ? ', diferente' : ''}',
        ),
        findsOneWidget,
        reason: label,
      );

  group('mudou no servidor', () {
    testWidgets('mostra as duas versões, destaca as diferenças e oferece '
        'manter a minha ou usar a do servidor', (tester) async {
      final localId = await seed(tester, server: changedOnServer);
      await pump(tester, localId);

      expect(find.text('Resolver conflito'), findsOneWidget);
      expect(find.text('Este pedido mudou no servidor'), findsOneWidget);
      expect(find.text('Campos diferentes entre as versões'), findsOneWidget);
      expect(find.text('Sua versão'), findsOneWidget);
      expect(find.text('Servidor'), findsOneWidget);
      expectCompared('Cliente', 'Cliente 1 Ltda', 'Cliente 1 Ltda', false);
      expectCompared('Status', 'Rascunho', 'Rascunho', false);
      expectCompared('Café Torrado 500g', '2', '3', true);
      expectCompared('Açúcar Refinado 1kg', 'Fora do pedido', '8', true);
      expectCompared('Observação', 'Minha observação', 'Pedido 1', true);
      expectCompared(
        'Total',
        Formatters.cents(3780),
        Formatters.cents(10062),
        true,
      );
      expectActions([_keepMine, _useServer]);
      verifyNever(() => api.get(any()));
    });

    testWidgets('só as células diferentes têm o fundo de diferença', (
      tester,
    ) async {
      final localId = await seed(tester, server: changedOnServer);
      await pump(tester, localId);

      Color? background(String text) {
        final box = tester.widget<Container>(
          find
              .ancestor(of: find.text(text), matching: find.byType(Container))
              .first,
        );
        return (box.decoration! as BoxDecoration).color;
      }

      final diff = tester.element(find.text('Servidor')).palette.diff;
      expect(background('Minha observação'), diff);
      expect(background('Pedido 1'), diff);
      expect(background('Observação'), isNull);
      expect(
        [
          for (final cell
              in find
                  .text('Rascunho')
                  .evaluate()
                  .map((e) => e.findAncestorWidgetOfExactType<Container>()!))
            (cell.decoration! as BoxDecoration).color,
        ],
        [null, null],
      );
    });

    testWidgets('sem os itens no aparelho, avisa que só o status é '
        'enviado', (tester) async {
      serverList = [changedOnServer];
      final localId = (await tester.runAsync(
        () => seedConflict(
          db,
          base: orderDto(1),
          change: (r, id) => r.changeStatus(
            ownerUuid: seller.uuid,
            localId: id,
            target: OrderStatus.sent,
          ),
          error: httpError(409),
          server: changedOnServer,
        ),
      ))!;
      await pump(tester, localId);

      expectCompared('Status', 'Enviado', 'Rascunho', true);
      expect(
        find.textContaining('Manter a minha envia só o novo status.'),
        findsOneWidget,
      );
    });

    testWidgets('manter a minha: confere a versão, envia por cima e volta '
        'para a lista', (tester) async {
      final localId = await seed(tester, server: changedOnServer);
      when(() => api.get('srv-1')).thenAnswer((_) async => changedOnServer);
      final saved = orderDto(1, version: 6, items: const [coffee]);
      when(() => api.update('srv-1', coffeeInput(2), version: 5))
          .thenAnswer((_) async => saved);
      await pump(tester, localId);

      await tap(tester, _keepMine);

      expect(find.byType(OrdersPage), findsOneWidget);
      expect(find.text('Enviando a sua versão.'), findsOneWidget);
      verify(() => api.update('srv-1', coffeeInput(2), version: 5)).called(1);
      final row = await order(tester, localId);
      expect(row.syncStatus, SyncStatus.synced);
      expect(row.version, 6);
      expect(await queue(tester), isEmpty);
    });

    testWidgets('manter a minha sem rede: salva a escolha e avisa', (
      tester,
    ) async {
      final localId = await seed(tester, server: changedOnServer);
      when(() => api.get('srv-1'))
          .thenThrow(const ApiException(kind: ApiErrorKind.network));
      await pump(tester, localId, network: FakeNetwork(up: false));

      await tap(tester, _keepMine);

      expect(find.byType(OrdersPage), findsOneWidget);
      expect(
        find.text(
          'Escolha salva no aparelho. Será enviada quando houver internet.',
        ),
        findsOneWidget,
      );
      expect((await order(tester, localId)).syncStatus, SyncStatus.pending);
      expect((await queue(tester)).single.operation, SyncOperation.update);
      verifyNever(
        () => api.update(any(), any(), version: any(named: 'version')),
      );
    });

    testWidgets('o servidor mudou de novo: fica na tela com a versão nova e '
        'pede outra escolha', (tester) async {
      final localId = await seed(tester, server: changedOnServer);
      when(() => api.get('srv-1')).thenAnswer(
        (_) async => orderDto(
          1,
          version: 6,
          totalCents: 777,
          items: const [_threeCoffees],
        ),
      );
      await pump(tester, localId);

      await tap(tester, _keepMine);

      expect(
        find.text(
          'O pedido mudou de novo no servidor. Confira as diferenças antes de '
          'escolher.',
        ),
        findsOneWidget,
      );
      expect(find.text(Formatters.cents(777)), findsOneWidget);
      expect(find.text('Açúcar Refinado 1kg'), findsNothing);
      expectActions([_keepMine, _useServer]);
      expect((await order(tester, localId)).syncStatus, SyncStatus.conflict);
      verifyNever(
        () => api.update(any(), any(), version: any(named: 'version')),
      );
    });

    testWidgets('enquanto confere a versão, os botões ficam desabilitados', (
      tester,
    ) async {
      final localId = await seed(tester, server: changedOnServer);
      final response = Completer<OrderDto>();
      when(() => api.get('srv-1')).thenAnswer((_) => response.future);
      await pump(tester, localId);

      await tap(tester, _keepMine);

      for (final label in [_keepMine, _useServer]) {
        final button = tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        );
        expect(button.enabled, isFalse, reason: label);
      }

      response.completeError(const ApiException(kind: ApiErrorKind.network));
      when(() => api.update(any(), any(), version: any(named: 'version')))
          .thenAnswer((_) async => changedOnServer);
      await settle(tester);
      expect(find.byType(OrdersPage), findsOneWidget);
      verify(() => api.get('srv-1')).called(1);
    });

    testWidgets('usar a do servidor: grava a versão dele e limpa a '
        'fila', (tester) async {
      final localId = await seed(tester, server: changedOnServer);
      await pump(tester, localId);

      await tap(tester, _useServer);

      expect(find.byType(OrdersPage), findsOneWidget);
      expect(
        find.text('Pedido atualizado com a versão do servidor.'),
        findsOneWidget,
      );
      final row = await order(tester, localId);
      expect(row.syncStatus, SyncStatus.synced);
      expect(row.version, 5);
      expect(row.totalCents, 10062);
      expect(await queue(tester), isEmpty);
      verifyNever(() => api.get(any()));
    });

    testWidgets('aberta pelo detalhe, resolver volta para ele já '
        'sincronizado', (tester) async {
      final localId = await seed(tester, server: changedOnServer);
      when(() => api.get('srv-1')).thenAnswer((_) async => changedOnServer);
      await pump(tester, localId, location: AppRoutes.orderDetailPath(localId));
      await tap(tester, 'Resolver conflito');

      await tap(tester, _useServer);

      expect(find.byType(OrderDetailPage), findsOneWidget);
      expect(find.text('Sincronizado'), findsOneWidget);
      expect(find.text('Açúcar Refinado 1kg'), findsOneWidget);
    });
  });

  group('exclusão recusada', () {
    testWidgets('mostra o meu status como excluído e exclui mesmo '
        'assim', (tester) async {
      final localId = await seed(
        tester,
        change: remove,
        server: changedOnServer,
      );
      when(() => api.get('srv-1')).thenAnswer((_) async => changedOnServer);
      when(() => api.delete('srv-1', version: 5))
          .thenAnswer((_) async => serverList = const []);
      await pump(tester, localId);

      expect(find.text('Este pedido mudou no servidor'), findsOneWidget);
      expectCompared('Status', 'Excluído', 'Rascunho', true);
      expectActions([_deleteAnyway, _useServer]);

      await tap(tester, _deleteAnyway);

      expect(find.byType(OrdersPage), findsOneWidget);
      verify(() => api.delete('srv-1', version: 5)).called(1);
      expect(await orders(tester), isEmpty);
    });

    testWidgets('usar a do servidor mantém o pedido', (tester) async {
      final localId = await seed(
        tester,
        change: remove,
        server: changedOnServer,
      );
      await pump(tester, localId);

      await tap(tester, _useServer);

      expect((await order(tester, localId)).syncStatus, SyncStatus.synced);
      expect(await queue(tester), isEmpty);
      verifyNever(() => api.delete(any(), version: any(named: 'version')));
    });

    testWidgets('se ele já foi enviado lá, só resta a versão do '
        'servidor', (tester) async {
      final localId = await seed(tester, change: remove, server: alreadySent);
      await pump(tester, localId);

      expect(find.text('Este pedido já foi enviado'), findsOneWidget);
      expect(find.text('Ele não pode mais ser excluído.'), findsOneWidget);
      expectActions([_useServer]);
    });
  });

  group('status não permite mais', () {
    for (final (status, title) in [
      (OrderStatus.sent, 'Este pedido já foi enviado'),
      (OrderStatus.invoiced, 'Este pedido já foi faturado'),
    ]) {
      testWidgets('"$title" e as ações', (tester) async {
        final localId = await seed(
          tester,
          server: orderDto(
            1,
            version: 5,
            status: status,
            items: const [_threeCoffees],
          ),
        );
        await pump(tester, localId);

        expect(find.text(title), findsOneWidget);
        expectCompared('Status', 'Rascunho', status.label, true);
        expectCompared('Café Torrado 500g', '2', '3', true);
        expectActions([_saveAsDraft, _useServer]);
      });
    }

    testWidgets('salvar como novo rascunho: abre o novo pedido, e voltar leva '
        'à lista com os dois', (tester) async {
      final localId = await seed(tester, server: alreadySent);
      final created = orderDto(9, version: 1, items: const [coffee]);
      when(() => api.create(any())).thenAnswer((_) async => created);
      when(() => api.get('srv-9')).thenAnswer((_) async => created);
      final router = await pump(tester, localId);

      await tap(tester, _saveAsDraft);

      expect(
        find.text('Novo rascunho criado com a sua versão.'),
        findsOneWidget,
      );
      expect(find.byType(OrderDetailPage), findsOneWidget);
      verify(() => api.create(coffeeInput(2))).called(1);
      final original = await order(tester, localId);
      expect(original.syncStatus, SyncStatus.synced);
      expect(original.status, OrderStatus.sent);
      final all = await orders(tester);
      expect(all, hasLength(2));
      final draft = all.singleWhere((o) => o.localId != localId);
      expect(router.state.uri.path, AppRoutes.orderDetailPath(draft.localId));
      expect(await queue(tester), isEmpty);

      await settle(tester, frames: 20);
      router.pop();
      await settle(tester);
      expect(find.byType(OrdersPage), findsOneWidget);
    });

    testWidgets('usar a do servidor', (tester) async {
      final localId = await seed(tester, server: alreadySent);
      await pump(tester, localId);

      await tap(tester, _useServer);

      final row = await order(tester, localId);
      expect(row.status, OrderStatus.sent);
      expect(row.syncStatus, SyncStatus.synced);
      expect(await queue(tester), isEmpty);
    });
  });

  group('excluído no servidor', () {
    Future<String> seedDeleted(WidgetTester tester) =>
        seed(tester, error: httpError(404), server: null);

    testWidgets('mostra só a minha versão, sem a coluna do servidor', (
      tester,
    ) async {
      final localId = await seedDeleted(tester);
      await pump(tester, localId);

      expect(find.text('Este pedido foi excluído no servidor'), findsOneWidget);
      expect(find.text('Sua versão'), findsOneWidget);
      expect(find.text('Servidor'), findsNothing);
      expect(find.text('Campos diferentes entre as versões'), findsNothing);
      expect(tableRow('Café Torrado 500g: 2'), findsOneWidget);
      expectActions([_saveAsDraft, _discard]);
    });

    testWidgets('salvar como novo rascunho: o novo sobe e o antigo sai do '
        'aparelho', (tester) async {
      final localId = await seedDeleted(tester);
      final created = orderDto(9, items: const [coffee]);
      when(() => api.create(any())).thenAnswer((_) async => created);
      when(() => api.get('srv-9')).thenAnswer((_) async => created);
      await pump(tester, localId);

      await tap(tester, _saveAsDraft);

      verify(() => api.create(coffeeInput(2))).called(1);
      final saved = (await orders(tester)).single;
      expect(saved.localId, isNot(localId));
      expect(saved.serverUuid, 'srv-9');
      expect(find.byType(OrderDetailPage), findsOneWidget);
    });

    testWidgets('descartar pede confirmação e cancelar não apaga', (
      tester,
    ) async {
      final localId = await seedDeleted(tester);
      await pump(tester, localId);

      await tap(tester, _discard);
      expect(find.text('Descartar pedido?'), findsOneWidget);
      expect(await orders(tester), hasLength(1));

      await tap(tester, 'Cancelar');
      expect(find.text('Descartar pedido?'), findsNothing);
      expect(find.text('Este pedido foi excluído no servidor'), findsOneWidget);
      expect((await order(tester, localId)).syncStatus, SyncStatus.conflict);
      expect(await queue(tester), hasLength(1));

      await tap(tester, _discard);
      await tap(tester, 'Descartar');
      expect(find.byType(OrdersPage), findsOneWidget);
      expect(find.text('Pedido descartado.'), findsOneWidget);
      expect(await orders(tester), isEmpty);
      expect(await queue(tester), isEmpty);
    });

    testWidgets('descartar a partir do detalhe vai para a lista, não para um '
        'pedido que não existe', (tester) async {
      final localId = await seedDeleted(tester);
      await pump(tester, localId, location: AppRoutes.orderDetailPath(localId));
      await tap(tester, 'Resolver conflito');

      await tap(tester, _discard);
      await tap(tester, 'Descartar');

      expect(find.byType(OrdersPage), findsOneWidget);
      expect(find.text('Pedido não encontrado'), findsNothing);
    });

    testWidgets('sem os itens no aparelho só dá para descartar', (
      tester,
    ) async {
      final localId = (await tester.runAsync(
        () => seedConflict(
          db,
          base: orderDto(1),
          change: (r, id) => r.changeStatus(
            ownerUuid: seller.uuid,
            localId: id,
            target: OrderStatus.sent,
          ),
          error: httpError(404),
          server: null,
        ),
      ))!;
      await pump(tester, localId);

      expectActions([_discard]);
      expect(
        find.text(
          'Os itens dele não estão no aparelho, então só dá para descartar.',
        ),
        findsOneWidget,
      );
    });
  });

  group('recusado na validação', () {
    testWidgets('nunca enviado: diz o item com erro e oferece corrigir ou '
        'descartar', (tester) async {
      final localId = await seedRefused(tester);
      await pump(tester, localId);

      expect(find.text('O servidor recusou este pedido'), findsOneWidget);
      expect(
        find.text('Café Torrado 500g: O produto foi excluído.'),
        findsOneWidget,
      );
      expect(find.text('Servidor'), findsNothing);
      expectActions([_fix, _discard]);

      await tap(tester, _discard);
      await tap(tester, 'Descartar');
      expect(await orders(tester), isEmpty);
      expect(await queue(tester), isEmpty);
    });

    testWidgets('já existente no servidor: corrigir ou usar a do '
        'servidor', (tester) async {
      final localId = await seed(
        tester,
        error: httpError(
          422,
          fields: const {
            'notes': ['Observação inválida.'],
          },
        ),
        server: changedOnServer,
      );
      await pump(tester, localId);

      expect(find.text('O servidor recusou este pedido'), findsOneWidget);
      expect(find.text('Observação inválida.'), findsOneWidget);
      expect(find.text('Campos diferentes entre as versões'), findsNothing);
      expectActions([_fix, _useServer]);

      await tap(tester, _useServer);
      expect(find.text('Descartar pedido?'), findsNothing);
      final row = await order(tester, localId);
      expect(row.syncStatus, SyncStatus.synced);
      expect(row.version, 5);
      expect(await queue(tester), isEmpty);
    });

    testWidgets('corrigir abre o formulário no lugar da tela de '
        'conflito', (tester) async {
      final localId = await seedRefused(tester);
      final router = await pump(tester, localId);

      await tap(tester, _fix);

      expect(router.state.uri.path, AppRoutes.editOrderPath(localId));
      expect(find.byType(OrderFormPage), findsOneWidget);
      expect(find.text('O produto foi excluído.'), findsOneWidget);
      expect((await order(tester, localId)).syncStatus, SyncStatus.conflict);
    });
  });

  group('estados', () {
    testWidgets('carregando', (tester) async {
      final localId = await seed(tester, server: changedOnServer);
      await pumpOrdersApp(
        tester,
        db: db,
        ordersApi: api,
        catalogApi: catalog,
        now: now,
        initialLocation: AppRoutes.orderConflictPath(localId),
      );

      expect(find.bySemanticsLabel('Carregando conflito'), findsOneWidget);
      expectActions(const []);

      await settle(tester);
      expect(find.bySemanticsLabel('Carregando conflito'), findsNothing);
    });

    testWidgets('erro ao ler o conflito, e "Tentar de novo" lê outra '
        'vez', (tester) async {
      final localId = await seed(tester, server: changedOnServer);
      final snapshot = (await order(tester, localId)).conflictServerJson!;
      Future<void> setSnapshot(String value) => query(
        tester,
        () => db.customStatement('UPDATE orders SET conflict_server_json = ?', [
          value,
        ]),
      );
      await setSnapshot('{quebrado');
      await pump(tester, localId);

      expect(find.text('Não foi possível abrir o conflito'), findsOneWidget);
      expectActions(const []);

      await setSnapshot(snapshot);
      await tap(tester, 'Tentar de novo');

      expect(find.text('Não foi possível abrir o conflito'), findsNothing);
      expectActions([_keepMine, _useServer]);
    });

    testWidgets('pedido que não está mais em conflito', (tester) async {
      await pump(tester, 'nao-existe');

      expect(find.text('Nada para resolver'), findsOneWidget);
      expect(
        find.text('Este pedido não está mais em conflito.'),
        findsOneWidget,
      );
      expectActions(const []);

      await tap(tester, 'Voltar');
      expect(find.byType(OrdersPage), findsOneWidget);
    });

    testWidgets('se a gravação falhar, avisa e o conflito continua', (
      tester,
    ) async {
      final localId = await seed(tester, server: changedOnServer);
      await query(
        tester,
        () => db.customStatement(
          'CREATE TRIGGER fila_com_falha BEFORE DELETE ON sync_queue '
          "BEGIN SELECT RAISE(ABORT, 'disco cheio'); END",
        ),
      );
      await pump(tester, localId);

      await tap(tester, _useServer);

      expect(
        find.text('Não foi possível concluir. Tente de novo.'),
        findsOneWidget,
      );
      expectActions([_keepMine, _useServer]);
      expect((await order(tester, localId)).syncStatus, SyncStatus.conflict);
    });
  });
}
