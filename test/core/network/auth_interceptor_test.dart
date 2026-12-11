import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/network/api_config.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/network/api_routes.dart';
import 'package:pedidos_em_campo/core/network/auth_events.dart';
import 'package:pedidos_em_campo/core/network/auth_interceptor.dart';
import 'package:pedidos_em_campo/core/network/dio_provider.dart';
import 'package:pedidos_em_campo/core/storage/auth_token_store.dart';

/// Adapter sem rede: grava as requisições e responde com [status].
class _Adapter implements HttpClientAdapter {
  _Adapter(this.status);

  final int status;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({
        'status': status,
        'message': 'msg',
        'data': <String, dynamic>{},
      }),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  final now = DateTime.utc(2026, 12, 11, 12);
  final validToken = StoredToken(
    token: 'tok-123',
    expiresAt: now.add(const Duration(hours: 5)),
  );

  late AuthEvents events;
  late List<AuthFailure> emitted;

  setUp(() {
    events = AuthEvents();
    emitted = [];
    events.stream.listen(emitted.add);
  });

  tearDown(() => events.close());

  ({Dio dio, _Adapter adapter}) build({StoredToken? token, int status = 200}) {
    final dio = createDio(
      config: const ApiConfig(baseUrl: 'https://api.test/api/v1', apiKey: ''),
      readApiKey: () async => 'chave',
      auth: AuthInterceptor(
        readToken: () async => token,
        clock: () => now,
        events: events,
      ),
    );
    final adapter = _Adapter(status);
    dio.httpClientAdapter = adapter;
    return (dio: dio, adapter: adapter);
  }

  Future<ApiException> failureOf(Future<Object?> request) async {
    try {
      await request;
    } on DioException catch (error) {
      return ApiException.fromDioException(error);
    }
    fail('a requisição deveria falhar');
  }

  group('ApiRoutes.authModeFor', () {
    test('classifica as rotas pelo security do contrato', () {
      expect(ApiRoutes.authModeFor('/auth/login'), ApiAuthMode.login);
      expect(ApiRoutes.authModeFor('/candidate'), ApiAuthMode.apiKey);
      expect(
        ApiRoutes.authModeFor('/candidate/products?page=2'),
        ApiAuthMode.apiKey,
      );
      expect(ApiRoutes.authModeFor('/orders'), ApiAuthMode.bearer);
      expect(ApiRoutes.authModeFor('/auth/me'), ApiAuthMode.bearer);
      expect(ApiRoutes.authModeFor('/candidates-x'), ApiAuthMode.bearer);
    });
  });

  test('envia o bearer nas rotas de pedido', () async {
    final h = build(token: validToken);

    await h.dio.get<dynamic>('/orders');

    expect(
      h.adapter.requests.single.headers['Authorization'],
      'Bearer tok-123',
    );
    expect(h.adapter.requests.single.headers['X-Api-Key'], 'chave');
  });

  test('não envia o bearer no login nem nas rotas /candidate', () async {
    final h = build(token: validToken);

    await h.dio.post<dynamic>('/auth/login');
    await h.dio.get<dynamic>('/candidate/customers');

    for (final request in h.adapter.requests) {
      expect(request.headers.containsKey('Authorization'), isFalse);
    }
  });

  test(
    'token vencido é barrado antes da rede e avisa sessão expirada',
    () async {
      final h = build(
        token: StoredToken(
          token: 'velho',
          expiresAt: now.subtract(const Duration(minutes: 1)),
        ),
      );

      final error = await failureOf(h.dio.get<dynamic>('/orders'));
      await pumpEventQueue();

      expect(h.adapter.requests, isEmpty);
      expect(error.isUnauthorized, isTrue);
      expect(emitted, [AuthFailure.sessionExpired]);
    },
  );

  test('token que vence em menos de 1 minuto também é barrado', () async {
    final h = build(
      token: StoredToken(
        token: 't',
        expiresAt: now.add(const Duration(seconds: 30)),
      ),
    );

    await failureOf(h.dio.get<dynamic>('/orders'));

    expect(h.adapter.requests, isEmpty);
  });

  test('sem token, rota bearer não vai à rede', () async {
    final h = build();

    final error = await failureOf(h.dio.get<dynamic>('/auth/me'));
    await pumpEventQueue();

    expect(h.adapter.requests, isEmpty);
    expect(error.isUnauthorized, isTrue);
    expect(emitted, [AuthFailure.sessionExpired]);
  });

  test('401 em rota bearer (E29) avisa sessão expirada', () async {
    final h = build(token: validToken, status: 401);

    final error = await failureOf(h.dio.get<dynamic>('/orders'));
    await pumpEventQueue();

    expect(error.isUnauthorized, isTrue);
    expect(emitted, [AuthFailure.sessionExpired]);
  });

  test('401 em rota só de chave (E16) avisa chave inválida', () async {
    final h = build(token: validToken, status: 401);

    await failureOf(h.dio.get<dynamic>('/candidate/products'));
    await pumpEventQueue();

    expect(emitted, [AuthFailure.invalidApiKey]);
  });

  test(
    '401 no login não emite evento (o repositório desempata E16/E27)',
    () async {
      final h = build(status: 401);

      await failureOf(h.dio.post<dynamic>('/auth/login'));
      await pumpEventQueue();

      expect(emitted, isEmpty);
    },
  );

  test('outros erros não emitem evento', () async {
    final h = build(token: validToken, status: 500);

    await failureOf(h.dio.get<dynamic>('/orders'));
    await pumpEventQueue();

    expect(emitted, isEmpty);
  });
}
