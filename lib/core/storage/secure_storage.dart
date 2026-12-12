import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class KeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

abstract final class StorageKeys {
  static const apiKey = 'api_key';
  static const authToken = 'auth_token';
  static const authExpiresAt = 'auth_expires_at';
  static const authUser = 'auth_user';
  static const rememberedEmail = 'remembered_email';

  static String lastRefreshAt(String userUuid) => 'last_refresh_at_$userUuid';
}

class SecureKeyValueStore implements KeyValueStore {
  const SecureKeyValueStore([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

final secureStorageProvider = Provider<KeyValueStore>(
  (ref) => const SecureKeyValueStore(),
);
