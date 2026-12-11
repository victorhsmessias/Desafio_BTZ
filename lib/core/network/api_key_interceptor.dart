import 'package:dio/dio.dart';

import 'api_config.dart';

/// Injeta o header `X-Api-Key` em todas as requisições.
///
/// Sem chave configurada, a requisição segue sem o header e a API responde
/// 401 (E16), tratado na fase 2.
class ApiKeyInterceptor extends Interceptor {
  ApiKeyInterceptor(this._readApiKey);

  static const headerName = 'X-Api-Key';

  final ApiKeyReader _readApiKey;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final key = await _readApiKey();
    if (key != null && key.isNotEmpty) {
      options.headers[headerName] = key;
    }
    handler.next(options);
  }
}
