import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/app/router.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_session.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';

void main() {
  final authenticated = AsyncData<SessionState>(
    Authenticated(
      AuthSession(
        user: const AuthUser(
          uuid: 'u-1',
          name: 'Bia Vendedora',
          email: 'bia@teste.com',
          role: UserRole.seller,
        ),
        expiresAt: DateTime.utc(2026, 12, 11, 18),
      ),
    ),
  );
  const loading = AsyncLoading<SessionState>();
  final error = AsyncError<SessionState>(Exception('falhou'), StackTrace.empty);
  const signedOut = AsyncData<SessionState>(Unauthenticated());
  const expired = AsyncData<SessionState>(Unauthenticated(expired: true));

  group('sessionRedirect', () {
    test('enquanto lê a sessão leva à abertura', () {
      expect(sessionRedirect(loading, AppRoutes.home), AppRoutes.splash);
      expect(sessionRedirect(loading, AppRoutes.login), AppRoutes.splash);
    });

    test('enquanto lê a sessão fica na abertura sem novo redirect', () {
      expect(sessionRedirect(loading, AppRoutes.splash), isNull);
    });

    test('erro ao ler a sessão leva ao login', () {
      expect(sessionRedirect(error, AppRoutes.splash), AppRoutes.login);
      expect(sessionRedirect(error, AppRoutes.home), AppRoutes.login);
    });

    test('erro ao ler a sessão já no login não redireciona', () {
      expect(sessionRedirect(error, AppRoutes.login), isNull);
    });

    test('sem sessão leva ao login de qualquer rota', () {
      expect(sessionRedirect(signedOut, AppRoutes.home), AppRoutes.login);
      expect(sessionRedirect(signedOut, AppRoutes.splash), AppRoutes.login);
      expect(sessionRedirect(signedOut, '/pedidos/abc'), AppRoutes.login);
    });

    test('sessão expirada também leva ao login', () {
      expect(sessionRedirect(expired, AppRoutes.home), AppRoutes.login);
    });

    test('sem sessão já no login não redireciona', () {
      expect(sessionRedirect(signedOut, AppRoutes.login), isNull);
      expect(sessionRedirect(expired, AppRoutes.login), isNull);
    });

    test('com sessão no login ou na abertura vai para a home', () {
      expect(sessionRedirect(authenticated, AppRoutes.login), AppRoutes.home);
      expect(sessionRedirect(authenticated, AppRoutes.splash), AppRoutes.home);
    });

    test('com sessão nas demais rotas não redireciona', () {
      expect(sessionRedirect(authenticated, AppRoutes.home), isNull);
      expect(sessionRedirect(authenticated, '/pedidos/abc'), isNull);
    });
  });

  test('caminho do detalhe do pedido', () {
    expect(AppRoutes.orderDetailPath('abc-123'), '/pedidos/abc-123');
    expect(AppRoutes.orderDetailPath('a/b'), '/pedidos/a%2Fb');
  });
}
