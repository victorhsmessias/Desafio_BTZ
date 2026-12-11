import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/storage/auth_token_store.dart';
import 'package:pedidos_em_campo/core/storage/secure_storage.dart';

import '../../helpers/in_memory_store.dart';

void main() {
  late InMemoryStore storage;
  late AuthTokenStore store;

  setUp(() {
    storage = InMemoryStore();
    store = AuthTokenStore(storage);
  });

  group('StoredToken', () {
    final expiresAt = DateTime.utc(2026, 12, 11, 18);
    final token = StoredToken(token: 'segredo-123', expiresAt: expiresAt);

    test('é válido até 1 minuto antes do vencimento', () {
      expect(
        token.isExpiredAt(expiresAt.subtract(const Duration(minutes: 2))),
        isFalse,
      );
      expect(
        token.isExpiredAt(expiresAt.subtract(const Duration(minutes: 1))),
        isTrue,
      );
      expect(
        token.isExpiredAt(expiresAt.add(const Duration(hours: 1))),
        isTrue,
      );
    });

    test('toString não expõe o token', () {
      expect(token.toString(), isNot(contains('segredo-123')));
      expect(token.toString(), contains('***'));
    });
  });

  group('AuthTokenStore', () {
    test('salva e lê de volta token e expires_at', () async {
      final expiresAt = DateTime.utc(2026, 12, 11, 18, 30);

      await store.saveToken(StoredToken(token: '12|abc', expiresAt: expiresAt));
      final read = await store.readToken();

      expect(read?.token, '12|abc');
      expect(read?.expiresAt, expiresAt);
      expect(
        storage.values[StorageKeys.authExpiresAt],
        '2026-12-11T18:30:00.000Z',
      );
    });

    test(
      'expires_at com fuso (-03:00) é guardado em UTC sem mudar o instante',
      () async {
        final expiresAt = DateTime.parse('2026-12-03T20:30:00-03:00');

        await store.saveToken(StoredToken(token: 'tok', expiresAt: expiresAt));
        final read = await store.readToken();

        expect(read?.expiresAt.isAtSameMomentAs(expiresAt), isTrue);
        expect(read?.expiresAt, DateTime.utc(2026, 12, 3, 23, 30));
      },
    );

    test('sem nada guardado devolve null', () async {
      expect(await store.readToken(), isNull);
    });

    test(
      'token sem expires_at, expires_at inválido ou token vazio devolve null',
      () async {
        storage.values[StorageKeys.authToken] = 'tok';
        expect(await store.readToken(), isNull);

        storage.values[StorageKeys.authExpiresAt] = 'não é data';
        expect(await store.readToken(), isNull);

        storage.values[StorageKeys.authExpiresAt] = '2026-12-11T18:00:00Z';
        storage.values[StorageKeys.authToken] = '';
        expect(await store.readToken(), isNull);
      },
    );

    test(
      'clearToken apaga só token e expires_at; usuário e e-mail ficam',
      () async {
        await store.saveToken(
          StoredToken(token: 'tok', expiresAt: DateTime.utc(2026, 12, 11, 18)),
        );
        await store.saveUserJson('{"uuid":"u-1"}');
        await store.saveRememberedEmail('bia@teste.com');
        storage.values[StorageKeys.apiKey] = 'chave';

        await store.clearToken();

        expect(await store.readToken(), isNull);
        expect(storage.values.containsKey(StorageKeys.authToken), isFalse);
        expect(storage.values.containsKey(StorageKeys.authExpiresAt), isFalse);
        expect(await store.readUserJson(), '{"uuid":"u-1"}');
        expect(await store.readRememberedEmail(), 'bia@teste.com');
        expect(storage.values[StorageKeys.apiKey], 'chave');
      },
    );

    test('clearUser apaga só o usuário', () async {
      await store.saveToken(
        StoredToken(token: 'tok', expiresAt: DateTime.utc(2026, 12, 11, 18)),
      );
      await store.saveUserJson('{"uuid":"u-1"}');

      await store.clearUser();

      expect(await store.readUserJson(), isNull);
      expect((await store.readToken())?.token, 'tok');
    });

    test('e-mail lembrado: salva, e vazio ou null apaga', () async {
      await store.saveRememberedEmail('bia@teste.com');
      expect(await store.readRememberedEmail(), 'bia@teste.com');

      await store.saveRememberedEmail('');
      expect(await store.readRememberedEmail(), isNull);

      await store.saveRememberedEmail('bia@teste.com');
      await store.saveRememberedEmail(null);
      expect(await store.readRememberedEmail(), isNull);
    });

    test('provider usa o secure storage sobrescrito', () async {
      final c = ProviderContainer(
        overrides: [secureStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(c.dispose);

      await c.read(authTokenStoreProvider).saveUserJson('{}');

      expect(storage.values[StorageKeys.authUser], '{}');
    });
  });
}
