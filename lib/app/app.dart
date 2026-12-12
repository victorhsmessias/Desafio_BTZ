import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/sync/connectivity.dart';
import '../core/sync/sync_notices.dart';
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
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  late final AppLifecycleListener _lifecycle;
  late final StreamSubscription<String> _notices;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _resumed);
    _notices = ref.read(syncNoticesProvider).stream.listen((message) {
      _messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    });
  }

  @override
  void dispose() {
    _notices.cancel();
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
      scaffoldMessengerKey: _messenger,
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
