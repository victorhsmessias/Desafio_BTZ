import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/sync/sync_engine.dart';
import 'package:pedidos_em_campo/core/sync/sync_queue_dao.dart';
import 'package:pedidos_em_campo/core/sync/sync_status.dart';
import 'package:pedidos_em_campo/features/orders/data/models/conflict_snapshot.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/conflict_reason.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_item.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

import '../../../helpers/conflict_fixtures.dart';
import '../../../helpers/order_fixtures.dart';
import '../../../helpers/sync_test_setup.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

const _owner = 'user-1';
const _network = ApiException(kind: ApiErrorKind.network);
const _timeout = ApiException(kind: ApiErrorKind.timeout);

void main() {
  late AppDatabase db;
  late _MockOrdersApi api;
  late OrdersRepository repository;
  late SyncQueueDao queue;
  late SyncEngine engine;
  late DateTime now;
  late List<String> notices;
  late int pauses;

  setUpAll(() {
    registerFallbackValue(OrderStatus.draft);
    registerFallbackValue(coffeeInput(1));
  });

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    api = _MockOrdersApi();
    now = fixtureBase;
    notices = [];
    pauses = 0;
    queue = SyncQueueDao(db);
    repository = ordersRepository(api: api, db: db, clock: () => now);
    engine = ordersSyncEngine(
      api: api,
      db: db,
      currentUser: () => _owner,
      clock: () => now,
      pause: () => pauses++,
      notify: notices.add,
    );
  });
  tearDown(() => db.close());

  Future<OrderRow?> row(String localId) => (db.select(
    db.orders,
  )..where((o) => o.localId.equals(localId))).getSingleOrNull();

  Future<List<(String, int)>> items(String localId) async => [
    for (final item in await (db.select(
      db.orderItems,
    )..where((i) => i.orderLocalId.equals(localId))).get())
      (item.productUuid, item.quantity),
  ];

  Future<String> seed(OrderDto dto) async {
    when(
      () => api.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    ).thenAnswer((_) async => pageOf([dto]));
    when(() => api.get(dto.uuid)).thenAnswer((_) async => dto);
    await repository.fetchPage(ownerUuid: _owner, page: 1);
    final localId = (await (db.select(
      db.orders,
    )..where((o) => o.serverUuid.equals(dto.uuid))).getSingle()).localId;
    await repository.fetchDetail(ownerUuid: _owner, localId: localId);
    clearInteractions(api);
    return localId;
  }

  Future<void> edit(String localId, int quantity, {String? notes}) =>
      repository.updateOrder(
        ownerUuid: _owner,
        localId: localId,
        input: coffeeInput(quantity, notes: notes),
      );

  Future<void> send(String localId) => repository.changeStatus(
    ownerUuid: _owner,
    localId: localId,
    target: OrderStatus.sent,
  );

  Future<void> remove(String localId) =>
      repository.deleteOrder(ownerUuid: _owner, localId: localId);

  void refuseAll(Object error) {
    when(() => api.update(any(), any(), version: any(named: 'version')))
        .thenThrow(error);
    when(() => api.changeStatus(any(), any(), version: any(named: 'version')))
        .thenThrow(error);
    when(() => api.delete(any(), version: any(named: 'version')))
        .thenThrow(error);
    when(() => api.create(any())).thenThrow(error);
  }

  void serverHas(OrderDto dto) =>
      when(() => api.get(dto.uuid)).thenAnswer((_) async => dto);

  void serverFails(Object error) => when(() => api.get(any())).thenThrow(error);

  Future<void> expectConflict(
    String localId,
    ConflictReason reason, {
    required String? serverUuid,
    int? serverVersion,
  }) async {
    final saved = (await row(localId))!;
    expect(saved.syncStatus, SyncStatus.conflict);
    expect(saved.conflictReason, reason.value);
    expect(saved.lastError, isNotEmpty);
    final snapshot = ConflictSnapshot.decode(saved.conflictServerJson);
    expect(snapshot.order?.uuid, serverUuid);
    expect(snapshot.order?.version, serverVersion);
    expect((await queue.forOrder(localId)).first.isStopped, isTrue);
  }

  Future<void> expectPendingInBackoff(String localId) async {
    final saved = (await row(localId))!;
    expect(saved.syncStatus, SyncStatus.pending);
    expect(saved.conflictReason, isNull);
    expect(saved.conflictServerJson, isNull);
    final head = (await queue.forOrder(localId)).first;
    expect(head.isStopped, isFalse);
    expect(head.nextAttemptAt, isNotNull);
  }

  group('409 com o pedido ainda em rascunho no servidor (E35)', () {
    test(
      'edição: guarda a versão do servidor e mantém a do aparelho',
      () async {
        final localId = await seed(orderDto(1, items: [coffee]));
        await edit(localId, 2, notes: 'Minha');
        refuseAll(httpError(409, message: 'Versão desatualizada.'));
        serverHas(orderDto(1, version: 5, totalCents: 4392, items: [sugar]));

        await engine.run();

        await expectConflict(
          localId,
          ConflictReason.stale,
          serverUuid: 'srv-1',
          serverVersion: 5,
        );
        final saved = (await row(localId))!;
        expect(saved.lastError, 'Versão desatualizada.');
        expect(saved.version, 1);
        expect(saved.notes, 'Minha');
        expect(await items(localId), [('prod-1', 2)]);
        final server = ConflictSnapshot.decode(saved.conflictServerJson).order!;
        expect(server.totalCents, 4392);
        expect(server.items, [sugar]);
        verify(() => api.get('srv-1')).called(1);
        expect(notices, isEmpty);
      },
    );

    test('envio: também compara o conteúdo, que mudou lá', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await send(localId);
      refuseAll(httpError(409));
      serverHas(orderDto(1, version: 2, items: [sugar]));

      await engine.run();

      await expectConflict(
        localId,
        ConflictReason.stale,
        serverUuid: 'srv-1',
        serverVersion: 2,
      );
      expect((await row(localId))!.status, OrderStatus.sent);
    });

    test('exclusão: o pedido reaparece na lista em conflito', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await remove(localId);
      refuseAll(httpError(409));
      serverHas(orderDto(1, version: 2, items: [coffee]));
      expect(await repository.watchOrders(ownerUuid: _owner).first, isEmpty);

      await engine.run();

      await expectConflict(
        localId,
        ConflictReason.stale,
        serverUuid: 'srv-1',
        serverVersion: 2,
      );
      expect(
        (await repository.watchOrders(ownerUuid: _owner).first).single.localId,
        localId,
      );
    });
  });

  group('409 com o status do servidor impedindo a operação (E34)', () {
    test('edição de pedido já enviado', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await edit(localId, 2);
      refuseAll(httpError(409));
      serverHas(
        orderDto(1, version: 2, status: OrderStatus.sent, items: [coffee]),
      );

      await engine.run();

      await expectConflict(
        localId,
        ConflictReason.statusBlocked,
        serverUuid: 'srv-1',
        serverVersion: 2,
      );
    });

    test('exclusão de pedido já faturado', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await remove(localId);
      refuseAll(httpError(409));
      serverHas(
        orderDto(1, version: 3, status: OrderStatus.invoiced, items: [coffee]),
      );

      await engine.run();

      await expectConflict(
        localId,
        ConflictReason.statusBlocked,
        serverUuid: 'srv-1',
        serverVersion: 3,
      );
    });
  });

  group('409 sem diferença entre as versões', () {
    test('edição que já tinha chegado: adota a versão do servidor e limpa a '
        'fila', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await edit(localId, 2, notes: 'Pedido 1');
      refuseAll(httpError(409));
      serverHas(
        orderDto(
          1,
          version: 2,
          totalCents: 2000,
          items: const [
            OrderItem(
              productUuid: 'prod-1',
              productName: 'Café Torrado 500g',
              quantity: 2,
              unitPriceCents: 1000,
              totalCents: 2000,
              position: 1,
            ),
          ],
        ),
      );

      await engine.run();

      final saved = (await row(localId))!;
      expect(saved.syncStatus, SyncStatus.synced);
      expect(saved.conflictReason, isNull);
      expect(saved.conflictServerJson, isNull);
      expect(saved.lastError, isNull);
      expect(saved.version, 2);
      expect(saved.totalCents, 2000, reason: 'vale o total do servidor');
      expect(await queue.forOrder(localId), isEmpty);
    });

    test('editar e enviar com a resposta da edição perdida: segue só com o '
        'envio', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await edit(localId, 2, notes: 'Pedido 1');
      await send(localId);
      refuseAll(httpError(409));
      const two = OrderItem(
        productUuid: 'prod-1',
        productName: 'Café Torrado 500g',
        quantity: 2,
        unitPriceCents: 1890,
        totalCents: 3780,
        position: 1,
      );
      serverHas(orderDto(1, version: 4, items: const [two]));
      when(() => api.changeStatus('srv-1', OrderStatus.sent, version: 4))
          .thenAnswer(
            (_) async => orderDto(
              1,
              version: 5,
              status: OrderStatus.sent,
              items: const [two],
            ),
          );

      await engine.run();

      final saved = (await row(localId))!;
      expect(saved.syncStatus, SyncStatus.synced);
      expect(saved.status, OrderStatus.sent);
      expect(saved.version, 5);
      expect(await queue.forOrder(localId), isEmpty);
    });

    test('envio recusado com o mesmo conteúdo, mas ainda em rascunho lá, '
        'continua sendo conflito', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await send(localId);
      refuseAll(httpError(409));
      serverHas(orderDto(1, version: 2, items: [coffee]));

      await engine.run();

      await expectConflict(
        localId,
        ConflictReason.stale,
        serverUuid: 'srv-1',
        serverVersion: 2,
      );
    });

    test('envio que já tinha chegado', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await send(localId);
      refuseAll(httpError(409));
      serverHas(
        orderDto(1, version: 2, status: OrderStatus.sent, items: [coffee]),
      );

      await engine.run();

      final saved = (await row(localId))!;
      expect(saved.syncStatus, SyncStatus.synced);
      expect(saved.status, OrderStatus.sent);
      expect(saved.version, 2);
      expect(await queue.forOrder(localId), isEmpty);
    });
  });

  group('404', () {
    for (final (name, change) in [
      ('edição', (String id) => edit(id, 2)),
      ('envio', send),
    ]) {
      test('$name de pedido excluído no servidor: conflito, com tudo salvo no '
          'aparelho', () async {
        final localId = await seed(orderDto(1, items: [coffee]));
        await change(localId);
        refuseAll(httpError(404));

        await engine.run();

        await expectConflict(localId, ConflictReason.deleted, serverUuid: null);
        expect(
          (await row(localId))!.lastError,
          'Este pedido não existe mais no servidor.',
        );
        expect(await items(localId), hasLength(1));
        verifyNever(() => api.get(any()));
      });
    }

    test('409 e o pedido some antes de ser baixado: excluído', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await edit(localId, 2);
      refuseAll(httpError(409));
      serverFails(httpError(404));

      await engine.run();

      await expectConflict(localId, ConflictReason.deleted, serverUuid: null);
    });

    test('na exclusão, mesmo descoberto só depois de um 409, conta como '
        'sucesso', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await remove(localId);
      refuseAll(httpError(409));
      serverFails(httpError(404));

      await engine.run();

      expect(await row(localId), isNull);
      expect(await queue.forUser(_owner), isEmpty);
    });
  });

  group('422', () {
    const fields = {
      'items.0.product_uuid': ['O produto foi excluído.'],
      'notes': ['Observação longa demais.'],
    };

    test('create: conflito com os erros por campo e sem versão do '
        'servidor', () async {
      final localId = await repository.createOrder(
        ownerUuid: _owner,
        input: coffeeInput(2),
      );
      refuseAll(httpError(422, fields: fields));

      await engine.run();

      await expectConflict(localId, ConflictReason.invalid, serverUuid: null);
      final saved = (await row(localId))!;
      expect(
        ConflictSnapshot.decode(saved.conflictServerJson).fieldErrors,
        fields,
      );
      expect(
        saved.lastError,
        'O produto foi excluído.\nObservação longa demais.',
      );
      verifyNever(() => api.get(any()));
    });

    test('update: conflito com os erros e a versão do servidor', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await edit(localId, 2);
      refuseAll(httpError(422, fields: fields));
      serverHas(orderDto(1, items: [coffee]));

      await engine.run();

      await expectConflict(
        localId,
        ConflictReason.invalid,
        serverUuid: 'srv-1',
        serverVersion: 1,
      );
      expect(
        ConflictSnapshot.decode((await row(localId))!.conflictServerJson)
            .fieldErrors,
        fields,
      );
    });

    test('update de pedido que também já foi enviado lá: não há o que '
        'corrigir', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await edit(localId, 2);
      refuseAll(httpError(422, fields: fields));
      serverHas(
        orderDto(1, version: 2, status: OrderStatus.sent, items: [coffee]),
      );

      await engine.run();

      await expectConflict(
        localId,
        ConflictReason.statusBlocked,
        serverUuid: 'srv-1',
        serverVersion: 2,
      );
    });
  });

  group('403', () {
    for (final (name, change) in [('envio', send), ('exclusão', remove)]) {
      test('$name: descarta a ação, volta ao estado do servidor e avisa uma '
          'vez', () async {
        final localId = await seed(orderDto(1, items: [coffee]));
        await change(localId);
        refuseAll(httpError(403, message: 'Só o administrador pode.'));
        serverHas(orderDto(1, version: 4, totalCents: 99, items: [sugar]));

        await engine.run();
        await engine.run(ignoreBackoff: true);

        final saved = (await row(localId))!;
        expect(saved.syncStatus, SyncStatus.synced);
        expect(saved.status, OrderStatus.draft);
        expect(saved.version, 4);
        expect(saved.totalCents, 99);
        expect(await items(localId), [('prod-2', 8)]);
        expect(await queue.forOrder(localId), isEmpty);
        expect(
          (await repository.watchOrders(ownerUuid: _owner).first),
          hasLength(1),
        );
        expect(notices, [
          'Só o administrador pode.\nO pedido de Cliente 1 Ltda voltou ao '
              'estado do servidor.',
        ]);
      });
    }

    test('limpa também as mudanças seguintes do mesmo pedido', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await send(localId);
      await repository.changeStatus(
        ownerUuid: _owner,
        localId: localId,
        target: OrderStatus.invoiced,
      );
      final other = await repository.createOrder(
        ownerUuid: _owner,
        input: coffeeInput(3),
      );
      refuseAll(httpError(403));
      serverHas(orderDto(1, items: [coffee]));

      await engine.run();

      expect(await queue.forOrder(localId), isEmpty);
      expect(await queue.forOrder(other), hasLength(1));
      verify(
        () => api.changeStatus(any(), any(), version: any(named: 'version')),
      ).called(1);
    });

    test('edição: não apaga o que foi digitado, vira conflito', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await edit(localId, 2);
      refuseAll(httpError(403));
      serverHas(orderDto(1, version: 2, items: [coffee]));

      await engine.run();

      await expectConflict(
        localId,
        ConflictReason.statusBlocked,
        serverUuid: 'srv-1',
        serverVersion: 2,
      );
      expect(await items(localId), [('prod-1', 2)]);
      expect(notices, isEmpty);
    });

    test('sem conseguir baixar o pedido, a ação não é descartada', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await send(localId);
      refuseAll(httpError(403));
      serverFails(_network);

      await engine.run();

      await expectPendingInBackoff(localId);
      expect((await row(localId))!.status, OrderStatus.sent);
      expect(notices, isEmpty);
    });
  });

  group('falha ao baixar a versão do servidor depois da recusa', () {
    for (final (name, error, networkFailed) in [
      ('sem rede', _network, true),
      ('timeout', _timeout, true),
      ('503', httpError(503), false),
      ('429', httpError(429), false),
    ]) {
      test('$name: fica pendente em backoff e o conflito sai na próxima '
          'tentativa', () async {
        final localId = await seed(orderDto(1, items: [coffee]));
        await edit(localId, 2);
        refuseAll(httpError(409));
        serverFails(error);

        final result = await engine.run();

        await expectPendingInBackoff(localId);
        expect(result.networkFailed, networkFailed);
        expect(result.nextAttemptAt, now.add(const Duration(seconds: 2)));
        expect(pauses, 0);

        serverHas(orderDto(1, version: 2, items: [coffee]));
        now = now.add(const Duration(seconds: 2));
        await engine.run();
        await expectConflict(
          localId,
          ConflictReason.stale,
          serverUuid: 'srv-1',
          serverVersion: 2,
        );
      });
    }

    test('401: pausa a fila e o pedido segue pendente', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await edit(localId, 2);
      refuseAll(httpError(409));
      serverFails(httpError(401));

      final result = await engine.run();

      expect(pauses, 1);
      expect(result.nextAttemptAt, isNull);
      await expectPendingInBackoff(localId);
      expect(await items(localId), [('prod-1', 2)]);
    });
  });

  for (final (name, error) in [
    ('429', httpError(429)),
    ('500', httpError(500)),
    ('timeout', _timeout),
  ]) {
    test(
      '$name na edição não é recusa: backoff, sem baixar o pedido',
      () async {
        final localId = await seed(orderDto(1, items: [coffee]));
        await edit(localId, 2);
        refuseAll(error);

        final result = await engine.run();

        await expectPendingInBackoff(localId);
        expect(result.nextAttemptAt, now.add(const Duration(seconds: 2)));
        verifyNever(() => api.get(any()));
        expect(pauses, 0);
      },
    );
  }

  test('editar enquanto a versão do servidor é baixada: a edição nova é '
      'enviada e não há conflito', () async {
    final localId = await seed(orderDto(1, items: [coffee]));
    await edit(localId, 2);
    refuseAll(httpError(409));
    final response = Completer<OrderDto>();
    when(() => api.get('srv-1')).thenAnswer((_) => response.future);
    final run = engine.run();
    await pumpEventQueue();

    await edit(localId, 7);
    when(() => api.update('srv-1', coffeeInput(7, notes: null), version: 1))
        .thenAnswer((_) async => orderDto(1, version: 2, items: [coffee]));
    response.complete(orderDto(1, version: 2, items: [sugar]));
    await run;

    expect((await row(localId))!.syncStatus, SyncStatus.synced);
    expect(await queue.forOrder(localId), isEmpty);
  });

  test('a lista e o detalhe não sobrescrevem um pedido em conflito', () async {
    final localId = await seed(orderDto(1, items: [coffee]));
    await edit(localId, 2, notes: 'Minha');
    refuseAll(httpError(409));
    serverHas(orderDto(1, version: 2, items: [sugar]));
    await engine.run();
    when(
      () => api.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    ).thenAnswer((_) async => pageOf([orderDto(1, version: 3)]));

    await repository.fetchPage(ownerUuid: _owner, page: 1);
    await repository.fetchDetail(ownerUuid: _owner, localId: localId);

    await expectConflict(
      localId,
      ConflictReason.stale,
      serverUuid: 'srv-1',
      serverVersion: 2,
    );
    expect((await row(localId))!.notes, 'Minha');
    expect(await items(localId), [('prod-1', 2)]);
  });
}
