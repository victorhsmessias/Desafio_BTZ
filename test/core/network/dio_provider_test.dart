import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/network/api_config.dart';
import 'package:pedidos_em_campo/core/network/api_key_interceptor.dart';
import 'package:pedidos_em_campo/core/network/dio_provider.dart';

/// Adapter que não acessa a rede: guarda a requisição e responde 200.
class _RecordingAdapter implements HttpClientAdapter {
  RequestOptions? last;
  bool closed = false;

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
  void close({bool force = false}) => closed = true;
}

void main() {
  ProviderContainer containerWith(ApiConfig config) {
    final container = ProviderContainer(
      overrides: [apiConfigProvider.overrideWithValue(config)],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('apiKeyReaderProvider', () {
    test('devolve a chave do apiConfigProvider sem espaços', () async {
      final container = containerWith(
        const ApiConfig(baseUrl: 'https://api.test/api/v1', apiKey: '  chave-teste  '),
      );

      expect(await container.read(apiKeyReaderProvider)(), 'chave-teste');
    });

    test('devolve null quando a chave está vazia ou só com espaços', () async {
      for (final key in ['', '   ']) {
        final container = containerWith(
          ApiConfig(baseUrl: 'https://api.test/api/v1', apiKey: key),
        );

        expect(await container.read(apiKeyReaderProvider)(), isNull, reason: '"$key"');
      }
    });
  });

  group('dioProvider', () {
    test('usa a baseUrl (sem espaços) e a chave do apiConfigProvider sobrescrito', () async {
      final container = containerWith(
        const ApiConfig(baseUrl: ' https://api.test/api/v1 ', apiKey: 'chave-teste'),
      );
      final dio = container.read(dioProvider);
      final adapter = _RecordingAdapter();
      dio.httpClientAdapter = adapter;

      expect(dio.options.baseUrl, 'https://api.test/api/v1');

      await dio.get<dynamic>('/orders');

      expect(adapter.last!.uri.toString(), 'https://api.test/api/v1/orders');
      expect(adapter.last!.headers[ApiKeyInterceptor.headerName], 'chave-teste');
    });

    test('respeita um apiKeyReaderProvider sobrescrito (fonte da chave da fase 2)', () async {
      final container = ProviderContainer(
        overrides: [
          apiConfigProvider.overrideWithValue(
            const ApiConfig(baseUrl: 'https://api.test/api/v1', apiKey: ''),
          ),
          apiKeyReaderProvider.overrideWithValue(() async => 'chave-do-storage'),
        ],
      );
      addTearDown(container.dispose);
      final dio = container.read(dioProvider);
      final adapter = _RecordingAdapter();
      dio.httpClientAdapter = adapter;

      await dio.get<dynamic>('/candidate/products');

      expect(adapter.last!.headers[ApiKeyInterceptor.headerName], 'chave-do-storage');
    });

    test('configura JSON e os timeouts', () {
      final container = containerWith(
        const ApiConfig(baseUrl: 'https://api.test/api/v1', apiKey: 'chave'),
      );
      final options = container.read(dioProvider).options;

      expect(options.responseType, ResponseType.json);
      expect(options.contentType, Headers.jsonContentType);
      expect(options.headers[Headers.acceptHeader], Headers.jsonContentType);
      expect(options.connectTimeout, const Duration(seconds: 10));
      expect(options.sendTimeout, const Duration(seconds: 20));
      expect(options.receiveTimeout, const Duration(seconds: 20));
    });

    test('é a mesma instância enquanto o container vive', () {
      final container = containerWith(
        const ApiConfig(baseUrl: 'https://api.test/api/v1', apiKey: 'chave'),
      );

      expect(identical(container.read(dioProvider), container.read(dioProvider)), isTrue);
    });

    test('fecha o Dio quando o container é descartado', () {
      final container = ProviderContainer(
        overrides: [
          apiConfigProvider.overrideWithValue(
            const ApiConfig(baseUrl: 'https://api.test/api/v1', apiKey: 'chave'),
          ),
        ],
      );
      final adapter = _RecordingAdapter();
      container.read(dioProvider).httpClientAdapter = adapter;

      container.dispose();

      expect(adapter.closed, isTrue);
    });
  });
}
