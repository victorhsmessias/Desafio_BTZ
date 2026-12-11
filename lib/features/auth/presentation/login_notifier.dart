import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auth_repository.dart';
import '../domain/login_failure.dart';
import 'api_key_problem_notifier.dart';
import 'session_notifier.dart';

@immutable
class LoginFormState {
  const LoginFormState({this.submitting = false, this.failure});

  final bool submitting;
  final LoginFailure? failure;
}

/// Envio do formulário de login.
class LoginNotifier extends Notifier<LoginFormState> {
  @override
  LoginFormState build() => const LoginFormState();

  /// Devolve `true` se entrou.
  Future<bool> submit({
    required String email,
    required String password,
    required bool rememberEmail,
  }) async {
    if (state.submitting) return false;
    state = const LoginFormState(submitting: true);
    try {
      final session = await ref
          .read(authRepositoryProvider)
          .login(
            email: email,
            password: password,
            rememberEmail: rememberEmail,
          );
      if (!ref.mounted) return true;
      state = const LoginFormState();
      ref.invalidate(rememberedEmailProvider);
      ref.read(apiKeyProblemProvider.notifier).clear();
      ref.read(sessionProvider.notifier).signedIn(session);
      return true;
    } on LoginFailure catch (failure) {
      if (!ref.mounted) return false;
      if (failure.kind == LoginFailureKind.invalidApiKey) {
        ref.read(apiKeyProblemProvider.notifier).report();
      }
      state = LoginFormState(failure: failure);
      return false;
    }
  }

  /// Some com o erro quando o usuário volta a digitar.
  void clearFailure() {
    if (state.failure != null) state = const LoginFormState();
  }
}

final loginProvider = NotifierProvider<LoginNotifier, LoginFormState>(
  LoginNotifier.new,
);

/// E-mail lembrado no último login (para preencher o campo).
final rememberedEmailProvider = FutureProvider.autoDispose<String?>(
  (ref) => ref.watch(authRepositoryProvider).rememberedEmail(),
);
