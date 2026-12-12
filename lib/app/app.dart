import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/sync/connectivity.dart';
import '../core/sync/sync_notifier.dart';
import '../features/auth/presentation/api_key_problem_notifier.dart';
import 'router.dart';
import 'theme/app_theme.dart';

class App extends ConsumerStatefulWidget {
  const App({super.key});

  static const locale = Locale('pt', 'BR');

  @override
  ConsumerState<App> createState() => _AppState();
}

class _AppState extends ConsumerState<App> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _resumed);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _resumed() async {
    await ref.read(onlineProvider.notifier).refresh();
    if (mounted) await ref.read(syncProvider.notifier).syncNow();
  }

  @override
  Widget build(BuildContext context) {
    // Sem estes listens, o aviso de chave e a sincronização só viveriam nas
    // telas que os observam.
    ref.listen(apiKeyProblemProvider, (_, _) {});
    ref.listen(syncProvider, (_, _) {});
    return MaterialApp.router(
      title: 'Pedidos em Campo',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.light,
      locale: App.locale,
      supportedLocales: const [App.locale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
