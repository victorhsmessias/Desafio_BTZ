import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/network/auth_events.dart';
import 'package:pedidos_em_campo/core/sync/connectivity.dart';
import 'package:pedidos_em_campo/core/sync/sync_engine.dart';
import 'package:pedidos_em_campo/core/sync/sync_notifier.dart';
import 'package:pedidos_em_campo/core/sync/sync_pause.dart';
import 'package:pedidos_em_campo/core/utils/clock.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';

import '../../helpers/fake_network.dart';

class _MockEngine extends Mock implements SyncEngine {}

const _user = AuthUser(
  uuid: 'user-1',
  name: 'Bia Vendedora',
  email: 'bia@teste.com',
  role: UserRole.seller,
);

class _TestUser extends Notifier<AuthUser?> {
  _TestUser(this._initial);

  final AuthUser? _initial;

  @override
  AuthUser? build() => _initial;

  void set(AuthUser? user) => state = user;
}

final _userProvider = NotifierProvider<_TestUser, AuthUser?>(
  () => _TestUser(_user),
);

void main() {
  final start = DateTime.utc(2026, 12, 11, 15);
  late _MockEngine engine;
  late FakeNetwork network;
  late List<bool> runs;
  late SyncRunResult result;
  late bool reachable;

  setUp(() {
    engine = _MockEngine();
    network = FakeNetwork();
    runs = [];
    result = const SyncRunResult();
    reachable = true;
    when(() => engine.isRunning).thenReturn(false);
    when(() => engine.run(ignoreBackoff: any(named: 'ignoreBackoff')))
        .thenAnswer((call) async {
          runs.add(call.namedArguments[#ignoreBackoff] as bool);
          return result;
        });
  });

  ProviderContainer open(FakeAsync async, {AuthUser? user = _user}) {
    final c = ProviderContainer(
      overrides: [
        _userProvider.overrideWith(() => _TestUser(user)),
        currentUserProvider.overrideWith((ref) => ref.watch(_userProvider)),
        syncEngineProvider.overrideWithValue(engine),
        networkMonitorProvider.overrideWithValue(network),
        serverProbeProvider.overrideWithValue(() async => reachable),
        clockProvider.overrideWithValue(() => start.add(async.elapsed)),
      ],
    );
    addTearDown(c.dispose);
    c.listen(syncProvider, (_, _) {}, fireImmediately: true);
    async.flushMicrotasks();
    return c;
  }

  test('abrir o app com sessão envia a fila', () {
    fakeAsync((async) {
      open(async);
      expect(runs, [false]);
    });
  });

  test('sem sessão não envia; o login dispara', () {
    fakeAsync((async) {
      final c = open(async, user: null);
      expect(runs, isEmpty);

      c.read(_userProvider.notifier).set(_user);
      async.elapse(Duration.zero);
      expect(runs, [false]);
    });
  });

  test('cada ação dispara um envio', () {
    fakeAsync((async) {
      final c = open(async);
      runs.clear();
      c.read(syncProvider.notifier).request();
      async.flushMicrotasks();
      expect(runs, [false]);
    });
  });

  test('offline não envia; a volta da rede envia sem esperar o backoff', () {
    fakeAsync((async) {
      network.up = false;
      final c = open(async);
      runs.clear();
      c.read(syncProvider.notifier).request();
      async.flushMicrotasks();
      expect(runs, isEmpty);

      network.change(up: true);
      async.flushMicrotasks();
      expect(runs, [true]);
    });
  });

  test('roda de novo quando o backoff vence', () {
    fakeAsync((async) {
      result = SyncRunResult(
        nextAttemptAt: start.add(const Duration(seconds: 4)),
      );
      open(async);
      runs.clear();
      result = const SyncRunResult();

      async.elapse(const Duration(seconds: 3));
      expect(runs, isEmpty);
      async.elapse(const Duration(seconds: 1));
      expect(runs, [false]);
      async.elapse(const Duration(minutes: 10));
      expect(runs, hasLength(1));
    });
  });

  test('sair cancela o backoff agendado', () {
    fakeAsync((async) {
      result = SyncRunResult(
        nextAttemptAt: start.add(const Duration(seconds: 4)),
      );
      final c = open(async);
      runs.clear();

      c.read(_userProvider.notifier).set(null);
      async.elapse(const Duration(minutes: 1));
      expect(runs, isEmpty);
    });
  });

  test('falha de rede com o servidor ao alcance: segue online e tenta de novo '
      'no fim do backoff', () {
    fakeAsync((async) {
      result = SyncRunResult(
        nextAttemptAt: start.add(const Duration(seconds: 2)),
        networkFailed: true,
      );
      final c = open(async);
      expect(c.read(onlineProvider), isTrue);
      runs.clear();
      result = const SyncRunResult();

      async.elapse(const Duration(seconds: 2));
      expect(runs, [false]);
    });
  });

  test('falha de rede no envio confere o servidor e deixa o app offline', () {
    fakeAsync((async) {
      reachable = false;
      result = const SyncRunResult(networkFailed: true);
      final c = open(async);
      async.flushMicrotasks();
      expect(c.read(onlineProvider), isFalse);

      runs.clear();
      reachable = true;
      result = const SyncRunResult();
      async.elapse(const Duration(seconds: 5));
      expect(c.read(onlineProvider), isTrue);
      expect(runs, [true]);
    });
  });

  group('fila pausada', () {
    test('não envia por timer, ação, rede nem pull-to-refresh; o novo login '
        'libera', () {
      fakeAsync((async) {
        result = SyncRunResult(
          nextAttemptAt: start.add(const Duration(seconds: 4)),
        );
        final c = open(async);
        runs.clear();
        result = const SyncRunResult();

        c.read(syncPauseProvider.notifier).pause();
        async.elapse(const Duration(minutes: 10));
        expect(runs, isEmpty, reason: 'timer do backoff');

        c.read(syncProvider.notifier).request();
        async.flushMicrotasks();
        expect(runs, isEmpty, reason: 'ação do usuário');

        network.change(up: false);
        async.flushMicrotasks();
        network.change(up: true);
        async.flushMicrotasks();
        expect(c.read(onlineProvider), isTrue);
        expect(runs, isEmpty, reason: 'volta da rede');

        c.read(syncProvider.notifier).syncNow();
        async.flushMicrotasks();
        expect(runs, isEmpty, reason: 'pull-to-refresh');

        c.read(_userProvider.notifier).set(null);
        async.elapse(Duration.zero);
        c.read(_userProvider.notifier).set(_user);
        async.elapse(Duration.zero);
        expect(runs, [false]);
      });
    });

    test('a chave recusada cancela o backoff já agendado', () {
      fakeAsync((async) {
        result = SyncRunResult(
          nextAttemptAt: start.add(const Duration(seconds: 4)),
        );
        final c = open(async);
        runs.clear();
        result = const SyncRunResult();

        c.read(authEventsProvider).emit(AuthFailure.invalidApiKey);
        async.elapse(const Duration(minutes: 1));

        expect(c.read(syncPauseProvider), isTrue);
        expect(runs, isEmpty);
      });
    });
  });
}
