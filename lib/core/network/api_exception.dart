import 'package:dio/dio.dart';

/// Categoria da falha, para a UI e o `SyncEngine` decidirem o que fazer.
enum ApiErrorKind {
  /// Sem conexão ou servidor inalcançável.
  network,

  /// Tempo esgotado ao conectar, enviar ou receber.
  timeout,

  /// A API respondeu com status de erro (ver [ApiException.statusCode]).
  http,

  /// Requisição cancelada pelo app.
  cancelled,

  /// Qualquer outra falha (resposta inesperada, erro de parse...).
  unknown,
}

/// Erro da API no formato `{status, message, errors}`.
///
/// O código interno (E16, E29, E35...) não vem no corpo da resposta; quem
/// precisa distingui-lo usa o status HTTP e a rota chamada.
class ApiException implements Exception {
  const ApiException({
    required this.kind,
    this.statusCode,
    this.message,
    this.fieldErrors = const {},
  });

  factory ApiException.fromDioException(DioException error) {
    // Rejeição feita pelo próprio app (ex.: token vencido antes da rede).
    final cause = error.error;
    if (cause is ApiException) return cause;
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const ApiException(kind: ApiErrorKind.timeout);
      case DioExceptionType.connectionError:
        return const ApiException(kind: ApiErrorKind.network);
      case DioExceptionType.cancel:
        return const ApiException(kind: ApiErrorKind.cancelled);
      case DioExceptionType.badResponse:
        final response = error.response;
        return ApiException.fromResponse(
          statusCode: response?.statusCode,
          data: response?.data,
        );
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return ApiException(kind: ApiErrorKind.unknown, message: error.message);
    }
  }

  /// Lê o corpo de erro da API (`ApiError` / `ApiValidationError`).
  factory ApiException.fromResponse({int? statusCode, Object? data}) {
    String? message;
    var fieldErrors = const <String, List<String>>{};
    if (data is Map) {
      final rawMessage = data['message'];
      if (rawMessage is String && rawMessage.isNotEmpty) message = rawMessage;
      fieldErrors = _parseFieldErrors(data['errors']);
    }
    return ApiException(
      kind: ApiErrorKind.http,
      statusCode: statusCode,
      message: message,
      fieldErrors: fieldErrors,
    );
  }

  final ApiErrorKind kind;
  final int? statusCode;

  /// Mensagem da API (já em pt-BR), quando houver.
  final String? message;

  /// Erros por campo do 422 (`{"items.0.quantity": ["..."]}`).
  final Map<String, List<String>> fieldErrors;

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isNotFound => statusCode == 404;
  bool get isConflict => statusCode == 409;
  bool get isValidation => statusCode == 422;
  bool get isRateLimited => statusCode == 429;
  bool get isServerError => statusCode != null && statusCode! >= 500;

  /// Falhas temporárias: vale tentar de novo com backoff.
  bool get isRetryable =>
      kind == ApiErrorKind.network ||
      kind == ApiErrorKind.timeout ||
      isRateLimited ||
      isServerError;

  static Map<String, List<String>> _parseFieldErrors(Object? raw) {
    if (raw is! Map) return const {};
    final result = <String, List<String>>{};
    raw.forEach((key, value) {
      final messages = switch (value) {
        List<dynamic> list => list.map((e) => '$e').toList(growable: false),
        String s => [s],
        _ => const <String>[],
      };
      if (messages.isNotEmpty) result['$key'] = messages;
    });
    return Map.unmodifiable(result);
  }

  @override
  String toString() =>
      'ApiException(${kind.name}, status: $statusCode, message: $message)';
}
