import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/api_key_store.dart';
import '../storage/auth_token_store.dart';
import '../utils/clock.dart';
import 'api_config.dart';
import 'api_key_interceptor.dart';
import 'auth_events.dart';
import 'auth_interceptor.dart';

/// Monta o cliente HTTP da API.
///
/// Interceptors: `X-Api-Key` (lida do secure storage) e, se [auth] vier,
/// o bearer com o tratamento do 401.
Dio createDio({
  required ApiConfig config,
  required ApiKeyReader readApiKey,
  AuthInterceptor? auth,
}) {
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
  if (auth != null) dio.interceptors.add(auth);
  return dio;
}

/// Cliente HTTP compartilhado. Só os repositórios e o `SyncEngine` usam.
final dioProvider = Provider<Dio>((ref) {
  final tokens = ref.watch(authTokenStoreProvider);
  final dio = createDio(
    config: ref.watch(apiConfigProvider),
    readApiKey: ref.watch(apiKeyReaderProvider),
    auth: AuthInterceptor(
      readToken: tokens.readToken,
      clock: ref.watch(clockProvider),
      events: ref.watch(authEventsProvider),
    ),
  );
  ref.onDispose(dio.close);
  return dio;
});
