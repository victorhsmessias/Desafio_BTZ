import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/network/api_config.dart';
import 'package:pedidos_em_campo/core/network/api_key_interceptor.dart';
import 'package:pedidos_em_campo/core/network/dio_provider.dart';

/// Adapter que não acessa a rede: guarda a requisição e responde 200.
class _RecordingAdapter implements HttpClientAdapter {
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = options;
    return ResponseBody.fromString(
      jsonEncode({'status': 200, 'data': <String, dynamic>{}}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _RecordingAdapter adapter;

  Dio buildDio(ApiConfig config) {
    final dio = createDio(
      config: config,
      readApiKey: () async => config.hasApiKey ? config.apiKey : null,
    );
    adapter = _RecordingAdapter();
    dio.httpClientAdapter = adapter;
    return dio;
  }

  test('envia X-Api-Key quando a chave existe', () async {
    final dio = buildDio(
      const ApiConfig(
        baseUrl: 'https://api.test/api/v1',
        apiKey: 'chave-teste',
      ),
    );

    await dio.get<dynamic>('/candidate/customers');

    expect(adapter.last!.headers[ApiKeyInterceptor.headerName], 'chave-teste');
    expect(
      adapter.last!.uri.toString(),
      'https://api.test/api/v1/candidate/customers',
    );
    expect(adapter.last!.headers['Accept'], Headers.jsonContentType);
  });

  test('não envia o header quando a chave está vazia', () async {
    final dio = buildDio(
      const ApiConfig(baseUrl: 'https://api.test/api/v1', apiKey: ''),
    );

    await dio.get<dynamic>('/candidate/customers');

    expect(
      adapter.last!.headers.containsKey(ApiKeyInterceptor.headerName),
      isFalse,
    );
  });

  test(
    'lê a chave a cada requisição (troca de chave sem recriar o Dio)',
    () async {
      var key = 'primeira';
      final dio = createDio(
        config: const ApiConfig(baseUrl: 'https://api.test', apiKey: ''),
        readApiKey: () async => key,
      );
      adapter = _RecordingAdapter();
      dio.httpClientAdapter = adapter;

      await dio.get<dynamic>('/a');
      expect(adapter.last!.headers[ApiKeyInterceptor.headerName], 'primeira');

      key = 'segunda';
      await dio.get<dynamic>('/b');
      expect(adapter.last!.headers[ApiKeyInterceptor.headerName], 'segunda');
    },
  );

  test('ApiConfig não expõe a chave no toString', () {
    const config = ApiConfig(baseUrl: 'https://api.test', apiKey: 'segredo');
    expect(config.toString(), isNot(contains('segredo')));
    expect(config.isConfigured, isTrue);
    expect(
      const ApiConfig(baseUrl: 'https://api.test', apiKey: ' ').isConfigured,
      isFalse,
    );
  });
}
