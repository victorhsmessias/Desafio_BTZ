import 'package:flutter/foundation.dart' show immutable;

enum LoginFailureKind {
  /// 401 E27.
  invalidCredentials,

  /// 401 E16: a chave do `.env` é inválida ou venceu.
  invalidApiKey,

  /// Não há chave no `.env` nem guardada.
  missingApiKey,

  /// 422 E12.
  validation,

  /// 429 E30 (10 tentativas por minuto).
  tooManyAttempts,

  /// Sem conexão ou tempo esgotado.
  network,

  unknown,
}

/// Falha do login com a mensagem para a tela.
@immutable
class LoginFailure implements Exception {
  const LoginFailure(this.kind, {this._message, this.fieldErrors = const {}});

  final LoginFailureKind kind;
  final String? _message;

  /// Erros por campo do 422 (`email`, `password`).
  final Map<String, List<String>> fieldErrors;

  String? fieldError(String field) {
    final errors = fieldErrors[field];
    return errors == null || errors.isEmpty ? null : errors.first;
  }

  String get message => switch (kind) {
    LoginFailureKind.invalidCredentials => 'E-mail ou senha incorretos.',
    LoginFailureKind.invalidApiKey =>
      'Chave da API inválida ou vencida. Atualize o API_KEY no .env e rode '
          'o app de novo, sem desinstalar.',
    LoginFailureKind.missingApiKey =>
      'Chave da API não configurada. Rode o app com '
          '--dart-define-from-file=.env.',
    LoginFailureKind.validation => _message ?? 'Confira os dados informados.',
    LoginFailureKind.tooManyAttempts =>
      'Muitas tentativas. Aguarde um minuto e tente de novo.',
    LoginFailureKind.network =>
      'Sem conexão com o servidor. Verifique a internet e tente de novo.',
    LoginFailureKind.unknown =>
      _message ?? 'Não foi possível entrar. Tente de novo.',
  };

  @override
  String toString() => 'LoginFailure(${kind.name})';
}
