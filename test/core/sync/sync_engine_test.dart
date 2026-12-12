import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_envelope.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/sync/sync_engine.dart';
import 'package:pedidos_em_campo/core/sync/sync_queue_dao.dart';
import 'package:pedidos_em_campo/core/sync/sync_status.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/conflict_reason.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_input.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

import '../../helpers/order_fixtures.dart';
import '../../helpers/sync_test_setup.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

const _owner = 'user-1';
const _network = ApiException(kind: ApiErrorKind.network);

ApiException _http(int status, {Map<String, List<String>>? fields}) =>
    ApiException(
      kind: ApiErrorKind.http,
      statusCode: status,
      message: 'Erro $status',
      fieldErrors: fields ?? const {},
    );

OrderInput _input([int quantity = 12]) => OrderInput(
  customer: const OrderCustomer(uuid: 'cust-1', name: 'Cliente 1 Ltda'),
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
  late SyncEngine engine;
  late DateTime now;
  late int pauses;
  String? user;

  setUpAll(() {
    registerFallbackValue(OrderStatus.draft);
    registerFallbackValue(_input());
  });

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    api = _MockOrdersApi();
    now = fixtureBase;
    user = _owner;
    pauses = 0;
    queue = SyncQueueDao(db);
    repository = ordersRepository(api: api, db: db, clock: () => now);
    engine = ordersSyncEngine(
      api: api,
      db: db,
      currentUser: () => user,
      clock: () => now,
      pause: () => pauses++,
    );
  });
  tearDown(() => db.close());

  Future<String> create([int quantity = 12]) =>
      repository.createOrder(ownerUuid: user!, input: _input(quantity));

  void onList(List<OrderDto> items) => when(
    () => api.list(
      page: any(named: 'page'),
      perPage: any(named: 'perPage'),
      status: any(named: 'status'),
    ),
  ).thenAnswer((_) async => pageOf(items));

  Future<String> seed(OrderDto dto) async {
    onList([dto]);
    when(() => api.get(dto.uuid)).thenAnswer((_) async => dto);
    await repository.fetchPage(ownerUuid: _owner, page: 1);
    final row = await (db.select(
      db.orders,
    )..where((o) => o.serverUuid.equals(dto.uuid))).getSingle();
    await repository.fetchDetail(ownerUuid: _owner, localId: row.localId);
    return row.localId;
  }

  Future<OrderRow?> row(String localId) => (db.select(
    db.orders,
  )..where((o) => o.localId.equals(localId))).getSingleOrNull();

  Future<void> edit(String localId, int quantity) => repository.updateOrder(
    ownerUuid: _owner,
    localId: localId,
    input: _input(quantity),
  );

  Future<void> send(String localId) => repository.changeStatus(
    ownerUuid: _owner,
    localId: localId,
    target: OrderStatus.sent,
  );

  Future<void> remove(String localId) =>
      repository.deleteOrder(ownerUuid: _owner, localId: localId);

  void onCreate(FutureOr<OrderDto> Function() answer) =>
      when(() => api.create(any())).thenAnswer((_) async => answer());

  void onUpdate(FutureOr<OrderDto> Function() answer) =>
      when(() => api.update(any(), any(), version: any(named: 'version')))
          .thenAnswer((_) async => answer());

  void onStatus(FutureOr<OrderDto> Function() answer) =>
      when(() => api.changeStatus(any(), any(), version: any(named: 'version')))
          .thenAnswer((_) async => answer());

  void onDelete() =>
      when(() => api.delete(any(), version: any(named: 'version')))
          .thenAnswer((_) async {});

  group('sucesso (2xx)', () {
    test('create grava server_uuid, version, total e status do servidor e '
        'marca sincronizado', () async {
      final localId = await create();
      onCreate(() => orderDto(1, items: [coffee], totalCents: 99));

      final result = await engine.run();

      final saved = (await row(localId))!;
      expect(saved.serverUuid, 'srv-1');
      expect(saved.version, 1);
      expect(saved.totalCents, 99);
      expect(saved.status, OrderStatus.draft);
      expect(saved.syncStatus, SyncStatus.synced);
      expect(await queue.forUser(_owner), isEmpty);
      expect(result.nextAttemptAt, isNull);
      verify(() => api.create(_input())).called(1);
    });

    test('update manda a version base e grava a nova', () async {
      final localId = await seed(orderDto(1, version: 3, items: [coffee]));
      await edit(localId, 2);
      onUpdate(() => orderDto(1, version: 4, items: [sugar]));

      await engine.run();

      verify(() => api.update('srv-1', _input(2), version: 3)).called(1);
      final saved = (await row(localId))!;
      expect(saved.version, 4);
      expect(saved.syncStatus, SyncStatus.synced);
    });

    test('delete manda a version e tira o pedido do aparelho', () async {
      final localId = await seed(orderDto(1, version: 2, items: [coffee]));
      await remove(localId);
      onDelete();

      await engine.run();

      verify(() => api.delete('srv-1', version: 2)).called(1);
      expect(await row(localId), isNull);
      expect(await queue.forUser(_owner), isEmpty);
    });

    test(
      'delete com 404 (já excluído no servidor) conta como sucesso',
      () async {
        final localId = await seed(orderDto(1, version: 2, items: [coffee]));
        await remove(localId);
        when(() => api.delete(any(), version: any(named: 'version')))
            .thenThrow(_http(404));

        await engine.run();

        expect(await row(localId), isNull);
        expect(await queue.forUser(_owner), isEmpty);
      },
    );

    test('resposta sem itens mantém os itens do aparelho', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await send(localId);
      onStatus(() => orderDto(1, version: 2, status: OrderStatus.sent));

      await engine.run();

      expect((await row(localId))!.itemsLoaded, isTrue);
      expect(await db.select(db.orderItems).get(), hasLength(1));
    });

    test('operações do mesmo pedido saem em ordem e cada uma usa a version '
        'que a anterior devolveu', () async {
      final localId = await create();
      await send(localId);
      final calls = <String>[];
      onCreate(() {
        calls.add('create');
        return orderDto(1, version: 5, items: [coffee]);
      });
      onStatus(() async {
        calls.add('status');
        final between = (await row(localId))!;
        expect(between.syncStatus, SyncStatus.pending);
        expect(between.status, OrderStatus.sent);
        return orderDto(1, version: 6, status: OrderStatus.sent);
      });

      await engine.run();

      expect(calls, ['create', 'status']);
      verify(() => api.changeStatus('srv-1', OrderStatus.sent, version: 5))
          .called(1);
      final saved = (await row(localId))!;
      expect(saved.version, 6);
      expect(saved.syncStatus, SyncStatus.synced);
    });
  });

  group('backoff', () {
    test('2 s, 4 s, 8 s… até 5 min', () {
      expect(
        [1, 2, 3, 4, 8, 9, 50].map((n) => SyncEngine.backoffFor(n).inSeconds),
        [2, 4, 8, 16, 256, 300, 300],
      );
    });

    for (final (name, error, networkFailed) in [
      ('sem rede', _network, true),
      ('timeout', const ApiException(kind: ApiErrorKind.timeout), true),
      ('429', _http(429), false),
    ]) {
      test('$name: encerra a execução, o pedido segue pendente e volta no '
          'horário', () async {
        final first = await create();
        await create();
        onCreate(() => throw error);

        final result = await engine.run();

        expect(result.networkFailed, networkFailed);
        expect(result.nextAttemptAt, now.add(const Duration(seconds: 2)));
        verify(() => api.create(any())).called(1);
        final queued = (await queue.forOrder(first)).single;
        expect(queued.attempts, 1);
        expect(queued.lastError, isNotNull);
        expect(queued.isStopped, isFalse);
        final saved = (await row(first))!;
        expect(saved.syncStatus, SyncStatus.pending);
        expect(saved.lastError, isNull);
      });
    }

    test('não reenvia antes da hora e dobra a espera a cada falha', () async {
      final localId = await create();
      onCreate(() => throw _http(503));

      await engine.run();
      now = now.add(const Duration(seconds: 1));
      await engine.run();
      verify(() => api.create(any())).called(1);

      now = now.add(const Duration(seconds: 1));
      final result = await engine.run();
      verify(() => api.create(any())).called(1);
      expect(result.nextAttemptAt, now.add(const Duration(seconds: 4)));
      expect((await queue.forOrder(localId)).single.attempts, 2);

      onCreate(() => orderDto(1));
      now = now.add(const Duration(seconds: 4));
      await engine.run();
      expect((await row(localId))!.syncStatus, SyncStatus.synced);
    });

    test('5xx em um pedido não segura os outros', () async {
      final bad = await create(1);
      final good = await create(2);
      when(() => api.create(_input(1))).thenThrow(_http(500));
      when(() => api.create(_input(2))).thenAnswer((_) async => orderDto(2));

      await engine.run();

      expect((await row(bad))!.syncStatus, SyncStatus.pending);
      expect((await row(good))!.syncStatus, SyncStatus.synced);
    });

    test('editar um pedido em backoff envia logo, uma vez só, com o último '
        'conteúdo e a version base', () async {
      final localId = await seed(orderDto(1, version: 3, items: [coffee]));
      await edit(localId, 2);
      onUpdate(() => throw _http(429));
      await engine.run();
      clearInteractions(api);

      await edit(localId, 7);
      onUpdate(() => orderDto(1, version: 4, items: [coffee]));
      await engine.run();

      verify(() => api.update('srv-1', _input(7), version: 3)).called(1);
      verifyNoMoreInteractions(api);
      expect((await row(localId))!.syncStatus, SyncStatus.synced);
      expect(await queue.forUser(_owner), isEmpty);
    });

    test('pedido que sempre dá timeout não segura os outros', () async {
      await create(1);
      final good = await create(2);
      when(() => api.create(_input(1)))
          .thenThrow(const ApiException(kind: ApiErrorKind.timeout));
      when(() => api.create(_input(2))).thenAnswer((_) async => orderDto(2));

      now = (await engine.run()).nextAttemptAt!;
      await engine.run();

      expect((await row(good))!.syncStatus, SyncStatus.synced);
    });

    test('a próxima execução segue o menor horário da fila', () async {
      final first = await create(1);
      await create(2);
      when(() => api.create(_input(1))).thenThrow(_http(500));
      when(() => api.create(_input(2))).thenThrow(_http(429));
      await engine.run();
      now = now.add(const Duration(seconds: 2));
      await engine.run();
      now = now.add(const Duration(seconds: 4));
      await edit(first, 3);
      when(() => api.create(_input(3))).thenThrow(_http(500));

      final result = await engine.run();

      expect(result.nextAttemptAt, now.add(const Duration(seconds: 2)));
    });

    test('ignoreBackoff envia agora', () async {
      final localId = await create();
      onCreate(() => throw _network);
      await engine.run();

      onCreate(() => orderDto(1));
      await engine.run(ignoreBackoff: true);

      expect((await row(localId))!.syncStatus, SyncStatus.synced);
    });
  });

  group('recusas do servidor', () {
    for (final (status, reason) in [
      (404, ConflictReason.deleted),
      (409, ConflictReason.stale),
      (422, ConflictReason.invalid),
    ]) {
      test('$status: vira conflito, para só aquele pedido e não repete nem com '
          'ignoreBackoff', () async {
        final stopped = await seed(orderDto(1, items: [coffee]));
        await edit(stopped, 2);
        await send(stopped);
        final other = await create();
        onUpdate(() => throw _http(status));
        onCreate(() => orderDto(2));

        final result = await engine.run();
        await engine.run(ignoreBackoff: true);

        verify(() => api.update(any(), any(), version: any(named: 'version')))
            .called(1);
        verifyNever(
          () => api.changeStatus(any(), any(), version: any(named: 'version')),
        );
        expect(result.nextAttemptAt, isNull);
        expect(result.networkFailed, isFalse);
        expect(pauses, 0);
        final saved = (await row(stopped))!;
        expect(saved.syncStatus, SyncStatus.conflict);
        expect(saved.conflictReason, reason.value);
        expect(saved.lastError, isNotEmpty);
        expect(await queue.forOrder(stopped), hasLength(2));
        expect((await row(other))!.syncStatus, SyncStatus.synced);
      });
    }

    test('403: descarta a ação, sem travar os outros pedidos', () async {
      final refused = await seed(orderDto(1, items: [coffee]));
      await send(refused);
      final other = await create();
      onStatus(() => throw _http(403));
      onCreate(() => orderDto(2));

      await engine.run();
      await engine.run(ignoreBackoff: true);

      verify(
        () => api.changeStatus(any(), any(), version: any(named: 'version')),
      ).called(1);
      final saved = (await row(refused))!;
      expect(saved.status, OrderStatus.draft);
      expect(saved.syncStatus, SyncStatus.synced);
      expect(await queue.forOrder(refused), isEmpty);
      expect((await row(other))!.syncStatus, SyncStatus.synced);
    });

    test('400 na edição: guarda o motivo e tenta de novo em backoff, sem '
        'virar conflito nem prender o pedido', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      await edit(localId, 2);
      await send(localId);
      onUpdate(() => throw _http(400));

      final result = await engine.run();

      expect(result.nextAttemptAt, now.add(const Duration(seconds: 2)));
      final refused = (await row(localId))!;
      expect(refused.syncStatus, SyncStatus.pending);
      expect(refused.lastError, isNotEmpty);
      expect((await queue.forOrder(localId)).first.isStopped, isFalse);

      now = result.nextAttemptAt!;
      onUpdate(() => orderDto(1, version: 2, items: [coffee]));
      onStatus(
        () =>
            orderDto(1, version: 3, status: OrderStatus.sent, items: [coffee]),
      );
      await engine.run();

      final saved = (await row(localId))!;
      expect(saved.syncStatus, SyncStatus.synced);
      expect(saved.lastError, isNull);
    });

    test(
      'resposta ilegível não é reenviada: o pedido pode ter subido',
      () async {
        final localId = await create();
        onCreate(() => throw const ApiException(kind: ApiErrorKind.unknown));

        await engine.run();
        await engine.run(ignoreBackoff: true);

        verify(() => api.create(any())).called(1);
        expect((await row(localId))!.lastError, isNotNull);
      },
    );
  });

  test('outro usuário entra durante o envio: a recusa não é decidida com o '
      'token dele', () async {
    final localId = await seed(orderDto(1, items: [coffee]));
    await edit(localId, 2);
    clearInteractions(api);
    onUpdate(() {
      user = 'user-2';
      throw _http(409);
    });

    await engine.run();

    verifyNever(() => api.get(any()));
    final saved = (await row(localId))!;
    expect(saved.syncStatus, SyncStatus.pending);
    expect(saved.conflictReason, isNull);
    expect((await queue.forOrder(localId)).single.isStopped, isFalse);
    expect(pauses, 0);
  });

  test(
    '401 do usuário que já saiu não pausa a sessão de quem entrou',
    () async {
      await create();
      onCreate(() {
        user = 'user-2';
        throw _http(401);
      });

      await engine.run();

      expect(pauses, 0);
      expect(await queue.forUser(_owner), hasLength(1));
    },
  );

  test('401 encerra a execução sem apagar nada e a fila retoma depois do '
      'login', () async {
    final first = await create(1);
    final second = await create(2);
    onCreate(() => throw _http(401));

    final result = await engine.run();

    expect(pauses, 1);
    expect(result.nextAttemptAt, isNull, reason: 'quem retoma é o login');
    verify(() => api.create(any())).called(1);
    expect(await queue.forUser(_owner), hasLength(2));
    expect((await queue.forOrder(first)).single.lastError, isNotNull);
    for (final localId in [first, second]) {
      expect((await row(localId))!.syncStatus, SyncStatus.pending);
    }

    user = null;
    await engine.run();
    verifyNever(() => api.create(any()));

    user = _owner;
    var n = 0;
    onCreate(() => orderDto(++n));
    await engine.run();
    expect((await row(first))!.syncStatus, SyncStatus.synced);
    expect((await row(second))!.syncStatus, SyncStatus.synced);
  });

  group('uma execução por vez', () {
    test('chamadas simultâneas não duplicam o envio', () async {
      await create();
      final response = Completer<OrderDto>();
      onCreate(() => response.future);

      final first = engine.run();
      final second = engine.run();
      expect(engine.isRunning, isTrue);
      await pumpEventQueue();
      response.complete(orderDto(1));
      await Future.wait([first, second]);

      verify(() => api.create(any())).called(1);
      expect(engine.isRunning, isFalse);
    });

    test('pedido criado durante o envio sai na mesma execução', () async {
      await create(1);
      final response = Completer<OrderDto>();
      when(() => api.create(_input(1))).thenAnswer((_) => response.future);
      when(() => api.create(_input(2))).thenAnswer((_) async => orderDto(2));

      final run = engine.run();
      await pumpEventQueue();
      await create(2);
      unawaited(engine.run());
      response.complete(orderDto(1));
      await run;

      expect(await queue.forUser(_owner), isEmpty);
    });
  });

  test(
    'só envia a fila do usuário logado, mesmo se ele mudar no meio',
    () async {
      await create(1);
      await create(2);
      user = 'admin-1';
      final fromAdmin = await create(3);
      user = _owner;
      final sent = <int>[];
      when(() => api.create(any())).thenAnswer((call) async {
        final input = call.positionalArguments.single as OrderInput;
        final quantity = input.items.single.quantity;
        sent.add(quantity);
        if (quantity == 1) user = 'admin-1';
        return orderDto(quantity);
      });

      await engine.run();

      expect(sent, [1, 3]);
      expect((await row(fromAdmin))!.syncStatus, SyncStatus.synced);
      expect(await queue.forUser(_owner), hasLength(1));
    },
  );

  test('o envio de um usuário não mexe na cópia do mesmo pedido de '
      'outro', () async {
    final mine = await seed(orderDto(1, version: 3, items: [coffee]));
    await repository.fetchPage(ownerUuid: 'admin-1', page: 1);
    final theirs = (await db.select(db.orders).get())
        .singleWhere((o) => o.ownerUserUuid == 'admin-1')
        .localId;
    await repository.changeStatus(
      ownerUuid: 'admin-1',
      localId: theirs,
      target: OrderStatus.sent,
    );
    await edit(mine, 2);
    onUpdate(() => orderDto(1, version: 4, items: [coffee]));

    await engine.run(ignoreBackoff: true);

    verifyNever(
      () => api.changeStatus(any(), any(), version: any(named: 'version')),
    );
    expect((await row(mine))!.version, 4);
    final untouched = (await row(theirs))!;
    expect(untouched.version, 3);
    expect(untouched.status, OrderStatus.sent);
    expect(untouched.syncStatus, SyncStatus.pending);
    expect(await queue.forOrder(theirs), hasLength(1));
  });

  group('resposta atrasada da API', () {
    test('pedido excluído enquanto a lista ou o detalhe vinham não '
        'reaparece', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      final list = Completer<Paged<OrderDto>>();
      final detail = Completer<OrderDto>();
      when(
        () => api.list(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) => list.future);
      when(() => api.get('srv-1')).thenAnswer((_) => detail.future);
      onDelete();

      final fetches = Future.wait([
        repository.fetchPage(ownerUuid: _owner, page: 1),
        repository.fetchDetail(ownerUuid: _owner, localId: localId),
      ]);
      await pumpEventQueue();
      await remove(localId);
      await engine.run();
      list.complete(pageOf([orderDto(1)]));
      detail.complete(orderDto(1, items: [coffee]));
      await fetches;

      expect(await db.select(db.orders).get(), isEmpty);
    });

    test('pedido enviado durante a busca dos enviados não some', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      final list = Completer<Paged<OrderDto>>();
      when(
        () => api.list(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) => list.future);
      onStatus(() => orderDto(1, version: 2, status: OrderStatus.sent));

      final fetching = repository.fetchPage(
        ownerUuid: _owner,
        page: 1,
        status: OrderStatus.sent,
      );
      await pumpEventQueue();
      await send(localId);
      await engine.run();
      list.complete(pageOf(const []));
      await fetching;

      expect((await row(localId))!.status, OrderStatus.sent);
    });
  });

  group('mudanças durante o envio', () {
    Future<void> whileCreating(
      OrderDto dto,
      Future<void> Function() during,
    ) async {
      final response = Completer<OrderDto>();
      onCreate(() => response.future);
      final run = engine.run();
      await pumpEventQueue();
      await during();
      response.complete(dto);
      await run;
    }

    test('editar durante o create: a edição sobe como update', () async {
      final localId = await create(1);
      onUpdate(() => orderDto(1, version: 2, items: [coffee]));

      await whileCreating(orderDto(1, items: [sugar]), () => edit(localId, 7));

      verify(() => api.update('srv-1', _input(7), version: 1)).called(1);
      verify(() => api.create(any())).called(1);
      final saved = (await row(localId))!;
      expect(saved.version, 2);
      expect(saved.syncStatus, SyncStatus.synced);
    });

    test('editar durante um envio recusado tenta de novo com o novo '
        'conteúdo', () async {
      final localId = await create(1);
      final response = Completer<OrderDto>();
      when(() => api.create(_input(1))).thenAnswer((_) => response.future);
      when(() => api.create(_input(7))).thenAnswer((_) async => orderDto(1));

      final run = engine.run();
      await pumpEventQueue();
      await edit(localId, 7);
      response.completeError(_http(422));
      await run;

      final saved = (await row(localId))!;
      expect(saved.syncStatus, SyncStatus.synced);
      expect(saved.lastError, isNull);
    });

    test('excluir durante o create exclui também no servidor', () async {
      final localId = await create();
      onDelete();

      await whileCreating(orderDto(1), () => remove(localId));

      verify(() => api.delete('srv-1', version: 1)).called(1);
      expect(await db.select(db.orders).get(), isEmpty);
      expect(await queue.forUser(_owner), isEmpty);
    });

    Future<String> whileUpdating(
      Future<void> Function(String localId) during,
    ) async {
      final localId = await seed(orderDto(1, version: 3, items: [coffee]));
      await edit(localId, 2);
      final response = Completer<OrderDto>();
      when(() => api.update('srv-1', _input(2), version: 3))
          .thenAnswer((_) => response.future);
      final run = engine.run();
      await pumpEventQueue();
      await during(localId);
      response.complete(orderDto(1, version: 4, items: [coffee]));
      await run;
      return localId;
    }

    test('editar durante o update: a edição nova sobe com a version '
        'devolvida e o aparelho não volta ao conteúdo antigo', () async {
      late String id;
      when(() => api.update('srv-1', _input(7), version: 4))
          .thenAnswer((_) async {
            final item = await (db.select(
              db.orderItems,
            )..where((i) => i.orderLocalId.equals(id))).getSingle();
            expect(item.quantity, 7);
            expect((await row(id))!.syncStatus, SyncStatus.pending);
            return orderDto(1, version: 5, items: [coffee]);
          });

      final localId = await whileUpdating((localId) {
        id = localId;
        return edit(localId, 7);
      });

      verify(() => api.update('srv-1', _input(7), version: 4)).called(1);
      final saved = (await row(localId))!;
      expect(saved.version, 5);
      expect(saved.syncStatus, SyncStatus.synced);
    });

    test('enviar durante o update: o status sobe com a version '
        'devolvida', () async {
      onStatus(() => orderDto(1, version: 5, status: OrderStatus.sent));

      final localId = await whileUpdating(send);

      verify(() => api.changeStatus('srv-1', OrderStatus.sent, version: 4))
          .called(1);
      final saved = (await row(localId))!;
      expect(saved.version, 5);
      expect(saved.status, OrderStatus.sent);
      expect(saved.syncStatus, SyncStatus.synced);
    });

    test('excluir durante o update: a exclusão sobe com a version '
        'devolvida', () async {
      onDelete();

      final localId = await whileUpdating(remove);

      verify(() => api.delete('srv-1', version: 4)).called(1);
      expect(await row(localId), isNull);
    });

    test('excluir durante o create, com a lista já tendo trazido o pedido: '
        'exclui no servidor e não sobra cópia', () async {
      final localId = await create();
      onList([orderDto(1)]);
      onDelete();

      await whileCreating(orderDto(1), () async {
        await repository.fetchPage(ownerUuid: _owner, page: 1);
        await remove(localId);
      });

      verify(() => api.delete('srv-1', version: 1)).called(1);
      expect(await db.select(db.orders).get(), isEmpty);
      expect(await queue.forUser(_owner), isEmpty);
    });

    test('a lista traz o pedido antes de o create responder: fica um '
        'só', () async {
      final localId = await create();
      onList([orderDto(1)]);

      await whileCreating(
        orderDto(1),
        () => repository.fetchPage(ownerUuid: _owner, page: 1),
      );

      final saved = (await db.select(db.orders).get()).single;
      expect(saved.localId, localId);
      expect(saved.serverUuid, 'srv-1');
      expect(saved.syncStatus, SyncStatus.synced);
    });
  });
}
