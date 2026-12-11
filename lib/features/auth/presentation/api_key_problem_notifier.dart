import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/auth_events.dart';

/// Orientação do aviso de chave inválida. Não pede para reinstalar: isso
/// apagaria o banco e a fila. Rodar de novo com o `.env` novo basta, porque o
/// `ApiKeyStore` troca a chave guardada.
const apiKeyProblemHint =
    'Atualize o API_KEY no .env e rode o app de novo, sem desinstalar. Os '
    'dados salvos no aparelho não foram apagados.';

/// `true` quando a API recusou a chave do `.env` (401 E16).
///
/// A chave é do ambiente, não do vendedor: o aviso orienta a corrigir o
/// `.env`. Volta a `false` após um login bem-sucedido.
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
