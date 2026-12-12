import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';

void main() {
  final request = RequestOptions(path: '/orders');

  DioException badResponse(int status, Object? data) => DioException(
    requestOptions: request,
    type: DioExceptionType.badResponse,
    response: Response<dynamic>(
      requestOptions: request,
      statusCode: status,
      data: data,
    ),
  );

  test('422 traz a mensagem e os erros por campo', () {
    final error = ApiException.fromDioException(
      badResponse(422, {
        'status': 422,
        'message': 'Os dados informados são inválidos.',
        'errors': {
          'items.0.quantity': ['A quantidade deve ser no máximo 9999.'],
          'customer_uuid': ['Cliente inválido.'],
        },
      }),
    );

    expect(error.kind, ApiErrorKind.http);
    expect(error.statusCode, 422);
    expect(error.isValidation, isTrue);
    expect(error.message, 'Os dados informados são inválidos.');
    expect(error.fieldErrors['items.0.quantity'], [
      'A quantidade deve ser no máximo 9999.',
    ]);
    expect(error.fieldErrors, hasLength(2));
    expect(error.isRetryable, isFalse);
  });

  test('409 e 401 sem errors', () {
    final conflict = ApiException.fromDioException(
      badResponse(409, {
        'status': 409,
        'message': 'Versão desatualizada.',
        'errors': null,
      }),
    );
    expect(conflict.isConflict, isTrue);
    expect(conflict.fieldErrors, isEmpty);

    final unauthorized = ApiException.fromDioException(
      badResponse(401, {'status': 401}),
    );
    expect(unauthorized.isUnauthorized, isTrue);
    expect(unauthorized.message, isNull);
  });

  test('5xx e 429 são temporários', () {
    expect(
      ApiException.fromDioException(badResponse(503, 'Service Unavailable'))
          .isRetryable,
      isTrue,
    );
    expect(
      ApiException.fromDioException(badResponse(429, {'status': 429}))
          .isRetryable,
      isTrue,
    );
  });

  test('timeout e falta de conexão', () {
    final timeout = ApiException.fromDioException(
      DioException(
        requestOptions: request,
        type: DioExceptionType.receiveTimeout,
      ),
    );
    expect(timeout.kind, ApiErrorKind.timeout);
    expect(timeout.isRetryable, isTrue);

    final offline = ApiException.fromDioException(
      DioException(
        requestOptions: request,
        type: DioExceptionType.connectionError,
      ),
    );
    expect(offline.kind, ApiErrorKind.network);
    expect(offline.isRetryable, isTrue);
    expect(offline.statusCode, isNull);
  });

  test(
    'corpo que não é objeto vira erro http sem mensagem nem erros por campo',
    () {
      for (final body in <Object?>[
        '<html>Bad Gateway</html>',
        null,
        <dynamic>['x'],
      ]) {
        final error = ApiException.fromDioException(badResponse(502, body));
        expect(error.kind, ApiErrorKind.http, reason: '$body');
        expect(error.statusCode, 502);
        expect(error.message, isNull);
        expect(error.fieldErrors, isEmpty);
        expect(error.isServerError, isTrue);
      }
    },
  );

  test('errors com string simples vira lista de uma mensagem; outros tipos são ignorados', () {
    final error = ApiException.fromResponse(
      statusCode: 422,
      data: {
        'message': 'Os dados informados são inválidos.',
        'errors': {
          'notes': 'A observação deve ter no máximo 1000 caracteres.',
          'items': <dynamic>[],
          'version': 3,
          'items.0.quantity': [1, 'inválida'],
        },
      },
    );

    expect(error.fieldErrors, {
      'notes': ['A observação deve ter no máximo 1000 caracteres.'],
      'items.0.quantity': ['1', 'inválida'],
    });
  });

  test('errors como lista (fora do formato) não gera erros por campo', () {
    final error = ApiException.fromResponse(
      statusCode: 422,
      data: {
        'message': 'Inválido.',
        'errors': ['algo'],
      },
    );

    expect(error.fieldErrors, isEmpty);
    expect(error.message, 'Inválido.');
  });

  test('os erros por campo não podem ser alterados', () {
    final error = ApiException.fromResponse(
      statusCode: 422,
      data: {
        'errors': {
          'customer_uuid': ['Cliente inválido.'],
        },
      },
    );

    expect(() => error.fieldErrors['x'] = ['y'], throwsUnsupportedError);
  });

  test('mensagem vazia ou não textual vira null', () {
    expect(
      ApiException.fromResponse(statusCode: 409, data: {'message': ''}).message,
      isNull,
    );
    expect(
      ApiException.fromResponse(statusCode: 409, data: {'message': 42}).message,
      isNull,
    );
  });

  test('flags por status HTTP', () {
    ApiException withStatus(int status) =>
        ApiException.fromResponse(statusCode: status);

    expect(withStatus(403).isForbidden, isTrue);
    expect(withStatus(404).isNotFound, isTrue);
    expect(withStatus(409).isRetryable, isFalse);
    expect(withStatus(401).isRetryable, isFalse);
    expect(withStatus(403).isRetryable, isFalse);
    expect(withStatus(404).isRetryable, isFalse);
    expect(withStatus(499).isServerError, isFalse);
    expect(withStatus(500).isServerError, isTrue);
    expect(withStatus(500).isRetryable, isTrue);
  });

  test('todos os tipos de timeout viram timeout', () {
    for (final type in [
      DioExceptionType.connectionTimeout,
      DioExceptionType.sendTimeout,
      DioExceptionType.receiveTimeout,
      DioExceptionType.transformTimeout,
    ]) {
      final error = ApiException.fromDioException(
        DioException(requestOptions: request, type: type),
      );
      expect(error.kind, ApiErrorKind.timeout, reason: '$type');
      expect(error.isRetryable, isTrue);
    }
  });

  test('certificado inválido e erro desconhecido viram unknown e não são temporários', () {
    for (final type in [
      DioExceptionType.badCertificate,
      DioExceptionType.unknown,
    ]) {
      final error = ApiException.fromDioException(
        DioException(requestOptions: request, type: type, message: 'falhou'),
      );
      expect(error.kind, ApiErrorKind.unknown, reason: '$type');
      expect(error.message, 'falhou');
      expect(error.statusCode, isNull);
      expect(error.isRetryable, isFalse);
    }
  });

  test('conexão que cai no meio (o Dio não reconhece) é falha de rede', () {
    for (final cause in const [
      SocketException('Connection reset by peer'),
      HttpException('Software caused connection abort'),
      HandshakeException('Connection terminated during handshake'),
    ]) {
      final error = ApiException.fromDioException(
        DioException(requestOptions: request, error: cause),
      );
      expect(error.kind, ApiErrorKind.network, reason: '$cause');
      expect(error.isRetryable, isTrue);
    }
  });

  test('badResponse sem response vira http sem status', () {
    final error = ApiException.fromDioException(
      DioException(requestOptions: request, type: DioExceptionType.badResponse),
    );

    expect(error.kind, ApiErrorKind.http);
    expect(error.statusCode, isNull);
    expect(error.isRetryable, isFalse);
  });

  test('toString resume tipo, status e mensagem', () {
    final error = ApiException.fromResponse(
      statusCode: 409,
      data: {'message': 'Versão desatualizada.'},
    );

    expect(
      error.toString(),
      'ApiException(http, status: 409, message: Versão desatualizada.)',
    );
  });

  test('rejeição do próprio app (ApiException em error.error) é devolvida como está', () {
    const cause = ApiException(
      kind: ApiErrorKind.http,
      statusCode: 401,
      message: 'Sessão expirada.',
    );

    for (final type in [
      DioExceptionType.unknown,
      DioExceptionType.cancel,
      DioExceptionType.badResponse,
    ]) {
      final error = ApiException.fromDioException(
        DioException(requestOptions: request, type: type, error: cause),
      );
      expect(identical(error, cause), isTrue, reason: '$type');
    }
  });

  test('error.error que não é ApiException segue a regra pelo tipo', () {
    final error = ApiException.fromDioException(
      DioException(
        requestOptions: request,
        type: DioExceptionType.connectionError,
        error: StateError('socket'),
      ),
    );

    expect(error.kind, ApiErrorKind.network);
  });

  test('cancelamento não é temporário', () {
    final cancelled = ApiException.fromDioException(
      DioException(requestOptions: request, type: DioExceptionType.cancel),
    );
    expect(cancelled.kind, ApiErrorKind.cancelled);
    expect(cancelled.isRetryable, isFalse);
  });
}
