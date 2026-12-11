import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_shadows.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../app/widgets/brand_header.dart';
import '../../../app/widgets/notice_banner.dart';
import '../domain/login_failure.dart';
import 'api_key_problem_notifier.dart';
import 'login_notifier.dart';
import 'session_notifier.dart';

/// Tela de login (docs/design/login.png).
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _obscurePassword = true;
  bool _rememberEmail = true;

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void initState() {
    super.initState();
    // Assinatura viva enquanto a tela existe: o e-mail é relido a cada vez
    // que o login abre (provider autoDispose).
    ref.listenManual(rememberedEmailProvider, (_, next) {
      final email = next.value;
      if (!mounted || email == null || _email.text.isNotEmpty) return;
      setState(() => _email.text = email);
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    await ref
        .read(loginProvider.notifier)
        .submit(
          email: _email.text,
          password: _password.text,
          rememberEmail: _rememberEmail,
        );
  }

  /// Erros de validação por campo aparecem sob o campo; os demais, no aviso.
  static bool _showsAsNotice(LoginFailure failure) =>
      failure.kind != LoginFailureKind.validation ||
      (failure.fieldError('email') == null &&
          failure.fieldError('password') == null);

  void _onEdited(String _) => ref.read(loginProvider.notifier).clearFailure();

  Future<void> _showForgotPassword() {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Esqueceu a senha?'),
        content: const Text(
          'A senha é definida pelo administrador da sua empresa. Fale com ele '
          'para recuperar o acesso.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Entendi'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final palette = context.palette;
    final form = ref.watch(loginProvider);
    final failure = form.failure;
    final session = ref.watch(sessionProvider).value;
    final expired = session is Unauthenticated && session.expired;
    final apiKeyProblem =
        ref.watch(apiKeyProblemProvider) &&
        failure?.kind != LoginFailureKind.invalidApiKey;

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenLogin,
              AppSpacing.xxl,
              AppSpacing.screenLogin,
              AppSpacing.xl,
            ),
            children: [
              const BrandHeader(),
              const SizedBox(height: AppSpacing.xxl * 2),
              Text('Entrar', style: text.loginTitle),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Acesse com o e-mail e a senha da sua conta.',
                style: text.body.copyWith(color: palette.textSecondary),
              ),
              const SizedBox(height: AppSpacing.xl),
              if (expired) ...[
                const NoticeBanner(
                  type: NoticeType.info,
                  title: 'Sessão expirada',
                  message:
                      'Entre novamente. Seus pedidos pendentes seguem salvos '
                      'neste aparelho.',
                ),
                const SizedBox(height: AppSpacing.xl),
              ],
              if (apiKeyProblem) ...[
                const NoticeBanner(
                  type: NoticeType.warning,
                  title: 'Chave da API inválida ou vencida',
                  message: apiKeyProblemHint,
                ),
                const SizedBox(height: AppSpacing.xl),
              ],
              _LoginField(
                label: 'E-mail',
                controller: _email,
                icon: Icons.mail_outline,
                hint: 'seu@email.com.br',
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                enabled: !form.submitting,
                errorText: failure?.fieldError('email'),
                onChanged: _onEdited,
                onSubmitted: (_) => _passwordFocus.requestFocus(),
                validator: (value) {
                  final email = value?.trim() ?? '';
                  if (email.isEmpty) return 'Informe o e-mail.';
                  if (!_emailPattern.hasMatch(email)) return 'E-mail inválido.';
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.lg + AppSpacing.xs),
              _LoginField(
                label: 'Senha',
                controller: _password,
                focusNode: _passwordFocus,
                icon: Icons.lock_outline,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                enabled: !form.submitting,
                errorText: failure?.fieldError('password'),
                onChanged: _onEdited,
                onSubmitted: (_) => _submit(),
                validator: (value) =>
                    (value ?? '').isEmpty ? 'Informe a senha.' : null,
                suffix: IconButton(
                  tooltip: _obscurePassword ? 'Mostrar senha' : 'Ocultar senha',
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: MergeSemantics(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.chip),
                        onTap: () =>
                            setState(() => _rememberEmail = !_rememberEmail),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: AppSizes.minTouch,
                          ),
                          child: Row(
                            children: [
                              Checkbox(
                                value: _rememberEmail,
                                onChanged: (value) => setState(
                                  () => _rememberEmail = value ?? false,
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  'Lembrar meu e-mail',
                                  style: text.body.copyWith(
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _showForgotPassword,
                    child: const Text('Esqueceu a senha?'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xl),
              if (failure != null && _showsAsNotice(failure)) ...[
                NoticeBanner(type: NoticeType.error, message: failure.message),
                const SizedBox(height: AppSpacing.lg),
              ],
              FilledButton(
                onPressed: form.submitting ? null : _submit,
                child: form.submitting
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          semanticsLabel: 'Entrando',
                        ),
                      )
                    : const Text('Entrar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Campo do login: rótulo acima, ícone, cantos 10 e halo no foco.
class _LoginField extends StatefulWidget {
  const _LoginField({
    required this.label,
    required this.controller,
    required this.icon,
    required this.validator,
    this.focusNode,
    this.hint,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.obscureText = false,
    this.enabled = true,
    this.errorText,
    this.onChanged,
    this.onSubmitted,
    this.suffix,
  });

  final String label;
  final TextEditingController controller;
  final IconData icon;
  final FormFieldValidator<String> validator;
  final FocusNode? focusNode;
  final String? hint;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final bool obscureText;
  final bool enabled;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffix;

  @override
  State<_LoginField> createState() => _LoginFieldState();
}

class _LoginFieldState extends State<_LoginField> {
  FocusNode? _ownFocus;
  bool _focused = false;

  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant _LoginField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownFocus)?.removeListener(_onFocusChange);
      _focus.addListener(_onFocusChange);
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    _ownFocus?.dispose();
    super.dispose();
  }

  void _onFocusChange() => setState(() => _focused = _focus.hasFocus);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = context.palette;
    final text = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(AppRadius.fieldLogin);
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: color, width: width),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: text.body.copyWith(
            color: palette.label,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: _focused ? AppShadows.focusHalo(scheme.primary) : null,
          ),
          child: TextFormField(
            controller: widget.controller,
            focusNode: _focus,
            enabled: widget.enabled,
            obscureText: widget.obscureText,
            keyboardType: widget.keyboardType,
            textInputAction: widget.textInputAction,
            autofillHints: widget.autofillHints,
            autocorrect: false,
            enableSuggestions: !widget.obscureText,
            inputFormatters: widget.keyboardType == TextInputType.emailAddress
                ? [FilteringTextInputFormatter.deny(RegExp(r'\s'))]
                : null,
            style: text.body,
            validator: widget.validator,
            onChanged: widget.onChanged,
            onFieldSubmitted: widget.onSubmitted,
            decoration: InputDecoration(
              hintText: widget.hint,
              errorText: widget.errorText,
              prefixIcon: Icon(widget.icon),
              suffixIcon: widget.suffix,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.lg,
              ),
              border: border(palette.inputBorderLogin),
              enabledBorder: border(palette.inputBorderLogin),
              disabledBorder: border(palette.divider),
              focusedBorder: border(scheme.primary, 2),
              errorBorder: border(scheme.error),
              focusedErrorBorder: border(scheme.error, 2),
            ),
          ),
        ),
      ],
    );
  }
}
