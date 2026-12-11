import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/api_config.dart';
import 'secure_storage.dart';

/// Guarda a API key no secure storage.
///
/// A chave vem só do `.env` (`--dart-define-from-file`). No primeiro uso ela é
/// copiada para o secure storage e passa a ser lida de lá. Se o `.env` trouxer
/// outra chave (a anterior venceu), a guardada é substituída.
class ApiKeyStore {
  ApiKeyStore({required this._storage, required String envApiKey})
    : _envApiKey = envApiKey.trim();

  final KeyValueStore _storage;
  final String _envApiKey;

  String? _cached;
  Future<String?>? _loading;

  /// Chave atual, ou `null` se não há chave no `.env` nem guardada.
  Future<String?> read() async {
    if (_cached != null) return _cached;
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<String?> _load() async {
    final stored = (await _storage.read(StorageKeys.apiKey))?.trim();
    if (_envApiKey.isNotEmpty && stored != _envApiKey) {
      await _storage.write(StorageKeys.apiKey, _envApiKey);
      return _cached = _envApiKey;
    }
    if (stored == null || stored.isEmpty) return null;
    return _cached = stored;
  }
}

final apiKeyStoreProvider = Provider<ApiKeyStore>(
  (ref) => ApiKeyStore(
    storage: ref.watch(secureStorageProvider),
    envApiKey: ref.watch(apiConfigProvider).apiKey,
  ),
);

/// Fonte da API key usada pelo `ApiKeyInterceptor`: o secure storage.
final apiKeyReaderProvider = Provider<ApiKeyReader>(
  (ref) => ref.watch(apiKeyStoreProvider).read,
);
