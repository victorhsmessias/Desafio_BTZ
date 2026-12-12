import 'package:dio/dio.dart';

import 'api_config.dart';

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
