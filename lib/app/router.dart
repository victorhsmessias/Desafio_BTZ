import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'placeholder_page.dart';

abstract final class AppRoutes {
  static const home = '/';
}

/// Rotas do app. O redirect por sessão (login) entra na fase 2.
final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: AppRoutes.home,
    routes: [
      GoRoute(
        path: AppRoutes.home,
        builder: (context, state) => const PlaceholderPage(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
