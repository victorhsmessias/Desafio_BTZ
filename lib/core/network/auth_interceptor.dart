import 'package:dio/dio.dart';

import '../storage/auth_token_store.dart';
import '../utils/clock.dart';
import 'api_exception.dart';
import 'api_routes.dart';
import 'auth_events.dart';

/// Lê o token guardado (ou `null` sem sessão).
typedef TokenReader = Future<StoredToken?> Function();

/// Injeta `Authorization: Bearer` e trata o 401.
///
/// - Rotas com bearer: token vencido pelo relógio é barrado antes da rede e
///   vira [AuthFailure.sessionExpired], igual a um 401 E29 da API.
/// - 401 em rota só de `X-Api-Key` vira [AuthFailure.invalidApiKey] (E16).
/// - 401 no login é ambíguo (E16 ou E27) e fica com o repositório de auth.
///
/// O interceptor só avisa; quem apaga o token é a sessão, e nada aqui toca
/// no banco ou na fila.
class AuthInterceptor extends Interceptor {
  AuthInterceptor({
    required this._readToken,
    required this._clock,
    required this._events,
  });

  static const headerName = 'Authorization';

  final TokenReader _readToken;
  final Clock _clock;
  final AuthEvents _events;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (ApiRoutes.authModeFor(options.path) != ApiAuthMode.bearer) {
      return handler.next(options);
    }
    final token = await _readToken();
    if (token == null || token.isExpiredAt(_clock())) {
      _events.emit(AuthFailure.sessionExpired);
      return handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.cancel,
          error: const ApiException(
            kind: ApiErrorKind.http,
            statusCode: 401,
            message: 'Sessão expirada. Entre novamente.',
          ),
        ),
      );
    }
    options.headers[headerName] = 'Bearer ${token.token}';
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (err.response?.statusCode == 401) {
      switch (ApiRoutes.authModeFor(err.requestOptions.path)) {
        case ApiAuthMode.bearer:
          _events.emit(AuthFailure.sessionExpired);
        case ApiAuthMode.apiKey:
          _events.emit(AuthFailure.invalidApiKey);
        case ApiAuthMode.login:
          break;
      }
    }
    handler.next(err);
  }
}
