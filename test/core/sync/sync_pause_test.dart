import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/database/database_provider.dart';
import 'package:pedidos_em_campo/core/network/auth_events.dart';
import 'package:pedidos_em_campo/core/sync/connectivity.dart';
import 'package:pedidos_em_campo/core/sync/sync_notifier.dart';
import 'package:pedidos_em_campo/core/sync/sync_pause.dart';
import 'package:pedidos_em_campo/core/sync/sync_status.dart';
import 'package:pedidos_em_campo/core/utils/clock.dart';
import 'package:pedidos_em_campo/core/utils/id_generator.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';
import 'package:pedidos_em_campo/features/auth/presentation/api_key_problem_notifier.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';

import '../../helpers/conflict_fixtures.dart';
import '../../helpers/fake_network.dart';
import '../../helpers/order_fixtures.dart';
import '../../helpers/orders_test_app.dart';

class _TestUser extends Notifier<AuthUser?> {
  @override
  AuthUser? build() => seller;

  void set(AuthUser? user) => state = user;
}

final _userProvider = NotifierProvider<_TestUser, AuthUser?>(_TestUser.new);

void main() {
  late AppDatabase db;
  late MockOrdersApi api;
  late ProviderContainer container;
  late int sent;
  late FutureOr<OrderDto> Function() answer;

  setUpAll(() => registerFallbackValue(coffeeInput(1)));

  setUp(() async {
    db = memoryDatabase();
    addTearDown(db.close);
    api = MockOrdersApi();
    sent = 0;
    answer = () => orderDto(sent);
    when(() => api.create(any())).thenAnswer((_) async {
      sent++;
      return answer();
    });
    container = ProviderContainer(
      overrides: [
        _userProvider.overrideWith(_TestUser.new),
        currentUserProvider.overrideWith((ref) => ref.watch(_userProvider)),
        appDatabaseProvider.overrideWithValue(db),
        ordersApiProvider.overrideWithValue(api),
        networkMonitorProvider.overrideWithValue(FakeNetwork()),
        serverProbeProvider.overrideWithValue(() async => true),
        clockProvider.overrideWithValue(() => fixtureBase),
        idGeneratorProvider.overrideWithValue(sequentialIds()),
      ],
    );
    addTearDown(container.dispose);
    container.listen(syncProvider, (_, _) {});
    await pumpEventQueue();
  });

  bool paused() => container.read(syncPauseProvider);

  Future<String> create() async {
    final localId = await container
        .read(ordersRepositoryProvider)
        .createOrder(ownerUuid: seller.uuid, input: coffeeInput(1));
    await pumpEventQueue();
    return localId;
  }

  Future<void> signIn(AuthUser? user) async {
    container.read(_userProvider.notifier).set(user);
    await pumpEventQueue();
  }

  Future<OrderRow> row(String localId) => (db.select(
    db.orders,
  )..where((o) => o.localId.equals(localId))).getSingle();

  test('401 no envio (E29): pausa, guarda tudo e o novo login do mesmo '
      'usuário retoma', () async {
    answer = () => throw httpError(401);

    final first = await create();
    expect(paused(), isTrue);
    expect(sent, 1);

    final second = await create();
    await container.read(syncProvider.notifier).syncNow();
    expect(sent, 1, reason: 'pausada, a fila não envia mais nada');
    expect(await db.select(db.syncQueue).get(), hasLength(2));
    expect((await row(first)).syncStatus, SyncStatus.pending);
    expect((await row(second)).syncStatus, SyncStatus.pending);

    answer = () => orderDto(sent);
    await signIn(null);
    expect(sent, 1);
    await signIn(seller);

    expect(paused(), isFalse);
    expect(sent, 3);
    expect(await db.select(db.syncQueue).get(), isEmpty);
    expect((await row(first)).syncStatus, SyncStatus.synced);
    expect((await row(second)).syncStatus, SyncStatus.synced);
  });

  test('401 que chega ao envio depois de a sessão cair: o novo login também '
      'retoma', () async {
    answer = () {
      container.read(_userProvider.notifier).set(null);
      throw httpError(401);
    };
    final localId = await create();
    expect(sent, 1);
    expect((await row(localId)).syncStatus, SyncStatus.pending);

    answer = () => orderDto(sent);
    await signIn(seller);

    expect(paused(), isFalse);
    expect(sent, 2);
    expect((await row(localId)).syncStatus, SyncStatus.synced);
  });

  test('chave recusada (E16): pausa; dispensar o aviso não libera, o login '
      'libera', () async {
    container.read(authEventsProvider).emit(AuthFailure.invalidApiKey);
    await pumpEventQueue();
    expect(paused(), isTrue);

    final localId = await create();
    container.read(apiKeyProblemProvider.notifier).clear();
    await container.read(syncProvider.notifier).syncNow();
    expect(paused(), isTrue);
    expect(sent, 0);
    expect((await row(localId)).syncStatus, SyncStatus.pending);

    await signIn(null);
    await signIn(seller);
    expect(paused(), isFalse);
    expect(sent, 1);
    expect((await row(localId)).syncStatus, SyncStatus.synced);
  });

  test('chave recusada na tela de login: o login seguinte envia a '
      'fila', () async {
    await signIn(null);
    final localId = await create();
    container.read(authEventsProvider).emit(AuthFailure.invalidApiKey);
    await pumpEventQueue();
    expect(paused(), isTrue);

    await signIn(seller);

    expect(paused(), isFalse);
    expect(sent, 1);
    expect((await row(localId)).syncStatus, SyncStatus.synced);
  });

  test('mostrar o aviso da chave não pausa sozinho', () async {
    container.read(apiKeyProblemProvider.notifier).report();
    await create();

    expect(paused(), isFalse);
    expect(sent, 1);
  });

  test('a chave recusada no meio de uma execução para antes do próximo '
      'pedido', () async {
    final response = Completer<OrderDto>();
    answer = () => response.future;
    await create();
    final second = await create();
    expect(sent, 1);

    container.read(authEventsProvider).emit(AuthFailure.invalidApiKey);
    await pumpEventQueue();
    response.complete(orderDto(1));
    await pumpEventQueue();

    expect(sent, 1);
    expect((await row(second)).syncStatus, SyncStatus.pending);
  });

  test('atualizar os dados do mesmo usuário não libera a fila', () async {
    container.read(syncPauseProvider.notifier).pause();

    await signIn(
      AuthUser(
        uuid: seller.uuid,
        name: 'Bia de Souza',
        email: seller.email,
        role: seller.role,
      ),
    );

    expect(paused(), isTrue);
  });

  test('entrar com outro usuário libera e não envia a fila do '
      'anterior', () async {
    answer = () => throw httpError(401);
    final localId = await create();

    answer = () => orderDto(sent);
    await signIn(admin);

    expect(paused(), isFalse);
    expect(sent, 1);
    expect((await row(localId)).syncStatus, SyncStatus.pending);
  });

  test('o engine pausado não envia nem chamado direto', () async {
    container.read(syncPauseProvider.notifier).pause();
    await create();

    await container.read(syncEngineProvider).run(ignoreBackoff: true);

    expect(sent, 0);
  });
}
