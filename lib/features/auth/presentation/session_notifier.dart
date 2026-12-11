import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/auth_events.dart';
import '../../../core/storage/auth_token_store.dart';
import '../../../core/utils/clock.dart';
import '../data/auth_repository.dart';
import '../domain/auth_session.dart';
import '../domain/auth_user.dart';

/// Estado da sessão, usado pelo redirect do GoRouter.
@immutable
sealed class SessionState {
  const SessionState();
}

@immutable
final class Authenticated extends SessionState {
  const Authenticated(this.session);

  final AuthSession session;

  AuthUser get user => session.user;

  @override
  bool operator ==(Object other) =>
      other is Authenticated && other.session == session;

  @override
  int get hashCode => session.hashCode;
}

@immutable
final class Unauthenticated extends SessionState {
  const Unauthenticated({this.expired = false});

  /// A sessão anterior venceu ou foi recusada (E29): o login mostra o aviso.
  final bool expired;

  @override
  bool operator ==(Object other) =>
      other is Unauthenticated && other.expired == expired;

  @override
  int get hashCode => expired.hashCode;
}

/// Sessão do usuário.
///
/// Abre com a sessão guardada (sem esperar a rede) e a confere com
/// `GET /auth/me` em segundo plano. Token vencido ou 401 E29 apagam só o
/// token e levam ao login com o aviso de sessão expirada; banco e fila ficam.
class SessionNotifier extends AsyncNotifier<SessionState> {
  Timer? _expiryTimer;

  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  Future<SessionState> build() async {
    final events = ref.watch(authEventsProvider).stream.listen((failure) {
      if (failure == AuthFailure.sessionExpired) unawaited(_expire());
    });
    ref.onDispose(() {
      events.cancel();
      _expiryTimer?.cancel();
    });

    final restored = await ref.watch(authRepositoryProvider).restore();
    final session = restored.session;
    if (session == null) return Unauthenticated(expired: restored.expired);

    _scheduleExpiry(session.expiresAt);
    unawaited(_validate(session));
    return Authenticated(session);
  }

  /// Chamado pelo login depois de gravar a sessão.
  void signedIn(AuthSession session) {
    _scheduleExpiry(session.expiresAt);
    state = AsyncData(Authenticated(session));
  }

  /// "Sair": encerra a sessão local mesmo sem internet.
  Future<void> logout() async {
    _expiryTimer?.cancel();
    await _repository.logout();
    if (ref.mounted) state = const AsyncData(Unauthenticated());
  }

  Future<void> _validate(AuthSession session) async {
    final user = await _repository.validateRemote();
    if (user == null || !ref.mounted) return;
    final current = state.value;
    if (current is Authenticated &&
        current.session.expiresAt == session.expiresAt) {
      state = AsyncData(
        Authenticated(AuthSession(user: user, expiresAt: session.expiresAt)),
      );
    }
  }

  Future<void> _expire() async {
    if (!ref.mounted || state.value is! Authenticated) return;
    _expiryTimer?.cancel();
    state = const AsyncData(Unauthenticated(expired: true));
    await _repository.clearToken();
  }

  void _scheduleExpiry(DateTime expiresAt) {
    _expiryTimer?.cancel();
    final now = ref.read(clockProvider)();
    final delay = expiresAt.subtract(StoredToken.expirySkew).difference(now);
    _expiryTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      unawaited(_expire());
    });
  }
}

final sessionProvider = AsyncNotifierProvider<SessionNotifier, SessionState>(
  SessionNotifier.new,
);

/// Usuário logado, ou `null`.
final currentUserProvider = Provider<AuthUser?>((ref) {
  final state = ref.watch(sessionProvider).value;
  return state is Authenticated ? state.user : null;
});
