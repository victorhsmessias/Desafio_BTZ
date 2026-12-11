import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/network/auth_events.dart';
import 'package:pedidos_em_campo/core/storage/api_key_store.dart';
import 'package:pedidos_em_campo/core/storage/auth_token_store.dart';
import 'package:pedidos_em_campo/core/storage/secure_storage.dart';
import 'package:pedidos_em_campo/core/utils/clock.dart';
import 'package:pedidos_em_campo/features/auth/data/auth_api.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_session.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';
import 'package:pedidos_em_campo/features/auth/domain/login_failure.dart';
import 'package:pedidos_em_campo/features/auth/presentation/api_key_problem_notifier.dart';
import 'package:pedidos_em_campo/features/auth/presentation/login_notifier.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';

import '../../../helpers/in_memory_store.dart';

class _MockAuthApi extends Mock implements AuthApi {}

const _user = AuthUser(
  uuid: 'u-1',
  name: 'Bia Vendedora',
  email: 'bia@teste.com',
  role: UserRole.seller,
);

const _userJson =
    '{"uuid":"u-1","name":"Bia Vendedora","email":"bia@teste.com","type":"seller"}';

void main() {
  final now = DateTime.utc(2026, 12, 11, 12);
  late _MockAuthApi api;
  late InMemoryStore storage;

  setUp(() {
    api = _MockAuthApi();
    storage = InMemoryStore();
    when(() => api.me()).thenAnswer((_) async => _user);
  });

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        authApiProvider.overrideWithValue(api),
        secureStorageProvider.overrideWithValue(storage),
        apiKeyReaderProvider.overrideWithValue(() async => 'chave'),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  void saveSession({Duration validFor = const Duration(hours: 3)}) {
    storage.values[StorageKeys.authToken] = 'tok';
    storage.values[StorageKeys.authExpiresAt] = now
        .add(validFor)
        .toIso8601String();
    storage.values[StorageKeys.authUser] = _userJson;
  }

  group('SessionNotifier', () {
    test('sem nada guardado abre deslogado, sem aviso', () async {
      final c = container();

      expect(await c.read(sessionProvider.future), const Unauthenticated());
    });

    test('restaura a sessão guardada e confere com /auth/me', () async {
      saveSession();
      final c = container();

      final state = await c.read(sessionProvider.future);
      await pumpEventQueue();

      expect(state, isA<Authenticated>());
      expect((state as Authenticated).user, _user);
      verify(() => api.me()).called(1);
    });

    test('abre logado mesmo offline', () async {
      saveSession();
      when(() => api.me())
          .thenThrow(const ApiException(kind: ApiErrorKind.network));
      final c = container();

      await c.read(sessionProvider.future);
      await pumpEventQueue();

      expect(c.read(sessionProvider).value, isA<Authenticated>());
      expect(storage.values[StorageKeys.authToken], 'tok');
    });

    test('token vencido abre no login com aviso de sessão expirada', () async {
      saveSession(validFor: const Duration(minutes: -1));
      final c = container();

      expect(
        await c.read(sessionProvider.future),
        const Unauthenticated(expired: true),
      );
      verifyNever(() => api.me());
    });

    test('401 E29 apaga só o token: usuário, API key e banco ficam', () async {
      saveSession();
      storage.values[StorageKeys.apiKey] = 'chave';
      storage.values[StorageKeys.rememberedEmail] = 'bia@teste.com';
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.customers)
          .insert(
            CustomersCompanion.insert(
              uuid: 'c-1',
              name: 'Mercado',
              document: '11222333000181',
              city: 'São Paulo',
              state: 'SP',
              cachedAt: now,
              phone: const Value(null),
            ),
          );
      final c = container();
      await c.read(sessionProvider.future);

      c.read(authEventsProvider).emit(AuthFailure.sessionExpired);
      await pumpEventQueue();

      expect(
        c.read(sessionProvider).value,
        const Unauthenticated(expired: true),
      );
      expect(storage.values.containsKey(StorageKeys.authToken), isFalse);
      expect(storage.values.containsKey(StorageKeys.authExpiresAt), isFalse);
      expect(storage.values[StorageKeys.authUser], _userJson);
      expect(storage.values[StorageKeys.apiKey], 'chave');
      expect(storage.values[StorageKeys.rememberedEmail], 'bia@teste.com');
      expect(await db.select(db.customers).get(), hasLength(1));
    });

    test('evento de sessão expirada sem ninguém logado é ignorado', () async {
      final c = container();
      await c.read(sessionProvider.future);

      c.read(authEventsProvider).emit(AuthFailure.sessionExpired);
      await pumpEventQueue();

      expect(c.read(sessionProvider).value, const Unauthenticated());
    });

    test('logout volta ao login sem aviso de expiração', () async {
      saveSession();
      when(() => api.logout()).thenAnswer((_) async {});
      final c = container();
      await c.read(sessionProvider.future);

      await c.read(sessionProvider.notifier).logout();

      expect(c.read(sessionProvider).value, const Unauthenticated());
      expect(storage.values.containsKey(StorageKeys.authUser), isFalse);
    });
  });

  group('SessionNotifier — vencimento com o app aberto', () {
    // O relógio fica parado em `now`; o timer real dispara em ~50 ms porque o
    // token vence 1 minuto (folga) + 50 ms depois de `now`.
    const shortly = Duration(milliseconds: 50);
    const wait = Duration(milliseconds: 250);
    final soon = StoredToken.expirySkew + shortly;

    test(
      'sessão restaurada que vence vira Unauthenticated(expired: true)',
      () async {
        saveSession(validFor: soon);
        final c = container();

        expect(await c.read(sessionProvider.future), isA<Authenticated>());

        await Future<void>.delayed(wait);

        expect(
          c.read(sessionProvider).value,
          const Unauthenticated(expired: true),
        );
        expect(c.read(currentUserProvider), isNull);
      },
    );

    test(
      'ao vencer apaga só o token; usuário e e-mail lembrado ficam',
      () async {
        saveSession(validFor: soon);
        storage.values[StorageKeys.rememberedEmail] = 'bia@teste.com';
        final c = container();
        await c.read(sessionProvider.future);

        await Future<void>.delayed(wait);

        expect(storage.values.containsKey(StorageKeys.authToken), isFalse);
        expect(storage.values.containsKey(StorageKeys.authExpiresAt), isFalse);
        expect(storage.values[StorageKeys.authUser], _userJson);
        expect(storage.values[StorageKeys.rememberedEmail], 'bia@teste.com');
      },
    );

    test('antes do vencimento continua autenticado', () async {
      saveSession(
        validFor: StoredToken.expirySkew + const Duration(seconds: 30),
      );
      final c = container();
      await c.read(sessionProvider.future);

      await Future<void>.delayed(wait);

      expect(c.read(sessionProvider).value, isA<Authenticated>());
      expect(storage.values[StorageKeys.authToken], 'tok');
    });

    test('signedIn agenda o vencimento da nova sessão', () async {
      final c = container();
      await c.read(sessionProvider.future);

      c
          .read(sessionProvider.notifier)
          .signedIn(AuthSession(user: _user, expiresAt: now.add(soon)));
      expect(c.read(sessionProvider).value, isA<Authenticated>());

      await Future<void>.delayed(wait);

      expect(
        c.read(sessionProvider).value,
        const Unauthenticated(expired: true),
      );
    });

    test('novo login substitui o timer da sessão anterior', () async {
      saveSession(validFor: soon);
      final c = container();
      await c.read(sessionProvider.future);

      c
          .read(sessionProvider.notifier)
          .signedIn(
            AuthSession(
              user: _user,
              expiresAt: now.add(const Duration(hours: 6)),
            ),
          );
      await Future<void>.delayed(wait);

      expect(c.read(sessionProvider).value, isA<Authenticated>());
    });

    test('logout cancela o timer e não mostra aviso de expiração', () async {
      saveSession(validFor: soon);
      when(() => api.logout()).thenAnswer((_) async {});
      final c = container();
      await c.read(sessionProvider.future);

      await c.read(sessionProvider.notifier).logout();
      await Future<void>.delayed(wait);

      expect(c.read(sessionProvider).value, const Unauthenticated());
    });
  });

  group('SessionNotifier — conferência com /auth/me', () {
    test(
      'usuário atualizado no servidor substitui o guardado na sessão',
      () async {
        const renamed = AuthUser(
          uuid: 'u-1',
          name: 'Bia Souza',
          email: 'bia@teste.com',
          role: UserRole.seller,
        );
        when(() => api.me()).thenAnswer((_) async => renamed);
        saveSession();
        final c = container();

        await c.read(sessionProvider.future);
        await pumpEventQueue();

        expect(c.read(currentUserProvider), renamed);
        expect(
          (c.read(sessionProvider).value! as Authenticated).session.expiresAt,
          now.add(const Duration(hours: 3)),
        );
      },
    );

    test('resposta do /auth/me depois de sair não reabre a sessão', () async {
      final pending = Completer<AuthUser>();
      when(() => api.me()).thenAnswer((_) => pending.future);
      when(() => api.logout()).thenAnswer((_) async {});
      saveSession();
      final c = container();
      await c.read(sessionProvider.future);

      await c.read(sessionProvider.notifier).logout();
      pending.complete(_user);
      await pumpEventQueue();

      expect(c.read(sessionProvider).value, const Unauthenticated());
    });
  });

  group('ApiKeyProblemNotifier', () {
    test('liga com o evento de chave inválida (E16)', () async {
      final c = container();
      expect(c.read(apiKeyProblemProvider), isFalse);

      c.read(authEventsProvider).emit(AuthFailure.invalidApiKey);
      await pumpEventQueue();

      expect(c.read(apiKeyProblemProvider), isTrue);
    });
  });

  group('LoginNotifier', () {
    test('login ok autentica a sessão', () async {
      when(() => api.login(email: 'bia@teste.com', password: 'senha123'))
          .thenAnswer(
            (_) async => LoginResponse(
              accessToken: 'tok',
              expiresAt: now.add(const Duration(hours: 6)),
              user: _user,
            ),
          );
      final c = container();
      await c.read(sessionProvider.future);

      final future = c
          .read(loginProvider.notifier)
          .submit(
            email: 'bia@teste.com',
            password: 'senha123',
            rememberEmail: false,
          );
      expect(c.read(loginProvider).submitting, isTrue);

      expect(await future, isTrue);
      expect(c.read(loginProvider).submitting, isFalse);
      expect(c.read(loginProvider).failure, isNull);
      expect(
        c.read(sessionProvider).value,
        Authenticated(
          AuthSession(
            user: _user,
            expiresAt: now.add(const Duration(hours: 6)),
          ),
        ),
      );
      expect(c.read(currentUserProvider), _user);
    });

    test('falha guarda o erro e mantém deslogado', () async {
      when(
        () => api.login(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenThrow(const ApiException(kind: ApiErrorKind.http, statusCode: 429));
      final c = container();
      await c.read(sessionProvider.future);

      final ok = await c
          .read(loginProvider.notifier)
          .submit(email: 'bia@teste.com', password: 'x', rememberEmail: true);

      expect(ok, isFalse);
      expect(
        c.read(loginProvider).failure?.kind,
        LoginFailureKind.tooManyAttempts,
      );
      expect(c.read(sessionProvider).value, const Unauthenticated());

      c.read(loginProvider.notifier).clearFailure();
      expect(c.read(loginProvider).failure, isNull);
    });

    test('chave inválida no login liga o aviso de chave', () async {
      const unauthorized = ApiException(
        kind: ApiErrorKind.http,
        statusCode: 401,
      );
      when(
        () => api.login(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenThrow(unauthorized);
      when(() => api.checkApiKey()).thenThrow(unauthorized);
      final c = container();
      await c.read(sessionProvider.future);

      await c
          .read(loginProvider.notifier)
          .submit(email: 'bia@teste.com', password: 'x', rememberEmail: true);

      expect(
        c.read(loginProvider).failure?.kind,
        LoginFailureKind.invalidApiKey,
      );
      expect(c.read(apiKeyProblemProvider), isTrue);
    });
  });
}
