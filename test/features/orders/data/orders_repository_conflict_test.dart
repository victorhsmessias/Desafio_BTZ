import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/sync/sync_queue_dao.dart';
import 'package:pedidos_em_campo/core/sync/sync_status.dart';
import 'package:pedidos_em_campo/features/catalog/domain/product.dart';
import 'package:pedidos_em_campo/features/orders/data/models/conflict_snapshot.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_sync_payload.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/conflict_reason.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_conflict.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_failures.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

import '../../../helpers/conflict_fixtures.dart';
import '../../../helpers/order_fixtures.dart';
import '../../../helpers/sync_test_setup.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

const _owner = 'user-1';
const _network = ApiException(kind: ApiErrorKind.network);

void main() {
  late AppDatabase db;
  late _MockOrdersApi api;
  late OrdersRepository repository;
  late SyncQueueDao queue;
  late int enqueued;

  setUpAll(() {
    registerFallbackValue(OrderStatus.draft);
    registerFallbackValue(coffeeInput(1));
  });

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    api = _MockOrdersApi();
    queue = SyncQueueDao(db);
    enqueued = 0;
    repository = ordersRepository(
      api: api,
      db: db,
      onEnqueued: () => enqueued++,
    );
  });
  tearDown(() => db.close());

  Future<void> editTo2(OrdersRepository r, String id) =>
      r.updateOrder(ownerUuid: _owner, localId: id, input: coffeeInput(2));

  Future<void> send(OrdersRepository r, String id) =>
      r.changeStatus(ownerUuid: _owner, localId: id, target: OrderStatus.sent);

  Future<void> editAndSend(OrdersRepository r, String id) async {
    await editTo2(r, id);
    await send(r, id);
  }

  Future<void> remove(OrdersRepository r, String id) =>
      r.deleteOrder(ownerUuid: _owner, localId: id);

  Future<String> conflict({
    int n = 1,
    LocalChange? change,
    ApiException? error,
    required OrderDto? server,
  }) => seedConflict(
    db,
    owner: _owner,
    base: orderDto(n, items: const [coffee]),
    change: change ?? editTo2,
    error: error ?? httpError(409, message: 'Versão desatualizada.'),
    server: server,
  );

  Future<String> refusedCreate() => seedRefusedCreate(
    db,
    owner: _owner,
    input: coffeeInput(2),
    fields: const {
      'items.0.product_uuid': ['O produto foi excluído.'],
    },
  );

  Future<OrderRow?> row(String localId) => (db.select(
    db.orders,
  )..where((o) => o.localId.equals(localId))).getSingleOrNull();

  Future<List<(String, int)>> items(String localId) async => [
    for (final item in await (db.select(
      db.orderItems,
    )..where((i) => i.orderLocalId.equals(localId))).get())
      (item.productUuid, item.quantity),
  ];

  Future<List<(SyncOperation, int?, OrderStatus?)>> ops(String localId) async =>
      [
        for (final item in await queue.forOrder(localId))
          if (OrderSyncPayload.decode(item.payloadJson) case final payload)
            (item.operation, payload.version, payload.status),
      ];

  void serverHas(OrderDto dto) =>
      when(() => api.get(dto.uuid)).thenAnswer((_) async => dto);

  Future<void> keepMine(String localId) =>
      repository.keepMine(ownerUuid: _owner, localId: localId);

  Future<OrderConflict?> read(String localId) =>
      repository.watchConflict(ownerUuid: _owner, localId: localId).first;

  Future<void> expectPendingWithoutConflict(
    String localId, {
    required int version,
  }) async {
    final saved = (await row(localId))!;
    expect(saved.syncStatus, SyncStatus.pending);
    expect(saved.version, version);
    expect(saved.conflictReason, isNull);
    expect(saved.conflictServerJson, isNull);
    expect(saved.lastError, isNull);
    for (final item in await queue.forOrder(localId)) {
      expect(item.isStopped, isFalse);
      expect(item.attempts, 0);
    }
  }

  final changedOnServer = orderDto(1, version: 5, items: const [sugar]);

  group('manter a minha', () {
    test('busca a versão atual e enfileira a edição sobre ela', () async {
      final localId = await conflict(server: changedOnServer);
      serverHas(changedOnServer);

      await keepMine(localId);

      verify(() => api.get('srv-1')).called(1);
      verifyNoMoreInteractions(api);
      expect(await ops(localId), [(SyncOperation.update, 5, null)]);
      final payload = OrderSyncPayload.decode(
        (await queue.forOrder(localId)).single.payloadJson,
      );
      expect(payload.input, coffeeInput(2));
      await expectPendingWithoutConflict(localId, version: 5);
      expect(await items(localId), [('prod-1', 2)]);
      expect(enqueued, 1);
    });

    test(
      'edição e envio: PUT e depois PATCH, os dois na versão nova',
      () async {
        final localId = await conflict(
          change: editAndSend,
          server: changedOnServer,
        );
        serverHas(changedOnServer);

        await keepMine(localId);

        expect(await ops(localId), [
          (SyncOperation.update, 5, null),
          (SyncOperation.changeStatus, 5, OrderStatus.sent),
        ]);
        expect((await row(localId))!.status, OrderStatus.sent);
      },
    );

    test('só o envio foi recusado, mas o conteúdo mudou lá: manda o conteúdo '
        'do aparelho antes do status', () async {
      final localId = await conflict(change: send, server: changedOnServer);
      serverHas(changedOnServer);

      await keepMine(localId);

      expect(await ops(localId), [
        (SyncOperation.update, 5, null),
        (SyncOperation.changeStatus, 5, OrderStatus.sent),
      ]);
      final payload = OrderSyncPayload.decode(
        (await queue.forOrder(localId)).first.payloadJson,
      );
      expect(payload.input!.items.single.productUuid, 'prod-1');
      expect(payload.input!.items.single.quantity, 12);
    });

    test('mesmo conteúdo nos dois lados: só o PATCH que falta', () async {
      final bumped = orderDto(1, version: 5, items: const [coffee]);
      final localId = await conflict(change: send, server: bumped);
      serverHas(bumped);

      await keepMine(localId);

      expect(await ops(localId), [
        (SyncOperation.changeStatus, 5, OrderStatus.sent),
      ]);
    });

    test('exclusão: enfileira o DELETE na versão atual e o pedido some da '
        'lista', () async {
      final localId = await conflict(change: remove, server: changedOnServer);
      serverHas(changedOnServer);
      expect((await read(localId))!.isDelete, isTrue);

      await keepMine(localId);

      expect(await ops(localId), [(SyncOperation.delete, 5, null)]);
      expect(await repository.watchOrders(ownerUuid: _owner).first, isEmpty);
    });

    test('o servidor mudou de novo: atualiza a versão mostrada, não envia '
        'nada e pede nova escolha', () async {
      final localId = await conflict(server: changedOnServer);
      final before = await ops(localId);
      serverHas(
        orderDto(1, version: 6, totalCents: 777, items: const [coffee, sugar]),
      );

      await expectLater(
        keepMine(localId),
        throwsA(isA<OrderConflictChangedException>()),
      );

      final shown = (await read(localId))!;
      expect(shown.reason, ConflictReason.stale);
      expect(shown.server!.version, 6);
      expect(shown.server!.totalCents, 777);
      expect(shown.server!.items, hasLength(2));
      expect(shown.mine.items.single.quantity, 2);
      expect(await ops(localId), before);
      expect((await queue.forOrder(localId)).single.isStopped, isTrue);
      expect(enqueued, 0);

      await keepMine(localId);
      expect(await ops(localId), [(SyncOperation.update, 6, null)]);
    });

    test('o servidor mudou de novo e já foi enviado: passa a oferecer o novo '
        'rascunho', () async {
      final localId = await conflict(server: changedOnServer);
      serverHas(
        orderDto(1, version: 6, status: OrderStatus.sent, items: const [sugar]),
      );

      await expectLater(
        keepMine(localId),
        throwsA(isA<OrderConflictChangedException>()),
      );

      final shown = (await read(localId))!;
      expect(shown.reason, ConflictReason.statusBlocked);
      expect(shown.canKeepMine, isFalse);
      expect(shown.canSaveAsDraft, isTrue);
    });

    test('o servidor mudou para o mesmo que está no aparelho: fica '
        'sincronizado', () async {
      final localId = await conflict(change: send, server: changedOnServer);
      serverHas(
        orderDto(
          1,
          version: 6,
          status: OrderStatus.sent,
          items: const [coffee],
        ),
      );

      await keepMine(localId);

      final saved = (await row(localId))!;
      expect(saved.syncStatus, SyncStatus.synced);
      expect(saved.version, 6);
      expect(await queue.forOrder(localId), isEmpty);
    });

    test('o pedido foi excluído lá enquanto isso: vira conflito de '
        'excluído', () async {
      final localId = await conflict(server: changedOnServer);
      when(() => api.get('srv-1')).thenThrow(httpError(404));

      await expectLater(
        keepMine(localId),
        throwsA(isA<OrderConflictChangedException>()),
      );

      final shown = (await read(localId))!;
      expect(shown.reason, ConflictReason.deleted);
      expect(shown.server, isNull);
      expect(await items(localId), [('prod-1', 2)]);
    });

    test('exclusão de pedido que já não existe lá: sai do aparelho', () async {
      final localId = await conflict(change: remove, server: changedOnServer);
      when(() => api.get('srv-1')).thenThrow(httpError(404));

      await keepMine(localId);

      expect(await row(localId), isNull);
      expect(await queue.forUser(_owner), isEmpty);
    });

    for (final (name, error) in [
      ('sem rede', _network),
      ('timeout', const ApiException(kind: ApiErrorKind.timeout)),
      ('servidor com erro', httpError(503)),
    ]) {
      test('$name: usa a versão mostrada na tela e enfileira', () async {
        final localId = await conflict(server: changedOnServer);
        when(() => api.get('srv-1')).thenThrow(error);

        await keepMine(localId);

        expect(await ops(localId), [(SyncOperation.update, 5, null)]);
        await expectPendingWithoutConflict(localId, version: 5);
      });
    }

    test('depois de escolhida, a versão do aparelho é enviada e o pedido '
        'sincroniza', () async {
      final localId = await conflict(
        change: editAndSend,
        server: changedOnServer,
      );
      serverHas(changedOnServer);
      await keepMine(localId);
      when(() => api.update('srv-1', coffeeInput(2), version: 5))
          .thenAnswer((_) async => orderDto(1, version: 6));
      when(() => api.changeStatus('srv-1', OrderStatus.sent, version: 6))
          .thenAnswer(
            (_) async => orderDto(1, version: 7, status: OrderStatus.sent),
          );

      await ordersSyncEngine(
        api: api,
        db: db,
        currentUser: () => _owner,
        clock: () => fixtureBase,
      ).run();

      final saved = (await row(localId))!;
      expect(saved.syncStatus, SyncStatus.synced);
      expect(saved.status, OrderStatus.sent);
      expect(saved.version, 7);
      expect(await queue.forUser(_owner), isEmpty);
    });

    test('resolvido por outro caminho durante a busca: não enfileira '
        'nada', () async {
      final localId = await conflict(server: changedOnServer);
      final response = Completer<OrderDto>();
      when(() => api.get('srv-1')).thenAnswer((_) => response.future);

      final keeping = expectLater(
        keepMine(localId),
        throwsA(isA<OrderConflictChangedException>()),
      );
      await pumpEventQueue();
      await repository.useServerVersion(ownerUuid: _owner, localId: localId);
      response.complete(changedOnServer);
      await keeping;

      expect(await ops(localId), isEmpty);
      expect((await row(localId))!.syncStatus, SyncStatus.synced);
    });

    test('só vale para a divergência de versão', () async {
      final blocked = await conflict(
        server: orderDto(
          1,
          version: 2,
          status: OrderStatus.sent,
          items: const [coffee],
        ),
      );
      final invalid = await refusedCreate();

      for (final localId in [blocked, invalid]) {
        await expectLater(
          keepMine(localId),
          throwsA(isA<OrderConflictChangedException>()),
        );
      }
      verifyZeroInteractions(api);
    });
  });

  group('usar a do servidor', () {
    test('sobrescreve pedido e itens e limpa só a fila dele', () async {
      final localId = await conflict(
        change: editAndSend,
        server: changedOnServer,
      );
      final other = await conflict(
        n: 2,
        server: orderDto(2, version: 9, items: const [sugar]),
      );
      final pending = await repository.createOrder(
        ownerUuid: _owner,
        input: coffeeInput(3),
      );

      await repository.useServerVersion(ownerUuid: _owner, localId: localId);

      final saved = (await row(localId))!;
      expect(saved.syncStatus, SyncStatus.synced);
      expect(saved.status, OrderStatus.draft);
      expect(saved.version, 5);
      expect(saved.notes, 'Pedido 1');
      expect(saved.totalCents, 5085);
      expect(saved.conflictReason, isNull);
      expect(saved.conflictServerJson, isNull);
      expect(saved.lastError, isNull);
      expect(await items(localId), [('prod-2', 8)]);
      expect(await ops(localId), isEmpty);
      expect(await ops(other), hasLength(1));
      expect(await ops(pending), hasLength(1));
      expect((await row(other))!.syncStatus, SyncStatus.conflict);
      verifyZeroInteractions(api);
    });

    test('desiste da exclusão recusada', () async {
      final localId = await conflict(change: remove, server: changedOnServer);

      await repository.useServerVersion(ownerUuid: _owner, localId: localId);

      expect(await ops(localId), isEmpty);
      expect(
        (await repository.watchOrders(ownerUuid: _owner).first).single.localId,
        localId,
      );
    });

    test('excluído no servidor: apaga do aparelho só ele', () async {
      final localId = await conflict(error: httpError(404), server: null);
      final other = await repository.createOrder(
        ownerUuid: _owner,
        input: coffeeInput(3),
      );

      await repository.useServerVersion(ownerUuid: _owner, localId: localId);

      expect(await row(localId), isNull);
      expect(await items(localId), isEmpty);
      expect(await ops(localId), isEmpty);
      expect(await row(other), isNotNull);
      expect(await ops(other), hasLength(1));
    });

    test('criação recusada: apaga do aparelho', () async {
      final localId = await refusedCreate();

      await repository.useServerVersion(ownerUuid: _owner, localId: localId);

      expect(await row(localId), isNull);
      expect(await queue.forUser(_owner), isEmpty);
    });

    test('pedido sem conflito não é tocado', () async {
      final localId = await repository.createOrder(
        ownerUuid: _owner,
        input: coffeeInput(3),
      );

      await expectLater(
        repository.useServerVersion(ownerUuid: _owner, localId: localId),
        throwsA(isA<OrderConflictChangedException>()),
      );
      expect((await row(localId))!.syncStatus, SyncStatus.pending);
      expect(await ops(localId), hasLength(1));
    });
  });

  group('salvar como novo rascunho', () {
    const me = OrderSeller(uuid: _owner, name: 'Bia Vendedora');

    test('original já enviado: cria outro pedido com a minha versão e o '
        'original fica como no servidor', () async {
      final localId = await conflict(
        change: editAndSend,
        server: orderDto(
          1,
          version: 5,
          status: OrderStatus.sent,
          items: const [sugar],
        ),
      );
      expect((await row(localId))!.conflictReason, 'status_blocked');

      final newId = await repository.saveAsNewDraft(
        ownerUuid: _owner,
        localId: localId,
        seller: me,
      );

      expect(newId, isNot(localId));
      final draft = (await row(newId))!;
      expect(draft.serverUuid, isNull);
      expect(draft.version, isNull);
      expect(draft.status, OrderStatus.draft);
      expect(draft.syncStatus, SyncStatus.pending);
      expect(draft.notes, 'Minha observação');
      expect(draft.customerUuid, 'cust-1');
      expect(draft.sellerName, 'Bia Vendedora');
      expect(draft.totalCents, 3780);
      expect(await items(newId), [('prod-1', 2)]);
      expect(await ops(newId), [(SyncOperation.create, null, null)]);

      final original = (await row(localId))!;
      expect(original.syncStatus, SyncStatus.synced);
      expect(original.status, OrderStatus.sent);
      expect(original.version, 5);
      expect(await items(localId), [('prod-2', 8)]);
      expect(await ops(localId), isEmpty);
      expect(enqueued, 1);
    });

    test('original excluído no servidor: só o novo fica no aparelho', () async {
      final localId = await conflict(error: httpError(404), server: null);

      final newId = await repository.saveAsNewDraft(
        ownerUuid: _owner,
        localId: localId,
        seller: me,
      );

      expect(await row(localId), isNull);
      expect((await db.select(db.orders).get()).single.localId, newId);
      expect(await items(newId), [('prod-1', 2)]);
      expect(
        (await queue.forUser(_owner)).single.operation,
        SyncOperation.create,
      );
    });

    test('sem os itens no aparelho não há o que copiar e nada muda', () async {
      final localId = await seedConflict(
        db,
        owner: _owner,
        base: orderDto(1),
        change: send,
        error: httpError(404),
        server: null,
      );

      await expectLater(
        repository.saveAsNewDraft(ownerUuid: _owner, localId: localId),
        throwsA(
          isA<OrderNotEditableException>().having(
            (e) => e.itemsMissing,
            'itemsMissing',
            true,
          ),
        ),
      );
      expect((await read(localId))!.canSaveAsDraft, isFalse);
      expect(await db.select(db.orders).get(), hasLength(1));
    });

    test('se o novo não puder ser gravado, o conflito continua', () async {
      final localId = await conflict(error: httpError(404), server: null);
      await db.customStatement(
        'CREATE TRIGGER fila_com_falha BEFORE INSERT ON sync_queue '
        "BEGIN SELECT RAISE(ABORT, 'disco cheio'); END",
      );

      await expectLater(
        repository.saveAsNewDraft(ownerUuid: _owner, localId: localId),
        throwsA(anything),
      );

      expect((await db.select(db.orders).get()).single.localId, localId);
      expect((await row(localId))!.syncStatus, SyncStatus.conflict);
      expect(enqueued, 0);
    });

    test('não vale para a divergência de versão', () async {
      final localId = await conflict(server: changedOnServer);

      await expectLater(
        repository.saveAsNewDraft(ownerUuid: _owner, localId: localId),
        throwsA(isA<OrderConflictChangedException>()),
      );
      expect(await db.select(db.orders).get(), hasLength(1));
    });
  });

  group('durante o conflito', () {
    final servers = <ConflictReason, OrderDto?>{
      ConflictReason.stale: changedOnServer,
      ConflictReason.statusBlocked: orderDto(
        1,
        version: 2,
        status: OrderStatus.sent,
        items: const [coffee],
      ),
      ConflictReason.deleted: null,
    };
    for (final MapEntry(key: reason, value: server) in servers.entries) {
      test('${reason.value}: enviar e excluir ficam bloqueados', () async {
        final localId = await conflict(
          error: server == null ? httpError(404) : null,
          server: server,
        );
        expect((await row(localId))!.conflictReason, reason.value);
        final before = await row(localId);

        for (final action in [send, remove]) {
          await expectLater(
            action(repository, localId),
            throwsA(isA<OrderConflictException>()),
          );
        }

        expect(await row(localId), before);
        expect(await ops(localId), hasLength(1));
        expect(enqueued, 0);
      });
    }

    test('salvar um formulário que já estava aberto grava a edição sem '
        'resolver o conflito, e "manter a minha" a envia', () async {
      final localId = await conflict(server: changedOnServer);
      final before = (await row(localId))!;

      await repository.updateOrder(
        ownerUuid: _owner,
        localId: localId,
        input: coffeeInput(9, notes: 'Digitado depois'),
      );

      final saved = (await row(localId))!;
      expect(saved.syncStatus, SyncStatus.conflict);
      expect(saved.conflictReason, before.conflictReason);
      expect(saved.conflictServerJson, before.conflictServerJson);
      expect(saved.lastError, before.lastError);
      expect(saved.notes, 'Digitado depois');
      expect(await items(localId), [('prod-1', 9)]);

      when(() => api.get('srv-1')).thenAnswer((_) async => changedOnServer);
      await repository.keepMine(ownerUuid: _owner, localId: localId);

      final queued = (await queue.forOrder(localId)).single;
      expect(
        OrderSyncPayload.decode(queued.payloadJson).input,
        coffeeInput(9, notes: 'Digitado depois'),
      );
    });

    test('com a exclusão em conflito, editar continua bloqueado', () async {
      final localId = await conflict(change: remove, server: changedOnServer);
      await expectLater(
        editTo2(repository, localId),
        throwsA(isA<OrderConflictException>()),
      );
    });

    test('invalid: enviar e excluir bloqueados, editar corrige e volta a '
        'pendente', () async {
      final localId = await refusedCreate();
      for (final action in [send, remove]) {
        await expectLater(
          action(repository, localId),
          throwsA(isA<OrderConflictException>()),
        );
      }

      await repository.updateOrder(
        ownerUuid: _owner,
        localId: localId,
        input: coffeeInput(7),
      );

      final saved = (await row(localId))!;
      expect(saved.syncStatus, SyncStatus.pending);
      expect(saved.conflictReason, isNull);
      expect(saved.conflictServerJson, isNull);
      expect(saved.lastError, isNull);
      final queued = (await queue.forOrder(localId)).single;
      expect(queued.operation, SyncOperation.create);
      expect(queued.isStopped, isFalse);
      expect(queued.attempts, 0);
      expect(OrderSyncPayload.decode(queued.payloadJson).input, coffeeInput(7));
      expect(enqueued, 1);
    });

    test('invalid já marcado como enviado: corrigir mantém o envio na '
        'fila', () async {
      final localId = await conflict(
        change: editAndSend,
        error: httpError(
          422,
          fields: const {
            'notes': ['Observação inválida.'],
          },
        ),
        server: orderDto(1, items: const [coffee]),
      );
      expect((await row(localId))!.conflictReason, 'invalid');

      await repository.updateOrder(
        ownerUuid: _owner,
        localId: localId,
        input: coffeeInput(7),
      );

      expect(await ops(localId), [
        (SyncOperation.update, 1, null),
        (SyncOperation.changeStatus, 1, OrderStatus.sent),
      ]);
      await expectPendingWithoutConflict(localId, version: 1);
      expect((await row(localId))!.status, OrderStatus.sent);
    });
  });

  group('contadores', () {
    test('as pendências não incluem conflitos, e os conflitos são só do '
        'usuário', () async {
      final first = await conflict(server: changedOnServer);
      final second = await conflict(
        n: 2,
        server: orderDto(2, version: 2, items: const [sugar]),
      );
      await repository.createOrder(ownerUuid: _owner, input: coffeeInput(1));
      await seedConflict(
        db,
        owner: 'user-2',
        base: orderDto(3, items: const [coffee]),
        change: (r, id) => r.updateOrder(
          ownerUuid: 'user-2',
          localId: id,
          input: coffeeInput(2),
        ),
        error: httpError(409),
        server: orderDto(3, version: 2, items: const [sugar]),
      );

      expect(await repository.watchPendingCount(_owner).first, 1);
      expect(await repository.watchConflictIds(_owner).first, [first, second]);
      expect(await repository.watchPendingCount('user-2').first, 0);

      await repository.useServerVersion(ownerUuid: _owner, localId: first);
      expect(await repository.watchConflictIds(_owner).first, [second]);
      expect(await repository.watchPendingCount(_owner).first, 1);
    });

    test('manter a minha devolve o pedido às pendências', () async {
      final localId = await conflict(server: changedOnServer);
      serverHas(changedOnServer);
      expect(await repository.watchPendingCount(_owner).first, 0);

      await keepMine(localId);

      expect(await repository.watchPendingCount(_owner).first, 1);
      expect(await repository.watchConflictIds(_owner).first, isEmpty);
    });
  });

  group('watchConflict', () {
    test('traz as duas versões, os erros e as unidades', () async {
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              uuid: 'prod-1',
              sku: 'CAF-500',
              name: 'Café Torrado 500g',
              unit: 'BOX',
              priceCents: 1890,
              cachedAt: fixtureBase,
            ),
          );
      final localId = await conflict(
        error: httpError(
          422,
          message: 'Dados inválidos.',
          fields: const {
            'items.0.quantity': ['Quantidade inválida.'],
          },
        ),
        server: orderDto(1, items: const [sugar]),
      );

      final shown = (await read(localId))!;

      expect(shown.reason, ConflictReason.invalid);
      expect(shown.mine.items.single.quantity, 2);
      expect(shown.server!.items, [sugar]);
      expect(shown.isDelete, isFalse);
      expect(shown.validation.items, {
        0: ['Quantidade inválida.'],
      });
      expect(shown.unitByProduct, {'prod-1': ProductUnit.box});
    });

    test('sem os itens no aparelho, a minha versão usa o conteúdo do servidor '
        'com o meu status', () async {
      final localId = await seedConflict(
        db,
        owner: _owner,
        base: orderDto(1),
        change: send,
        error: httpError(409),
        server: changedOnServer,
      );

      final shown = (await read(localId))!;

      expect(shown.reason, ConflictReason.stale);
      expect(shown.mine.items, [sugar]);
      expect(shown.mine.status, OrderStatus.sent);
      expect(shown.server!.status, OrderStatus.draft);
    });

    test('fora de conflito, ou de outro usuário, é nulo', () async {
      final pending = await repository.createOrder(
        ownerUuid: _owner,
        input: coffeeInput(1),
      );
      final localId = await conflict(server: changedOnServer);

      expect(await read(pending), isNull);
      expect(await read('nao-existe'), isNull);
      expect(
        await repository
            .watchConflict(ownerUuid: 'user-2', localId: localId)
            .first,
        isNull,
      );
    });

    test('emite de novo quando o conflito é resolvido', () async {
      final localId = await conflict(server: changedOnServer);
      final seen = <ConflictReason?>[];
      final subscription = repository
          .watchConflict(ownerUuid: _owner, localId: localId)
          .listen((c) => seen.add(c?.reason));
      addTearDown(subscription.cancel);
      await pumpEventQueue();

      await repository.useServerVersion(ownerUuid: _owner, localId: localId);
      await pumpEventQueue();

      expect(seen.first, ConflictReason.stale);
      expect(seen.last, isNull);
    });
  });

  test('o snapshot guardado é o pedido do servidor, por inteiro', () async {
    final localId = await conflict(server: changedOnServer);

    final snapshot = ConflictSnapshot.decode(
      (await row(localId))!.conflictServerJson,
    );

    expect(snapshot.order!.toJson(), changedOnServer.toJson());
  });
}
