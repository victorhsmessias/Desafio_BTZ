import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/presentation/login_page.dart';
import '../features/auth/presentation/session_notifier.dart';
import '../features/orders/presentation/order_detail_page.dart';
import '../features/orders/presentation/orders_page.dart';
import 'splash_page.dart';

abstract final class AppRoutes {
  static const splash = '/carregando';
  static const login = '/login';
  static const home = '/';
  static const orderDetail = '/pedidos/:localId';

  /// `/pedidos/{localId}`.
  static String orderDetailPath(String localId) =>
      '/pedidos/${Uri.encodeComponent(localId)}';
}

/// Para onde ir conforme a sessão: lendo → abertura; sem sessão → login;
/// com sessão, fora do login e da abertura.
String? sessionRedirect(AsyncValue<SessionState> session, String location) {
  final state = session.value;
  if (state == null) {
    if (session.hasError) {
      return location == AppRoutes.login ? null : AppRoutes.login;
    }
    return location == AppRoutes.splash ? null : AppRoutes.splash;
  }
  if (state is! Authenticated) {
    return location == AppRoutes.login ? null : AppRoutes.login;
  }
  if (location == AppRoutes.login || location == AppRoutes.splash) {
    return AppRoutes.home;
  }
  return null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);

  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: refresh,
    redirect: (context, state) =>
        sessionRedirect(ref.read(sessionProvider), state.matchedLocation),
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const SplashPage(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: AppRoutes.home,
        builder: (context, state) => const OrdersPage(),
      ),
      GoRoute(
        path: AppRoutes.orderDetail,
        builder: (context, state) =>
            OrderDetailPage(localId: state.pathParameters['localId']!),
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});
