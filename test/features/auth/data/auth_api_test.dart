import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/features/auth/data/auth_api.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';

/// Adapter sem rede: grava as requisições e devolve [body] com [status].
class _Adapter implements HttpClientAdapter {
  _Adapter({this.status = 200, this.body, this.throwConnectionError = false});

  final int status;
  final Object? body;
  final bool throwConnectionError;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (throwConnectionError) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'sem rede',
      );
    }
    return ResponseBody.fromString(
      body is String ? body! as String : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _userJson = {
  'uuid': '9b1d2c3e-0000-4000-8000-000000000001',
  'name': 'Bia Vendedora',
  'email': 'bia@teste.com',
  'type': 'seller',
  'created_at': '2026-12-02T14:30:00-03:00',
};

const _user = AuthUser(
  uuid: '9b1d2c3e-0000-4000-8000-000000000001',
  name: 'Bia Vendedora',
  email: 'bia@teste.com',
  role: UserRole.seller,
);

void main() {
  ({AuthApi api, _Adapter adapter}) build(_Adapter adapter) {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = adapter;
    addTearDown(dio.close);
    return (api: AuthApi(dio), adapter: adapter);
  }

  Future<ApiException> failureOf(Future<Object?> call) async {
    try {
      await call;
    } on ApiException catch (error) {
      return error;
    }
    fail('a chamada deveria falhar com ApiException');
  }

  group('login', () {
    test(
      'envia e-mail e senha e lê o envelope real do UserTokenResource',
      () async {
        final (:api, :adapter) = build(
          _Adapter(
            body: {
              'status': 200,
              'message': 'Login realizado.',
              'data': {
                'token_type': 'Bearer',
                'access_token': '12|Y2xpZW50ZS10b2tlbi1leGVtcGxv',
                'expires_at': '2026-12-03T20:30:00-03:00',
                'user': _userJson,
              },
            },
          ),
        );

        final response = await api.login(
          email: 'bia@teste.com',
          password: 'senha123',
        );

        expect(response.accessToken, '12|Y2xpZW50ZS10b2tlbi1leGVtcGxv');
        expect(response.expiresAt, DateTime.utc(2026, 12, 3, 23, 30));
        expect(response.user, _user);

        final request = adapter.requests.single;
        expect(request.method, 'POST');
        expect(request.path, '/auth/login');
        expect(request.data, {
          'email': 'bia@teste.com',
          'password': 'senha123',
        });
      },
    );

    test('usuário admin vem com o perfil de admin', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          body: {
            'status': 200,
            'message': 'ok',
            'data': {
              'token_type': 'Bearer',
              'access_token': 'tok',
              'expires_at': '2026-12-03T20:30:00Z',
              'user': {..._userJson, 'type': 'admin'},
            },
          },
        ),
      );

      final response = await api.login(email: 'a@teste.com', password: 'x');

      expect(response.user.isAdmin, isTrue);
    });

    test('401 vira ApiException http com a mensagem da API', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          status: 401,
          body: {'status': 401, 'message': 'Credenciais inválidas.'},
        ),
      );

      final error = await failureOf(
        api.login(email: 'bia@teste.com', password: 'x'),
      );

      expect(error.kind, ApiErrorKind.http);
      expect(error.isUnauthorized, isTrue);
      expect(error.message, 'Credenciais inválidas.');
    });

    test('422 traz os erros por campo', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          status: 422,
          body: {
            'status': 422,
            'message': 'Dados inválidos.',
            'errors': {
              'email': ['O e-mail é obrigatório.'],
            },
          },
        ),
      );

      final error = await failureOf(api.login(email: '', password: 'x'));

      expect(error.isValidation, isTrue);
      expect(error.fieldErrors['email'], ['O e-mail é obrigatório.']);
    });

    test('429 é temporário', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          status: 429,
          body: {'status': 429, 'message': 'Muitas tentativas.'},
        ),
      );

      final error = await failureOf(
        api.login(email: 'bia@teste.com', password: 'x'),
      );

      expect(error.isRateLimited, isTrue);
      expect(error.isRetryable, isTrue);
    });

    test('sem rede vira ApiException de conexão', () async {
      final (:api, adapter: _) = build(_Adapter(throwConnectionError: true));

      final error = await failureOf(
        api.login(email: 'bia@teste.com', password: 'x'),
      );

      expect(error.kind, ApiErrorKind.network);
    });

    test(
      'envelope sem data vira ApiException unknown (não FormatException)',
      () async {
        final (:api, adapter: _) = build(
          _Adapter(body: {'status': 200, 'message': 'ok'}),
        );

        final error = await failureOf(
          api.login(email: 'bia@teste.com', password: 'x'),
        );

        expect(error.kind, ApiErrorKind.unknown);
      },
    );

    test('campo faltando ou de tipo errado vira ApiException unknown (não TypeError)', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          body: {
            'status': 200,
            'message': 'ok',
            'data': {
              'token_type': 'Bearer',
              'expires_at': '2026-12-03T20:30:00Z',
              'user': _userJson,
            },
          },
        ),
      );

      final error = await failureOf(
        api.login(email: 'bia@teste.com', password: 'x'),
      );

      expect(error.kind, ApiErrorKind.unknown);
    });

    test('expires_at inválido vira ApiException unknown', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          body: {
            'status': 200,
            'message': 'ok',
            'data': {
              'token_type': 'Bearer',
              'access_token': 'tok',
              'expires_at': 'amanhã',
              'user': _userJson,
            },
          },
        ),
      );

      final error = await failureOf(
        api.login(email: 'bia@teste.com', password: 'x'),
      );

      expect(error.kind, ApiErrorKind.unknown);
    });
  });

  group('me', () {
    test('GET /auth/me devolve o usuário do envelope', () async {
      final (:api, :adapter) = build(
        _Adapter(body: {'status': 200, 'message': 'ok', 'data': _userJson}),
      );

      expect(await api.me(), _user);
      expect(adapter.requests.single.method, 'GET');
      expect(adapter.requests.single.path, '/auth/me');
    });

    test('perfil desconhecido vira ApiException unknown', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          body: {
            'status': 200,
            'message': 'ok',
            'data': {..._userJson, 'type': 'gerente'},
          },
        ),
      );

      final error = await failureOf(api.me());

      expect(error.kind, ApiErrorKind.unknown);
    });
  });

  group('logout e checkApiKey', () {
    test('logout faz POST /auth/logout', () async {
      final (:api, :adapter) = build(
        _Adapter(body: {'status': 200, 'message': 'ok', 'data': null}),
      );

      await api.logout();

      expect(adapter.requests.single.method, 'POST');
      expect(adapter.requests.single.path, '/auth/logout');
    });

    test('checkApiKey faz GET /candidate e 401 vira ApiException', () async {
      final (:api, :adapter) = build(
        _Adapter(
          status: 401,
          body: {'status': 401, 'message': 'API key inválida.'},
        ),
      );

      final error = await failureOf(api.checkApiKey());

      expect(adapter.requests.single.path, '/candidate');
      expect(error.isUnauthorized, isTrue);
    });
  });
}
