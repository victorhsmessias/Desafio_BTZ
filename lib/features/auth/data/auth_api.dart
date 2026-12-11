import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/api_routes.dart';
import '../../../core/network/dio_provider.dart';
import '../domain/auth_user.dart';
import 'models/auth_user_dto.dart';

/// Resposta do login (`UserTokenResource`).
@immutable
class LoginResponse {
  const LoginResponse({
    required this.accessToken,
    required this.expiresAt,
    required this.user,
  });

  final String accessToken;
  final DateTime expiresAt;
  final AuthUser user;
}

/// Chamadas de autenticação. Erros saem sempre como [ApiException].
class AuthApi {
  AuthApi(this._dio);

  final Dio _dio;

  Future<LoginResponse> login({
    required String email,
    required String password,
  }) => _call(() async {
    final response = await _dio.post<Object?>(
      ApiRoutes.login,
      data: {'email': email, 'password': password},
    );
    final data = ApiEnvelope.dataObject(response.data);
    return LoginResponse(
      accessToken: data['access_token'] as String,
      expiresAt: DateTime.parse(data['expires_at'] as String),
      user: AuthUserDto.fromJson(data['user'] as Map<String, dynamic>),
    );
  });

  Future<AuthUser> me() => _call(() async {
    final response = await _dio.get<Object?>(ApiRoutes.me);
    return AuthUserDto.fromJson(ApiEnvelope.dataObject(response.data));
  });

  Future<void> logout() => _call(() => _dio.post<Object?>(ApiRoutes.logout));

  /// `GET /candidate`: só a `X-Api-Key`. 401 aqui significa chave inválida.
  Future<void> checkApiKey() =>
      _call(() => _dio.get<Object?>(ApiRoutes.candidate));

  static Future<T> _call<T>(Future<T> Function() request) async {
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
}

final authApiProvider = Provider<AuthApi>(
  (ref) => AuthApi(ref.watch(dioProvider)),
);
