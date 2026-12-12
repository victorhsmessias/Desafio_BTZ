import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/auth_events.dart';

/// Não sugerir reinstalar o app: isso apagaria o banco e a fila.
const apiKeyProblemHint =
    'Atualize o API_KEY no .env e rode o app de novo, sem desinstalar. Os '
    'dados salvos no aparelho não foram apagados.';

class ApiKeyProblemNotifier extends Notifier<bool> {
  @override
  bool build() {
    final sub = ref.watch(authEventsProvider).stream.listen((failure) {
      if (failure == AuthFailure.invalidApiKey) state = true;
    });
    ref.onDispose(sub.cancel);
    return false;
  }

  void report() => state = true;

  void clear() => state = false;
}

final apiKeyProblemProvider = NotifierProvider<ApiKeyProblemNotifier, bool>(
  ApiKeyProblemNotifier.new,
);
