import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/presentation/api_key_problem_notifier.dart';
import 'router.dart';
import 'theme/app_theme.dart';

class App extends ConsumerWidget {
  const App({super.key});

  static const locale = Locale('pt', 'BR');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Mantém o aviso de chave vivo desde a abertura, para não perder um E16
    // emitido antes de alguma tela observá-lo.
    ref.listen(apiKeyProblemProvider, (_, _) {});
    return MaterialApp.router(
      title: 'Pedidos em Campo',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      // As telas foram desenhadas no tema claro; o escuro é prévia.
      themeMode: ThemeMode.light,
      locale: locale,
      supportedLocales: const [locale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
