import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/network/api_config.dart';
import 'package:pedidos_em_campo/core/storage/api_key_store.dart';
import 'package:pedidos_em_campo/core/storage/secure_storage.dart';

import '../../helpers/in_memory_store.dart';

void main() {
  test('no primeiro uso copia a chave do .env para o secure storage', () async {
    final storage = InMemoryStore();
    final store = ApiKeyStore(storage: storage, envApiKey: '  chave-env  ');

    expect(await store.read(), 'chave-env');
    expect(storage.values[StorageKeys.apiKey], 'chave-env');
  });

  test('depois da cópia lê do storage, sem gravar de novo', () async {
    final storage = _CountingStore({StorageKeys.apiKey: 'chave-env'});
    final store = ApiKeyStore(storage: storage, envApiKey: 'chave-env');

    expect(await store.read(), 'chave-env');
    expect(await store.read(), 'chave-env');
    expect(storage.writes, 0);
    expect(storage.reads, 1, reason: 'a chave fica em cache na memória');
  });

  test('substitui a chave guardada quando o .env traz outra', () async {
    final storage = InMemoryStore({StorageKeys.apiKey: 'chave-vencida'});
    final store = ApiKeyStore(storage: storage, envApiKey: 'chave-nova');

    expect(await store.read(), 'chave-nova');
    expect(storage.values[StorageKeys.apiKey], 'chave-nova');
  });

  test('sem chave no .env usa a guardada', () async {
    final storage = InMemoryStore({StorageKeys.apiKey: 'chave-guardada'});
    final store = ApiKeyStore(storage: storage, envApiKey: '');

    expect(await store.read(), 'chave-guardada');
  });

  test('sem chave no .env nem guardada devolve null', () async {
    final store = ApiKeyStore(storage: InMemoryStore(), envApiKey: ' ');

    expect(await store.read(), isNull);
  });

  test('apiKeyReaderProvider lê pelo secure storage', () async {
    final storage = InMemoryStore();
    final container = ProviderContainer(
      overrides: [
        apiConfigProvider.overrideWithValue(
          const ApiConfig(baseUrl: 'https://api.test', apiKey: 'chave-env'),
        ),
        secureStorageProvider.overrideWithValue(storage),
      ],
    );
    addTearDown(container.dispose);

    expect(await container.read(apiKeyReaderProvider)(), 'chave-env');
    expect(storage.values[StorageKeys.apiKey], 'chave-env');
  });
}

class _CountingStore extends InMemoryStore {
  _CountingStore(super.initial);

  int reads = 0;
  int writes = 0;

  @override
  Future<String?> read(String key) {
    reads++;
    return super.read(key);
  }

  @override
  Future<void> write(String key, String value) {
    writes++;
    return super.write(key, value);
  }
}
