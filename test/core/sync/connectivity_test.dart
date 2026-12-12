import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/sync/connectivity.dart';
import 'package:pedidos_em_campo/features/auth/data/auth_api.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';

import '../../helpers/fake_network.dart';

class _MockAuthApi extends Mock implements AuthApi {}

const _user = AuthUser(
  uuid: 'user-1',
  name: 'Bia Vendedora',
  email: 'bia@teste.com',
  role: UserRole.seller,
);

void main() {
  group('onlineProvider', () {
    late FakeNetwork network;
    late bool reachable;
    late int probes;

    setUp(() {
      network = FakeNetwork();
      reachable = true;
      probes = 0;
    });

    ProviderContainer open() {
      final c = ProviderContainer(
        overrides: [
          networkMonitorProvider.overrideWithValue(network),
          serverProbeProvider.overrideWithValue(() async {
            probes++;
            return reachable;
          }),
        ],
      );
      addTearDown(c.dispose);
      c.listen(onlineProvider, (_, _) {}, fireImmediately: true);
      return c;
    }

    test('com rede na abertura fica online sem consultar o servidor', () async {
      final c = open();
      await pumpEventQueue();

      expect(c.read(onlineProvider), isTrue);
      expect(probes, 0);
    });

    test('sem rede na abertura fica offline', () async {
      network.up = false;
      final c = open();
      await pumpEventQueue();

      expect(c.read(onlineProvider), isFalse);
    });

    test('a rede só conta como de volta quando o servidor responde; até lá '
        'pergunta de novo em intervalos crescentes', () {
      fakeAsync((async) {
        final c = open();
        async.flushMicrotasks();
        network.change(up: false);
        expect(c.read(onlineProvider), isFalse);

        reachable = false;
        network.change(up: true);
        async.flushMicrotasks();
        expect(c.read(onlineProvider), isFalse);
        expect(probes, 1);

        async.elapse(const Duration(seconds: 5));
        expect(probes, 2);
        async.elapse(const Duration(seconds: 9));
        expect(probes, 2);

        reachable = true;
        async.elapse(const Duration(seconds: 1));
        expect(probes, 3);
        expect(c.read(onlineProvider), isTrue);
        async.elapse(const Duration(minutes: 5));
        expect(probes, 3);
      });
    });

    test('rede que some de novo cancela as tentativas', () {
      fakeAsync((async) {
        final c = open();
        async.flushMicrotasks();
        network.change(up: false);
        reachable = false;
        network.change(up: true);
        async.flushMicrotasks();
        network.change(up: false);

        async.elapse(const Duration(minutes: 5));
        expect(probes, 1);
        expect(c.read(onlineProvider), isFalse);
      });
    });

    test('recheck depois de uma falha: offline se o servidor não responde', () {
      fakeAsync((async) {
        final c = open();
        async.flushMicrotasks();
        reachable = false;
        c.read(onlineProvider.notifier).recheck();
        async.flushMicrotasks();

        expect(c.read(onlineProvider), isFalse);
      });
    });
  });

  group('serverProbeProvider', () {
    late _MockAuthApi api;

    setUp(() => api = _MockAuthApi());

    Future<bool> probe({AuthUser? user = _user}) {
      final c = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          authApiProvider.overrideWithValue(api),
        ],
      );
      addTearDown(c.dispose);
      return c.read(serverProbeProvider)();
    }

    test('GET /auth/me respondeu: ao alcance', () async {
      when(() => api.me()).thenAnswer((_) async => _user);
      expect(await probe(), isTrue);
    });

    test('resposta de erro também prova que há servidor', () async {
      when(
        () => api.me(),
      ).thenThrow(const ApiException(kind: ApiErrorKind.http, statusCode: 500));
      expect(await probe(), isTrue);
    });

    test('sem rede ou timeout: fora do alcance', () async {
      for (final kind in [ApiErrorKind.network, ApiErrorKind.timeout]) {
        when(() => api.me()).thenThrow(ApiException(kind: kind));
        expect(await probe(), isFalse);
      }
    });

    test('sem usuário logado não chama a API', () async {
      expect(await probe(user: null), isTrue);
      verifyNever(() => api.me());
    });
  });
}
