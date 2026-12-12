import 'dart:io' show IOException;

import 'package:dio/dio.dart';

enum ApiErrorKind { network, timeout, http, cancelled, unknown }

class ApiException implements Exception {
  const ApiException({
    required this.kind,
    this.statusCode,
    this.message,
    this.fieldErrors = const {},
  });

  factory ApiException.fromDioException(DioException error) {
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
      // O Dio devolve parte das quedas de conexão como `unknown`.
      case DioExceptionType.unknown when cause is IOException:
        return const ApiException(kind: ApiErrorKind.network);
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return ApiException(kind: ApiErrorKind.unknown, message: error.message);
    }
  }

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
  final String? message;
  final Map<String, List<String>> fieldErrors;

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isNotFound => statusCode == 404;
  bool get isConflict => statusCode == 409;
  bool get isValidation => statusCode == 422;
  bool get isRateLimited => statusCode == 429;
  bool get isServerError => statusCode != null && statusCode! >= 500;

  bool get isRetryable =>
      kind == ApiErrorKind.network ||
      kind == ApiErrorKind.timeout ||
      isRateLimited ||
      isServerError;

  bool get isRefusal =>
      !isRetryable && !isUnauthorized && kind != ApiErrorKind.cancelled;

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
