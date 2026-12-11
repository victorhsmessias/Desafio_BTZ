import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/storage/auth_token_store.dart';
import 'package:pedidos_em_campo/core/storage/secure_storage.dart';
import 'package:pedidos_em_campo/features/auth/data/auth_api.dart';
import 'package:pedidos_em_campo/features/auth/data/auth_repository.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';
import 'package:pedidos_em_campo/features/auth/domain/login_failure.dart';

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

ApiException _http(int status, {Map<String, List<String>> fields = const {}}) =>
    ApiException(
      kind: ApiErrorKind.http,
      statusCode: status,
      message: 'msg da API',
      fieldErrors: fields,
    );

void main() {
  final now = DateTime.utc(2026, 12, 11, 12);
  late _MockAuthApi api;
  late InMemoryStore storage;
  String? apiKey;

  AuthRepository repository() => AuthRepository(
    api: api,
    store: AuthTokenStore(storage),
    clock: () => now,
    readApiKey: () async => apiKey,
  );

  setUp(() {
    api = _MockAuthApi();
    storage = InMemoryStore();
    apiKey = 'chave';
  });

  group('login', () {
    test('grava token, expires_at e usuário no secure storage', () async {
      final expiresAt = now.add(const Duration(hours: 6));
      when(() => api.login(email: 'bia@teste.com', password: 'senha123'))
          .thenAnswer(
            (_) async => LoginResponse(
              accessToken: 'tok',
              expiresAt: expiresAt,
              user: _user,
            ),
          );

      final session = await repository().login(
        email: '  bia@teste.com ',
        password: 'senha123',
        rememberEmail: true,
      );

      expect(session.user, _user);
      expect(session.expiresAt, expiresAt);
      expect(storage.values[StorageKeys.authToken], 'tok');
      expect(
        DateTime.parse(storage.values[StorageKeys.authExpiresAt]!),
        expiresAt,
      );
      expect(
        jsonDecode(storage.values[StorageKeys.authUser]!),
        jsonDecode(_userJson),
      );
      expect(storage.values[StorageKeys.rememberedEmail], 'bia@teste.com');
    });

    test('sem "lembrar" apaga o e-mail lembrado', () async {
      storage.values[StorageKeys.rememberedEmail] = 'antigo@teste.com';
      when(
        () => api.login(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenAnswer(
        (_) async => LoginResponse(
          accessToken: 'tok',
          expiresAt: now.add(const Duration(hours: 6)),
          user: _user,
        ),
      );

      await repository().login(email: 'bia@teste.com', password: 'x');

      expect(storage.values.containsKey(StorageKeys.rememberedEmail), isFalse);
    });

    test('sem API key nem chama a API', () async {
      apiKey = null;

      await expectLater(
        repository().login(email: 'a@b.com', password: 'x'),
        throwsA(
          isA<LoginFailure>().having(
            (f) => f.kind,
            'kind',
            LoginFailureKind.missingApiKey,
          ),
        ),
      );
      verifyNever(
        () => api.login(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      );
    });

    Future<LoginFailure> failWith(
      ApiException error, {
      ApiException? probe,
    }) async {
      when(
        () => api.login(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenThrow(error);
      if (probe == null) {
        when(() => api.checkApiKey()).thenAnswer((_) async {});
      } else {
        when(() => api.checkApiKey()).thenThrow(probe);
      }
      try {
        await repository().login(email: 'bia@teste.com', password: 'errada1');
      } on LoginFailure catch (failure) {
        expect(storage.values.containsKey(StorageKeys.authToken), isFalse);
        return failure;
      }
      fail('o login deveria falhar');
    }

    test('401 com a chave aceita vira credenciais inválidas (E27)', () async {
      final failure = await failWith(_http(401));

      expect(failure.kind, LoginFailureKind.invalidCredentials);
      expect(failure.message, 'E-mail ou senha incorretos.');
      verify(() => api.checkApiKey()).called(1);
    });

    test('401 com a chave também recusada vira chave inválida (E16)', () async {
      final failure = await failWith(_http(401), probe: _http(401));

      expect(failure.kind, LoginFailureKind.invalidApiKey);
      expect(failure.message, contains('Chave da API inválida ou vencida'));
    });

    test('401 sem conseguir conferir a chave fica como credenciais', () async {
      final failure = await failWith(
        _http(401),
        probe: const ApiException(kind: ApiErrorKind.network),
      );

      expect(failure.kind, LoginFailureKind.invalidCredentials);
    });

    test('422 traz os erros por campo', () async {
      final failure = await failWith(
        _http(
          422,
          fields: {
            'email': ['O e-mail é inválido.'],
          },
        ),
      );

      expect(failure.kind, LoginFailureKind.validation);
      expect(failure.fieldError('email'), 'O e-mail é inválido.');
      expect(failure.fieldError('password'), isNull);
      verifyNever(() => api.checkApiKey());
    });

    test('429 pede para aguardar', () async {
      final failure = await failWith(_http(429));

      expect(failure.kind, LoginFailureKind.tooManyAttempts);
      expect(failure.message, contains('Aguarde um minuto'));
    });

    test('sem rede ou timeout vira erro de conexão', () async {
      for (final kind in [ApiErrorKind.network, ApiErrorKind.timeout]) {
        final failure = await failWith(ApiException(kind: kind));
        expect(failure.kind, LoginFailureKind.network, reason: kind.name);
      }
    });

    test('5xx vira erro genérico com a mensagem da API', () async {
      final failure = await failWith(_http(500));

      expect(failure.kind, LoginFailureKind.unknown);
      expect(failure.message, 'msg da API');
    });
  });

  group('restore', () {
    void saveSession(DateTime expiresAt) {
      storage.values[StorageKeys.authToken] = 'tok';
      storage.values[StorageKeys.authExpiresAt] = expiresAt.toIso8601String();
      storage.values[StorageKeys.authUser] = _userJson;
    }

    test('sessão válida volta sem chamar a API (funciona offline)', () async {
      final expiresAt = now.add(const Duration(hours: 2));
      saveSession(expiresAt);

      final restored = await repository().restore();

      expect(restored.session?.user, _user);
      expect(restored.session?.expiresAt, expiresAt);
      expect(restored.expired, isFalse);
      verifyZeroInteractions(api);
    });

    test('token vencido (6 h) é apagado antes de chamar a API', () async {
      saveSession(now.subtract(const Duration(minutes: 5)));

      final restored = await repository().restore();

      expect(restored.session, isNull);
      expect(restored.expired, isTrue);
      expect(storage.values.containsKey(StorageKeys.authToken), isFalse);
      expect(storage.values.containsKey(StorageKeys.authExpiresAt), isFalse);
      expect(
        storage.values[StorageKeys.authUser],
        _userJson,
        reason: 'só o token sai',
      );
      verifyZeroInteractions(api);
    });

    test(
      'usuário guardado sem token (E29 anterior) volta como expirada',
      () async {
        storage.values[StorageKeys.authUser] = _userJson;

        final restored = await repository().restore();

        expect(restored.session, isNull);
        expect(restored.expired, isTrue);
      },
    );

    test('nada guardado: sem sessão e sem aviso', () async {
      final restored = await repository().restore();

      expect(restored.session, isNull);
      expect(restored.expired, isFalse);
    });
  });

  group('validateRemote', () {
    test('GET /auth/me atualiza o usuário guardado', () async {
      const renamed = AuthUser(
        uuid: 'u-1',
        name: 'Bia Souza',
        email: 'bia@teste.com',
        role: UserRole.seller,
      );
      when(() => api.me()).thenAnswer((_) async => renamed);

      expect(await repository().validateRemote(), renamed);
      expect(storage.values[StorageKeys.authUser], contains('Bia Souza'));
    });

    test('sem rede não derruba a sessão', () async {
      storage.values[StorageKeys.authToken] = 'tok';
      when(() => api.me())
          .thenThrow(const ApiException(kind: ApiErrorKind.network));

      expect(await repository().validateRemote(), isNull);
      expect(storage.values[StorageKeys.authToken], 'tok');
    });
  });

  group('logout', () {
    test('avisa a API e apaga a sessão local', () async {
      storage.values[StorageKeys.authToken] = 'tok';
      storage.values[StorageKeys.authExpiresAt] = now
          .add(const Duration(hours: 1))
          .toIso8601String();
      storage.values[StorageKeys.authUser] = _userJson;
      storage.values[StorageKeys.apiKey] = 'chave';
      when(() => api.logout()).thenAnswer((_) async {});

      await repository().logout();

      verify(() => api.logout()).called(1);
      expect(storage.values, {StorageKeys.apiKey: 'chave'});
    });

    test('offline também sai', () async {
      storage.values[StorageKeys.authToken] = 'tok';
      storage.values[StorageKeys.authExpiresAt] = now
          .add(const Duration(hours: 1))
          .toIso8601String();
      when(() => api.logout())
          .thenThrow(const ApiException(kind: ApiErrorKind.network));

      await repository().logout();

      expect(storage.values.containsKey(StorageKeys.authToken), isFalse);
    });

    test('com token vencido não chama a API', () async {
      storage.values[StorageKeys.authToken] = 'tok';
      storage.values[StorageKeys.authExpiresAt] = now
          .subtract(const Duration(hours: 1))
          .toIso8601String();

      await repository().logout();

      verifyNever(() => api.logout());
      expect(storage.values.containsKey(StorageKeys.authToken), isFalse);
    });
  });
}
