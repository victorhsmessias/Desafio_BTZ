import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/storage/api_key_store.dart';
import '../../../core/storage/auth_token_store.dart';
import '../../../core/utils/clock.dart';
import '../domain/auth_session.dart';
import '../domain/auth_user.dart';
import '../domain/login_failure.dart';
import 'auth_api.dart';
import 'models/auth_user_dto.dart';

/// Login, sessão guardada e logout.
///
/// Nunca toca no banco nem na fila: perder a sessão apaga só o token.
class AuthRepository {
  AuthRepository({
    required this._api,
    required this._store,
    required this._clock,
    required this._readApiKey,
  });

  final AuthApi _api;
  final AuthTokenStore _store;
  final Clock _clock;
  final ApiKeyReader _readApiKey;

  /// Faz o login e guarda token, `expires_at` e usuário.
  ///
  /// Lança [LoginFailure].
  Future<AuthSession> login({
    required String email,
    required String password,
    bool rememberEmail = false,
  }) async {
    final normalizedEmail = email.trim();
    final apiKey = await _readApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw const LoginFailure(LoginFailureKind.missingApiKey);
    }

    final LoginResponse response;
    try {
      response = await _api.login(email: normalizedEmail, password: password);
    } on ApiException catch (error) {
      throw await _loginFailureFrom(error);
    }

    await _store.saveToken(
      StoredToken(token: response.accessToken, expiresAt: response.expiresAt),
    );
    await _store.saveUserJson(jsonEncode(AuthUserDto.toJson(response.user)));
    await _store.saveRememberedEmail(rememberEmail ? normalizedEmail : null);
    return AuthSession(user: response.user, expiresAt: response.expiresAt);
  }

  /// Sessão guardada no aparelho, sem chamar a API (funciona offline).
  ///
  /// Token vencido pelo relógio é apagado e a sessão volta como expirada.
  Future<RestoredSession> restore() async {
    final user = await _readUser();
    final token = await _store.readToken();
    if (user == null) {
      if (token != null) await _store.clearToken();
      return const RestoredSession.none();
    }
    if (token == null) return const RestoredSession.expired();
    if (token.isExpiredAt(_clock())) {
      await _store.clearToken();
      return const RestoredSession.expired();
    }
    return RestoredSession.active(
      AuthSession(user: user, expiresAt: token.expiresAt),
    );
  }

  /// Confere a sessão com `GET /auth/me` e atualiza o usuário guardado.
  ///
  /// Devolve `null` se não deu para confirmar (offline, erro). O 401 (E29)
  /// já é avisado pelo interceptor; aqui ele só não atualiza nada.
  Future<AuthUser?> validateRemote() async {
    try {
      final user = await _api.me();
      await _store.saveUserJson(jsonEncode(AuthUserDto.toJson(user)));
      return user;
    } on ApiException {
      return null;
    }
  }

  /// Sai: avisa a API se der (ignora offline e 401) e apaga a sessão local.
  Future<void> logout() async {
    final token = await _store.readToken();
    if (token != null && !token.isExpiredAt(_clock())) {
      try {
        await _api.logout();
      } on ApiException {
        // Sem rede ou token já recusado: a sessão local sai do mesmo jeito.
      }
    }
    await _store.clearToken();
    await _store.clearUser();
  }

  /// Apaga só o token (401 E29 / token vencido). Usuário, banco e fila ficam.
  Future<void> clearToken() => _store.clearToken();

  Future<String?> rememberedEmail() => _store.readRememberedEmail();

  Future<AuthUser?> _readUser() async {
    final raw = await _store.readUserJson();
    if (raw == null || raw.isEmpty) return null;
    try {
      return AuthUserDto.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  Future<LoginFailure> _loginFailureFrom(ApiException error) async {
    if (error.isUnauthorized) {
      // 401 no login é E16 (chave) ou E27 (credenciais). A rota só de chave
      // desempata: se ela também recusa, o problema é a chave.
      try {
        await _api.checkApiKey();
      } on ApiException catch (probe) {
        if (probe.isUnauthorized) {
          return const LoginFailure(LoginFailureKind.invalidApiKey);
        }
      }
      return const LoginFailure(LoginFailureKind.invalidCredentials);
    }
    if (error.isValidation) {
      return LoginFailure(
        LoginFailureKind.validation,
        message: error.message,
        fieldErrors: error.fieldErrors,
      );
    }
    if (error.isRateLimited) {
      return const LoginFailure(LoginFailureKind.tooManyAttempts);
    }
    if (error.kind == ApiErrorKind.network ||
        error.kind == ApiErrorKind.timeout) {
      return const LoginFailure(LoginFailureKind.network);
    }
    return LoginFailure(LoginFailureKind.unknown, message: error.message);
  }
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(
    api: ref.watch(authApiProvider),
    store: ref.watch(authTokenStoreProvider),
    clock: ref.watch(clockProvider),
    readApiKey: ref.watch(apiKeyReaderProvider),
  ),
);
