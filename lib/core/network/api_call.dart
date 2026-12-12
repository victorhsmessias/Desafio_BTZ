import 'package:dio/dio.dart';

import 'api_exception.dart';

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
