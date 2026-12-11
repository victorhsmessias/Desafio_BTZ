import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'secure_storage.dart';

/// Token de acesso guardado e o horário em que vence (6 h, sem renovação).
@immutable
class StoredToken {
  const StoredToken({required this.token, required this.expiresAt});

  final String token;
  final DateTime expiresAt;

  /// Folga para não mandar um token que vence durante a requisição.
  static const expirySkew = Duration(minutes: 1);

  bool isExpiredAt(DateTime now) =>
      !now.isBefore(expiresAt.subtract(expirySkew));

  @override
  String toString() => 'StoredToken(***, expiresAt: $expiresAt)';
}

/// Sessão no secure storage: token, `expires_at`, usuário (JSON) e o e-mail
/// lembrado na tela de login.
///
/// [clearToken] apaga só o token: usuário, banco e fila continuam.
class AuthTokenStore {
  AuthTokenStore(this._storage);

  final KeyValueStore _storage;

  Future<StoredToken?> readToken() async {
    final token = await _storage.read(StorageKeys.authToken);
    final expiresAt = DateTime.tryParse(
      await _storage.read(StorageKeys.authExpiresAt) ?? '',
    );
    if (token == null || token.isEmpty || expiresAt == null) return null;
    return StoredToken(token: token, expiresAt: expiresAt);
  }

  Future<void> saveToken(StoredToken token) async {
    await _storage.write(StorageKeys.authToken, token.token);
    await _storage.write(
      StorageKeys.authExpiresAt,
      token.expiresAt.toUtc().toIso8601String(),
    );
  }

  Future<void> clearToken() async {
    await _storage.delete(StorageKeys.authToken);
    await _storage.delete(StorageKeys.authExpiresAt);
  }

  Future<String?> readUserJson() => _storage.read(StorageKeys.authUser);

  Future<void> saveUserJson(String json) =>
      _storage.write(StorageKeys.authUser, json);

  /// Só no "Sair": o usuário escolheu encerrar a sessão.
  Future<void> clearUser() => _storage.delete(StorageKeys.authUser);

  Future<String?> readRememberedEmail() =>
      _storage.read(StorageKeys.rememberedEmail);

  Future<void> saveRememberedEmail(String? email) async {
    if (email == null || email.isEmpty) {
      await _storage.delete(StorageKeys.rememberedEmail);
    } else {
      await _storage.write(StorageKeys.rememberedEmail, email);
    }
  }
}

final authTokenStoreProvider = Provider<AuthTokenStore>(
  (ref) => AuthTokenStore(ref.watch(secureStorageProvider)),
);
