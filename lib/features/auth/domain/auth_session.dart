import 'package:flutter/foundation.dart' show immutable;

import 'auth_user.dart';

/// Sessão ativa: usuário logado e quando o token vence (6 h, sem renovação).
@immutable
class AuthSession {
  const AuthSession({required this.user, required this.expiresAt});

  final AuthUser user;
  final DateTime expiresAt;

  @override
  bool operator ==(Object other) =>
      other is AuthSession &&
      other.user == user &&
      other.expiresAt == expiresAt;

  @override
  int get hashCode => Object.hash(user, expiresAt);

  @override
  String toString() => 'AuthSession($user, expiresAt: $expiresAt)';
}

/// Resultado de restaurar a sessão guardada ao abrir o app.
@immutable
class RestoredSession {
  const RestoredSession.active(AuthSession this.session) : expired = false;
  const RestoredSession.none() : session = null, expired = false;
  const RestoredSession.expired() : session = null, expired = true;

  final AuthSession? session;

  /// Havia um usuário logado cujo token venceu ou foi recusado (E29).
  final bool expired;
}
