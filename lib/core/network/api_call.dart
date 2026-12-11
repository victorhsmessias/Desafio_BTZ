import 'package:dio/dio.dart';

import 'api_exception.dart';

/// Executa [request] e converte as falhas em [ApiException].
///
/// Erros do Dio viram a categoria certa (rede, timeout, HTTP); erros de
/// formato da resposta (campo ausente, tipo errado) viram
/// [ApiErrorKind.unknown]. Assim, quem chama trata um só tipo de erro.
Future<T> guardApiCall<T>(Future<T> Function() request) async {
  try {
    return await request();
  } on DioException catch (error) {
    throw ApiException.fromDioException(error);
  } on FormatException catch (error) {
    throw ApiException(kind: ApiErrorKind.unknown, message: error.message);
  } on TypeError catch (error) {
    throw ApiException(kind: ApiErrorKind.unknown, message: '$error');
  }
}
