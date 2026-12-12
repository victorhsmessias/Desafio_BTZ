import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/secure_storage.dart';

class LastRefreshStore {
  LastRefreshStore(this._store);

  final KeyValueStore _store;

  Future<DateTime?> read(String userUuid) async {
    final raw = await _store.read(StorageKeys.lastRefreshAt(userUuid));
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> save(String userUuid, DateTime value) => _store.write(
    StorageKeys.lastRefreshAt(userUuid),
    value.toUtc().toIso8601String(),
  );
}

final lastRefreshStoreProvider = Provider<LastRefreshStore>(
  (ref) => LastRefreshStore(ref.watch(secureStorageProvider)),
);
