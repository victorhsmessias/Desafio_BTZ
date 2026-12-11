import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/app/app.dart';
import 'package:pedidos_em_campo/core/network/api_config.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester, ApiConfig config) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiConfigProvider.overrideWithValue(config)],
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('abre na tela provisória com o tema aplicado', (tester) async {
    await pumpApp(
      tester,
      const ApiConfig(baseUrl: 'https://api.test/api/v1', apiKey: 'chave'),
    );

    expect(find.text('Pedidos em Campo'), findsOneWidget);
    expect(find.text('API configurada.'), findsOneWidget);
    expect(find.text('Rascunho'), findsOneWidget);
    expect(find.text('Pendente'), findsOneWidget);
    // A chave nunca aparece na tela.
    expect(find.textContaining('chave'), findsNothing);
  });

  testWidgets('avisa quando o .env não foi informado', (tester) async {
    await pumpApp(tester, const ApiConfig(baseUrl: '', apiKey: ''));

    expect(find.textContaining('API_BASE_URL ou API_KEY ausente'), findsOneWidget);
  });
}
