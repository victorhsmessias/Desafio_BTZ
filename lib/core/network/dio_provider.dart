import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_config.dart';
import 'api_key_interceptor.dart';

/// Monta o cliente HTTP da API.
///
/// Interceptors: `X-Api-Key` (fase 1). O bearer e o tratamento do 401 entram
/// na fase 2.
Dio createDio({required ApiConfig config, required ApiKeyReader readApiKey}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: config.baseUrl.trim(),
      connectTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 20),
      headers: const {Headers.acceptHeader: Headers.jsonContentType},
      contentType: Headers.jsonContentType,
      responseType: ResponseType.json,
    ),
  );
  dio.interceptors.add(ApiKeyInterceptor(readApiKey));
  return dio;
}

/// Cliente HTTP compartilhado. Só os repositórios e o `SyncEngine` usam.
final dioProvider = Provider<Dio>((ref) {
  final dio = createDio(
    config: ref.watch(apiConfigProvider),
    readApiKey: ref.watch(apiKeyReaderProvider),
  );
  ref.onDispose(dio.close);
  return dio;
});
