import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/sync/sync_queue_dao.dart';
import 'package:pedidos_em_campo/core/sync/sync_status.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_sync_payload.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_failures.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_input.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

import '../../../helpers/order_fixtures.dart';
import '../../../helpers/sync_test_setup.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

const _owner = 'user-1';

OrderInput _input({int quantity = 12, String notes = 'Entregar pela manhã'}) =>
    OrderInput(
      customer: const OrderCustomer(
        uuid: 'cust-1',
        name: 'Cliente 1 Ltda',
        document: '11.222.333/0001-01',
      ),
      notes: notes,
      items: [
        OrderLineInput(
          productUuid: 'prod-1',
          productName: 'Café Torrado 500g',
          quantity: quantity,
          unitPriceCents: 1890,
        ),
      ],
    );

void main() {
  late AppDatabase db;
  late _MockOrdersApi api;
  late OrdersRepository repository;
  late SyncQueueDao queue;
  late int enqueued;

  setUpAll(() => registerFallbackValue(OrderStatus.draft));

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

  void answerList(List<OrderDto> items) => when(
    () => api.list(
      page: any(named: 'page'),
      perPage: any(named: 'perPage'),
      status: any(named: 'status'),
    ),
  ).thenAnswer((_) async => pageOf(items));

  Future<String> seed(OrderDto dto, {String owner = _owner}) async {
    answerList([dto]);
    await repository.fetchPage(ownerUuid: owner, page: 1);
    final row = await (db.select(
      db.orders,
    )..where((o) => o.ownerUserUuid.equals(owner))).getSingle();
    if (dto.items != null) {
      when(() => api.get(dto.uuid)).thenAnswer((_) async => dto);
      await repository.fetchDetail(ownerUuid: owner, localId: row.localId);
    }
    clearInteractions(api);
    return row.localId;
  }

  Future<OrderRow?> row(String localId) => (db.select(
    db.orders,
  )..where((o) => o.localId.equals(localId))).getSingleOrNull();

  Future<List<OrderItemRow>> items(String localId) => (db.select(
    db.orderItems,
  )..where((i) => i.orderLocalId.equals(localId))).get();

  Future<List<(SyncOperation, int?)>> ops(String localId) async => [
    for (final item in await queue.forOrder(localId))
      (item.operation, OrderSyncPayload.decode(item.payloadJson).version),
  ];

  Future<List<Order>> visible() =>
      repository.watchOrders(ownerUuid: _owner).first;

  Future<String> create([OrderInput? input]) => repository.createOrder(
    ownerUuid: _owner,
    input: input ?? _input(),
    seller: const OrderSeller(uuid: _owner, name: 'Bia Vendedora'),
  );

  Future<void> edit(String localId, OrderInput input, {int? baseVersion}) =>
      repository.updateOrder(
        ownerUuid: _owner,
        localId: localId,
        input: input,
        baseVersion: baseVersion,
      );

  Future<void> send(String localId) => repository.changeStatus(
    ownerUuid: _owner,
    localId: localId,
    target: OrderStatus.sent,
  );

  group('criar', () {
    test('grava pendente com itens e total estimado, enfileira o create e não '
        'chama a API', () async {
      final localId = await create();

      final saved = (await row(localId))!;
      expect(saved.serverUuid, isNull);
      expect(saved.version, isNull);
      expect(saved.ownerUserUuid, _owner);
      expect(saved.sellerName, 'Bia Vendedora');
      expect(saved.status, OrderStatus.draft);
      expect(saved.syncStatus, SyncStatus.pending);
      expect(saved.totalCents, 22680);
      expect(saved.createdAt.isAtSameMomentAs(fixtureBase), isTrue);
      expect(saved.itemsLoaded, isTrue);
      expect((await items(localId)).single.position, 1);

      final queued = (await queue.forUser(_owner)).single;
      expect(queued.orderLocalId, localId);
      expect(queued.operation, SyncOperation.create);
      expect(queued.attempts, 0);
      expect(OrderSyncPayload.decode(queued.payloadJson).input, _input());
      expect(enqueued, 1);
      verifyZeroInteractions(api);
    });

    test('a operação é gravada com o texto da especificação', () async {
      final localId = await create();
      await send(localId);

      final raw = await db
          .customSelect('SELECT operation FROM sync_queue ORDER BY id')
          .map((r) => r.read<String>('operation'))
          .get();
      expect(raw, ['create', 'change_status']);
    });
  });

  group('editar', () {
    test('pedido que ainda não subiu: junta tudo no create', () async {
      final localId = await create();
      await edit(localId, _input(quantity: 2));
      await edit(localId, _input(quantity: 5, notes: 'Última'));

      final queued = (await queue.forOrder(localId)).single;
      expect(queued.operation, SyncOperation.create);
      expect(
        OrderSyncPayload.decode(queued.payloadJson).input,
        _input(quantity: 5, notes: 'Última'),
      );
      final saved = (await row(localId))!;
      expect(saved.notes, 'Última');
      expect(saved.totalCents, 5 * 1890);
      expect((await items(localId)).single.quantity, 5);
    });

    test('pedido do servidor: só o último update vale, com a versão em que a '
        'primeira edição se baseou', () async {
      final localId = await seed(orderDto(1, version: 3, items: [coffee]));
      await edit(localId, _input(quantity: 2), baseVersion: 3);
      await edit(localId, _input(quantity: 7), baseVersion: 3);

      final queued = (await queue.forOrder(localId)).single;
      final payload = OrderSyncPayload.decode(queued.payloadJson);
      expect(queued.operation, SyncOperation.update);
      expect(payload.version, 3);
      expect(payload.input, _input(quantity: 7));
      expect((await row(localId))!.syncStatus, SyncStatus.pending);
      verifyZeroInteractions(api);
    });

    test('manda a versão de quando a edição abriu, não a do banco', () async {
      final localId = await seed(orderDto(1, version: 4, items: [coffee]));
      await edit(localId, _input(), baseVersion: 3);

      expect(await ops(localId), [(SyncOperation.update, 3)]);
    });

    test('editar libera um pedido parado por erro', () async {
      final localId = await create();
      final queued = (await queue.forOrder(localId)).single;
      await queue.markAttempt(queued);
      await queue.recordFailure(queued.id, error: 'Produto inativo.');
      expect((await queue.byId(queued.id))!.isStopped, isTrue);

      await edit(localId, _input(quantity: 1));

      final released = (await queue.byId(queued.id))!;
      expect(released.isStopped, isFalse);
      expect(released.attempts, 0);
      expect((await row(localId))!.lastError, isNull);
    });

    test('pedido enviado não é editável e nada muda', () async {
      final localId = await seed(
        orderDto(1, status: OrderStatus.sent, items: [coffee]),
      );

      await expectLater(
        edit(localId, _input()),
        throwsA(
          isA<OrderNotEditableException>().having(
            (e) => e.itemsMissing,
            'itemsMissing',
            false,
          ),
        ),
      );
      expect(await ops(localId), isEmpty);
      expect((await row(localId))!.syncStatus, SyncStatus.synced);
      expect(enqueued, 0);
    });

    test('rascunho sem os itens no aparelho não é editável', () async {
      final localId = await seed(orderDto(1));

      await expectLater(
        edit(localId, _input()),
        throwsA(
          isA<OrderNotEditableException>().having(
            (e) => e.itemsMissing,
            'itemsMissing',
            true,
          ),
        ),
      );
      expect(await ops(localId), isEmpty);
    });
  });

  group('mudar status', () {
    test('entra na fila depois da edição do mesmo pedido', () async {
      final localId = await seed(orderDto(1, version: 2, items: [coffee]));
      await edit(localId, _input());
      await send(localId);

      expect(await ops(localId), [
        (SyncOperation.update, 2),
        (SyncOperation.changeStatus, 2),
      ]);
      final saved = (await row(localId))!;
      expect(saved.status, OrderStatus.sent);
      expect(saved.syncStatus, SyncStatus.pending);
    });

    test('enviar e faturar offline ficam em ordem', () async {
      final localId = await create();
      await send(localId);
      await repository.changeStatus(
        ownerUuid: _owner,
        localId: localId,
        target: OrderStatus.invoiced,
      );

      final statuses = [
        for (final q in await queue.forOrder(localId))
          OrderSyncPayload.decode(q.payloadJson).status,
      ];
      expect(statuses, [null, OrderStatus.sent, OrderStatus.invoiced]);
    });

    test('com uma mudança recusada pelo servidor, primeiro corrigir', () async {
      final localId = await create();
      final queued = (await queue.forOrder(localId)).single;
      await queue.recordFailure(queued.id, error: 'Produto inativo.');

      await expectLater(
        send(localId),
        throwsA(isA<OrderSyncStoppedException>()),
      );
      expect((await row(localId))!.status, OrderStatus.draft);

      await edit(localId, _input(quantity: 1));
      await send(localId);
      expect((await row(localId))!.status, OrderStatus.sent);
    });

    test('transição inválida é recusada sem enfileirar', () async {
      final localId = await seed(orderDto(1));

      await expectLater(
        repository.changeStatus(
          ownerUuid: _owner,
          localId: localId,
          target: OrderStatus.invoiced,
        ),
        throwsA(isA<OrderTransitionException>()),
      );
      expect(await ops(localId), isEmpty);
    });
  });

  group('excluir', () {
    test('pedido que nunca subiu sai do aparelho e da fila', () async {
      final localId = await create();
      await edit(localId, _input(quantity: 3));

      await repository.deleteOrder(ownerUuid: _owner, localId: localId);

      expect(await row(localId), isNull);
      expect(await items(localId), isEmpty);
      expect(await queue.forUser(_owner), isEmpty);
    });

    test('pedido do servidor some da lista, do contador e do detalhe, e a '
        'edição pendente dá lugar ao delete', () async {
      final localId = await seed(orderDto(1, version: 2, items: [coffee]));
      await edit(localId, _input());

      await repository.deleteOrder(ownerUuid: _owner, localId: localId);

      expect(await ops(localId), [(SyncOperation.delete, 2)]);
      expect(await visible(), isEmpty);
      expect(await repository.watchStatusCounts(_owner).first, isEmpty);
      expect(
        await repository.watchOrder(ownerUuid: _owner, localId: localId).first,
        isNull,
      );
      expect(await repository.watchPendingCount(_owner).first, 1);
    });

    test('a exclusão leva a version em que a edição se baseou, não a mais '
        'nova do cache', () async {
      final localId = await seed(orderDto(1, version: 4, items: [coffee]));
      await edit(localId, _input(), baseVersion: 3);

      await repository.deleteOrder(ownerUuid: _owner, localId: localId);

      expect(await ops(localId), [(SyncOperation.delete, 3)]);
    });

    test('exclusão parada por erro traz o pedido de volta; editar desiste de '
        'excluir', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await repository.deleteOrder(ownerUuid: _owner, localId: localId);
      final queued = (await queue.forOrder(localId)).single;

      await queue.recordFailure(
        queued.id,
        error: 'Sem conexão',
        nextAttemptAt: fixtureBase,
      );
      expect(await visible(), isEmpty, reason: 'em backoff segue escondido');

      await queue.recordFailure(queued.id, error: 'Mudou no servidor.');
      expect((await visible()).single.localId, localId);

      await edit(localId, _input());
      expect(await ops(localId), [(SyncOperation.update, 1)]);
    });

    test('exclusão recusada não perde a edição nem a versão em que ela se '
        'baseou', () async {
      final localId = await seed(orderDto(1, version: 4, items: [coffee]));
      await edit(localId, _input(quantity: 7), baseVersion: 3);
      await repository.deleteOrder(ownerUuid: _owner, localId: localId);
      final queued = (await queue.forOrder(localId)).single;
      await queue.recordFailure(queued.id, error: 'Mudou no servidor.');

      await expectLater(
        send(localId),
        throwsA(isA<OrderSyncStoppedException>()),
      );

      await edit(localId, _input(quantity: 7), baseVersion: 4);
      expect(await ops(localId), [(SyncOperation.update, 3)]);
    });

    test('pedido enviado não pode ser excluído', () async {
      final localId = await seed(orderDto(1, status: OrderStatus.sent));

      await expectLater(
        repository.deleteOrder(ownerUuid: _owner, localId: localId),
        throwsA(isA<OrderNotEditableException>()),
      );
      expect(await visible(), hasLength(1));
    });
  });

  test('se a fila não puder ser gravada, o pedido também não muda', () async {
    final localId = await seed(orderDto(1, items: [coffee]));
    await db.customStatement(
      'CREATE TRIGGER fila_com_falha BEFORE INSERT ON sync_queue '
      "BEGIN SELECT RAISE(ABORT, 'disco cheio'); END",
    );

    await expectLater(create(), throwsA(anything));
    await expectLater(edit(localId, _input(quantity: 2)), throwsA(anything));
    await expectLater(send(localId), throwsA(anything));
    await expectLater(
      repository.deleteOrder(ownerUuid: _owner, localId: localId),
      throwsA(anything),
    );

    final saved = (await db.select(db.orders).get()).single;
    expect(saved.localId, localId);
    expect(saved.syncStatus, SyncStatus.synced);
    expect(saved.status, OrderStatus.draft);
    expect((await items(localId)).single.quantity, 12);
    expect(enqueued, 0);
  });

  test('pedido que não está no aparelho', () async {
    await expectLater(
      send('nao-existe'),
      throwsA(isA<OrderNotFoundException>()),
    );
  });

  test('a fila e os contadores são separados por usuário', () async {
    await create();
    await repository.createOrder(ownerUuid: 'admin-1', input: _input());

    expect(await queue.forUser(_owner), hasLength(1));
    expect(await queue.forUser('admin-1'), hasLength(1));
    expect(await repository.watchPendingCount(_owner).first, 1);
    expect(await repository.watchStatusCounts(_owner).first, {
      OrderStatus.draft: 1,
    });
  });

  test('pendências contam pedidos, não operações', () async {
    final localId = await create();
    await send(localId);
    await create();

    expect(await repository.watchPendingCount(_owner).first, 2);
  });

  test('watchStatusCounts conta o que está no aparelho', () async {
    answerList([
      orderDto(1),
      orderDto(2, status: OrderStatus.sent),
      orderDto(3, status: OrderStatus.sent),
    ]);
    await repository.fetchPage(ownerUuid: _owner, page: 1);
    await create();

    expect(await repository.watchStatusCounts(_owner).first, {
      OrderStatus.draft: 2,
      OrderStatus.sent: 2,
    });
  });

  group('atualização vinda da API', () {
    test('a lista não sobrescreve pedido com mudança pendente', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await edit(localId, _input(quantity: 2, notes: 'Minha versão'));

      answerList([orderDto(1, version: 9, totalCents: 1)]);
      await repository.fetchPage(ownerUuid: _owner, page: 1);

      final saved = (await row(localId))!;
      expect(saved.notes, 'Minha versão');
      expect(saved.version, 1);
      expect(saved.syncStatus, SyncStatus.pending);
      expect((await items(localId)).single.quantity, 2);
    });

    test('a lista não apaga pedidos pendentes que ela não trouxe', () async {
      final edited = await seed(orderDto(1, items: [coffee]));
      await edit(edited, _input());
      final created = await create();

      answerList(const []);
      await repository.fetchPage(ownerUuid: _owner, page: 1);

      expect(await row(edited), isNotNull);
      expect(await row(created), isNotNull);
    });

    test('o detalhe de um pedido pendente não chama a API', () async {
      final local = await create();
      final edited = await seed(orderDto(1, items: [coffee]), owner: 'u-2');
      await repository.updateOrder(
        ownerUuid: 'u-2',
        localId: edited,
        input: _input(),
      );

      await repository.fetchDetail(ownerUuid: _owner, localId: local);
      await repository.fetchDetail(ownerUuid: 'u-2', localId: edited);

      verifyZeroInteractions(api);
    });

    test('pedido enviado offline sem os itens recebe só os itens', () async {
      final localId = await seed(orderDto(1));
      await send(localId);
      when(() => api.get('srv-1')).thenAnswer(
        (_) async => orderDto(1, items: [coffee, sugar], totalCents: 1),
      );

      await repository.fetchDetail(ownerUuid: _owner, localId: localId);

      final saved = (await row(localId))!;
      expect(saved.itemsLoaded, isTrue);
      expect(saved.status, OrderStatus.sent, reason: 'vale o status local');
      expect(saved.totalCents, 5085);
      expect(await items(localId), hasLength(2));
    });

    test('editar com a lista e o detalhe no ar: as respostas não '
        'sobrescrevem a edição', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      final response = Completer<void>();
      final newer = orderDto(1, version: 2, totalCents: 1, items: [sugar]);
      when(
        () => api.list(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) async {
        await response.future;
        return pageOf([newer]);
      });
      when(() => api.get('srv-1')).thenAnswer((_) async {
        await response.future;
        return newer;
      });

      final fetches = Future.wait([
        repository.fetchPage(ownerUuid: _owner, page: 1),
        repository.fetchDetail(ownerUuid: _owner, localId: localId),
      ]);
      await pumpEventQueue();
      await edit(localId, _input(quantity: 2, notes: 'Minha versão'));
      response.complete();
      await fetches;

      verify(() => api.get('srv-1')).called(1);
      final saved = (await row(localId))!;
      expect(saved.notes, 'Minha versão');
      expect(saved.syncStatus, SyncStatus.pending);
      expect((await items(localId)).single.quantity, 2);
      expect(await ops(localId), [(SyncOperation.update, 1)]);
    });

    test(
      '404 no detalhe não apaga o pedido mudado com a busca no ar',
      () async {
        final localId = await seed(orderDto(1, items: [coffee]));
        final response = Completer<OrderDto>();
        when(() => api.get('srv-1')).thenAnswer((_) => response.future);

        final fetching = expectLater(
          repository.fetchDetail(ownerUuid: _owner, localId: localId),
          throwsA(isA<OrderNotFoundException>()),
        );
        await pumpEventQueue();
        await edit(localId, _input(quantity: 2));
        response.completeError(
          const ApiException(kind: ApiErrorKind.http, statusCode: 404),
        );
        await fetching;

        expect(await row(localId), isNotNull);
        expect((await items(localId)).single.quantity, 2);
        expect(await ops(localId), [(SyncOperation.update, 1)]);
      },
    );

    test('pedido que sincroniza enquanto a lista vem não é apagado', () async {
      final localId = await create();
      when(
        () => api.list(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) async {
        await (db.update(
          db.orders,
        )..where((o) => o.localId.equals(localId))).write(
          const OrdersCompanion(
            serverUuid: Value('srv-9'),
            version: Value(1),
            syncStatus: Value(SyncStatus.synced),
          ),
        );
        return pageOf(const []);
      });

      await repository.fetchPage(ownerUuid: _owner, page: 1);

      expect(await row(localId), isNotNull);
    });
  });
}
