import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/app/app.dart';
import 'package:pedidos_em_campo/core/network/api_config.dart';
import 'package:pedidos_em_campo/core/network/auth_events.dart';
import 'package:pedidos_em_campo/core/storage/secure_storage.dart';
import 'package:pedidos_em_campo/core/utils/clock.dart';
import 'package:pedidos_em_campo/features/auth/data/auth_api.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';

import 'helpers/in_memory_store.dart';

class _MockAuthApi extends Mock implements AuthApi {}

const _userJson =
    '{"uuid":"u-1","name":"Bia Vendedora","email":"bia@teste.com","type":"seller"}';

void main() {
  final now = DateTime.utc(2026, 12, 11, 12);
  late _MockAuthApi api;
  late InMemoryStore storage;

  setUp(() {
    api = _MockAuthApi();
    storage = InMemoryStore();
    when(() => api.me()).thenAnswer(
      (_) async => const AuthUser(
        uuid: 'u-1',
        name: 'Bia Vendedora',
        email: 'bia@teste.com',
        role: UserRole.seller,
      ),
    );
    when(() => api.logout()).thenAnswer((_) async {});
  });

  Future<ProviderContainer> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiConfigProvider.overrideWithValue(
            const ApiConfig(baseUrl: 'https://api.test/api/v1', apiKey: 'chave'),
          ),
          secureStorageProvider.overrideWithValue(storage),
          authApiProvider.overrideWithValue(api),
          clockProvider.overrideWithValue(() => now),
        ],
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(App)));
  }

  void saveSession() {
    storage.values[StorageKeys.authToken] = 'tok';
    storage.values[StorageKeys.authExpiresAt] =
        now.add(const Duration(hours: 3)).toIso8601String();
    storage.values[StorageKeys.authUser] = _userJson;
  }

  testWidgets('sem sessão abre no login', (tester) async {
    await pumpApp(tester);

    expect(find.text('Acesse com o e-mail e a senha da sua conta.'), findsOneWidget);
  });

  testWidgets('com sessão abre na home com o nome do usuário', (tester) async {
    saveSession();
    await pumpApp(tester);

    expect(find.text('Olá, Bia'), findsOneWidget);
    expect(find.textContaining('Vendedor'), findsOneWidget);
  });

  testWidgets('entrar com "lembrar", sair e o e-mail continua preenchido', (
    tester,
  ) async {
    when(
      () => api.login(email: 'bia@teste.com', password: 'senha123'),
    ).thenAnswer(
      (_) async => LoginResponse(
        accessToken: 'tok',
        expiresAt: now.add(const Duration(hours: 6)),
        user: const AuthUser(
          uuid: 'u-1',
          name: 'Bia Vendedora',
          email: 'bia@teste.com',
          role: UserRole.seller,
        ),
      ),
    );
    await pumpApp(tester);
    final fields = find.byType(TextFormField);

    await tester.enterText(fields.at(0), 'bia@teste.com');
    await tester.enterText(fields.at(1), 'senha123');
    await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
    await tester.pumpAndSettle();
    expect(find.text('Olá, Bia'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Sair'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextFormField, 'bia@teste.com'), findsOneWidget);
  });

  testWidgets('Sair volta ao login', (tester) async {
    saveSession();
    await pumpApp(tester);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Sair'));
    await tester.pumpAndSettle();

    expect(find.text('Acesse com o e-mail e a senha da sua conta.'), findsOneWidget);
    expect(find.text('Sessão expirada'), findsNothing);
  });

  testWidgets('401 E29 leva ao login com aviso de sessão expirada', (tester) async {
    saveSession();
    final container = await pumpApp(tester);

    container.read(authEventsProvider).emit(AuthFailure.sessionExpired);
    await tester.pumpAndSettle();

    expect(find.text('Sessão expirada'), findsOneWidget);
    expect(storage.values.containsKey(StorageKeys.authToken), isFalse);
    expect(storage.values[StorageKeys.authUser], _userJson);
  });

  testWidgets('401 E16 mostra o aviso de chave na home', (tester) async {
    saveSession();
    final container = await pumpApp(tester);

    container.read(authEventsProvider).emit(AuthFailure.invalidApiKey);
    await tester.pumpAndSettle();

    expect(find.text('Chave da API inválida ou vencida'), findsOneWidget);
  });
}
