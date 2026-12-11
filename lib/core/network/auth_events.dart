import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Falhas de autenticação detectadas na camada de rede.
enum AuthFailure {
  /// 401 E29 ou token vencido pelo relógio: apagar só o token e ir ao login.
  sessionExpired,

  /// 401 E16: a API key do `.env` é inválida ou venceu.
  invalidApiKey,
}

/// Canal entre o Dio e quem reage às falhas de autenticação (sessão e, na
/// fase 6, o `SyncEngine`, que pausa a fila). Evita a dependência circular
/// Dio → sessão → repositório → Dio.
///
/// O stream não guarda estado nem repete eventos para quem assina depois.
/// O estado fica em `sessionProvider` (`Unauthenticated`) e em
/// `apiKeyProblemProvider`: o `SyncEngine` deve decidir a pausa por eles e
/// usar o stream só como gatilho.
class AuthEvents {
  final _controller = StreamController<AuthFailure>.broadcast();

  Stream<AuthFailure> get stream => _controller.stream;

  void emit(AuthFailure failure) {
    if (!_controller.isClosed) _controller.add(failure);
  }

  Future<void> close() => _controller.close();
}

final authEventsProvider = Provider<AuthEvents>((ref) {
  final events = AuthEvents();
  ref.onDispose(events.close);
  return events;
});
