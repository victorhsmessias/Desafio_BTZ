import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/app/theme/app_theme.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/storage/api_key_store.dart';
import 'package:pedidos_em_campo/core/storage/secure_storage.dart';
import 'package:pedidos_em_campo/features/auth/data/auth_api.dart';
import 'package:pedidos_em_campo/features/auth/presentation/login_page.dart';

import '../../../helpers/in_memory_store.dart';

class _MockAuthApi extends Mock implements AuthApi {}

void main() {
  late _MockAuthApi api;
  late InMemoryStore storage;

  setUp(() {
    api = _MockAuthApi();
    storage = InMemoryStore();
  });

  Future<void> pumpLogin(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authApiProvider.overrideWithValue(api),
          secureStorageProvider.overrideWithValue(storage),
          apiKeyReaderProvider.overrideWithValue(() async => 'chave'),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const LoginPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.descendant(
    of: find
        .ancestor(of: find.text(label), matching: find.byType(Column))
        .first,
    matching: find.byType(TextFormField),
  );

  Future<void> fillAndSubmit(WidgetTester tester) async {
    await tester.enterText(field('E-mail'), 'bia@teste.com');
    await tester.enterText(field('Senha'), 'senha123');
    await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
  }

  void loginThrows(ApiException error) {
    when(
      () => api.login(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenThrow(error);
  }

  testWidgets('mostra a tela conforme o design', (tester) async {
    await pumpLogin(tester);

    expect(find.text('Pedidos em Campo'), findsOneWidget);
    expect(find.text('Força de vendas'), findsOneWidget);
    expect(find.text('Entrar'), findsNWidgets(2));
    expect(
      find.text('Acesse com o e-mail e a senha da sua conta.'),
      findsOneWidget,
    );
    expect(find.text('Lembrar meu e-mail'), findsOneWidget);
    expect(find.text('Esqueceu a senha?'), findsOneWidget);
    expect(find.text('Sessão expirada'), findsNothing);
  });

  testWidgets('valida os campos antes de chamar a API', (tester) async {
    await pumpLogin(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
    await tester.pump();

    expect(find.text('Informe o e-mail.'), findsOneWidget);
    expect(find.text('Informe a senha.'), findsOneWidget);

    await tester.enterText(field('E-mail'), 'bia@');
    await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
    await tester.pump();

    expect(find.text('E-mail inválido.'), findsOneWidget);
    verifyNever(
      () => api.login(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    );
  });

  testWidgets('mostra carregando e bloqueia o botão durante o envio', (
    tester,
  ) async {
    final pending = Completer<LoginResponse>();
    when(
      () => api.login(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) => pending.future);
    await pumpLogin(tester);

    await fillAndSubmit(tester);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);

    pending.completeError(
      const ApiException(kind: ApiErrorKind.http, statusCode: 429),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('credenciais inválidas mostram o erro', (tester) async {
    loginThrows(const ApiException(kind: ApiErrorKind.http, statusCode: 401));
    when(() => api.checkApiKey()).thenAnswer((_) async {});
    await pumpLogin(tester);

    await fillAndSubmit(tester);
    await tester.pumpAndSettle();

    expect(find.text('E-mail ou senha incorretos.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.enterText(field('Senha'), 'outra123');
    await tester.pump();
    expect(find.text('E-mail ou senha incorretos.'), findsNothing);
  });

  testWidgets('429 pede para aguardar', (tester) async {
    loginThrows(const ApiException(kind: ApiErrorKind.http, statusCode: 429));
    await pumpLogin(tester);

    await fillAndSubmit(tester);
    await tester.pumpAndSettle();

    expect(
      find.text('Muitas tentativas. Aguarde um minuto e tente de novo.'),
      findsOneWidget,
    );
  });

  testWidgets('422 mostra o erro no campo', (tester) async {
    loginThrows(
      const ApiException(
        kind: ApiErrorKind.http,
        statusCode: 422,
        message: 'Validação falhou',
        fieldErrors: {
          'email': ['O e-mail deve ser válido.'],
        },
      ),
    );
    await pumpLogin(tester);

    await fillAndSubmit(tester);
    await tester.pumpAndSettle();

    expect(find.text('O e-mail deve ser válido.'), findsOneWidget);
  });

  testWidgets('chave inválida (E16) mostra o aviso da chave', (tester) async {
    const unauthorized = ApiException(kind: ApiErrorKind.http, statusCode: 401);
    loginThrows(unauthorized);
    when(() => api.checkApiKey()).thenThrow(unauthorized);
    await pumpLogin(tester);

    await fillAndSubmit(tester);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Chave da API inválida ou vencida'),
      findsOneWidget,
    );
  });

  testWidgets('sessão expirada mostra que os pedidos seguem salvos', (
    tester,
  ) async {
    storage.values[StorageKeys.authUser] =
        '{"uuid":"u-1","name":"Bia","email":"bia@teste.com","type":"seller"}';
    await pumpLogin(tester);

    expect(find.text('Sessão expirada'), findsOneWidget);
    expect(
      find.text(
        'Entre novamente. Seus pedidos pendentes seguem salvos neste aparelho.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('preenche o e-mail lembrado', (tester) async {
    storage.values[StorageKeys.rememberedEmail] = 'bia@teste.com';
    await pumpLogin(tester);

    expect(find.text('bia@teste.com'), findsOneWidget);
  });

  testWidgets('mostrar/ocultar senha', (tester) async {
    await pumpLogin(tester);
    EditableText password() => tester.widget<EditableText>(
      find.descendant(of: field('Senha'), matching: find.byType(EditableText)),
    );

    expect(password().obscureText, isTrue);
    await tester.tap(find.byTooltip('Mostrar senha'));
    await tester.pump();
    expect(password().obscureText, isFalse);
  });

  testWidgets('"Esqueceu a senha?" orienta a falar com o administrador', (
    tester,
  ) async {
    await pumpLogin(tester);

    await tester.tap(find.text('Esqueceu a senha?'));
    await tester.pumpAndSettle();

    expect(find.textContaining('administrador'), findsOneWidget);
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    expect(find.textContaining('administrador'), findsNothing);
  });

  for (final (state, email, password) in [
    ('vazios', '', ''),
    ('preenchidos', 'bia@teste.com', 'senha123'),
  ]) {
    testWidgets('campos $state: o rótulo fica no próprio nó do campo de '
        'texto', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpLogin(tester);
      await tester.enterText(field('E-mail'), email);
      await tester.enterText(field('Senha'), password);
      await tester.pump();

      final fields = find.semantics.byFlag(SemanticsFlag.isTextField);
      expect(fields.evaluate().map((node) => node.label.split('\n').first), [
        'E-mail',
        'Senha',
      ]);
      expect(fields.evaluate().first.value, email);
      for (final label in ['E-mail', 'Senha']) {
        expect(
          find.semantics.byPredicate(
            (node) => node.label.split('\n').contains(label),
          ),
          findsOne,
        );
      }
      semantics.dispose();
    });
  }
}
