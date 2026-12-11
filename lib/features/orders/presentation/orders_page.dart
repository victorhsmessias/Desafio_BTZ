import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../app/widgets/notice_banner.dart';
import '../../auth/domain/auth_user.dart';
import '../../auth/presentation/api_key_problem_notifier.dart';
import '../../auth/presentation/session_notifier.dart';

/// Tela inicial após o login. Na fase 3 vira a lista de pedidos.
class OrdersPage extends ConsumerStatefulWidget {
  const OrdersPage({super.key});

  @override
  ConsumerState<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends ConsumerState<OrdersPage> {
  bool _leaving = false;

  Future<void> _logout() async {
    setState(() => _leaving = true);
    await ref.read(sessionProvider.notifier).logout();
    if (mounted) setState(() => _leaving = false);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final apiKeyProblem = ref.watch(apiKeyProblemProvider);
    final text = Theme.of(context).textTheme;
    final palette = context.palette;

    return Scaffold(
      appBar: AppBar(title: const Text('Pedidos')),
      body: SafeArea(
        child: user == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(AppSpacing.screen),
                children: [
                  Text('Olá, ${_firstName(user.name)}', style: text.display),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${_roleLabel(user.role)} · ${user.email}',
                    style: text.body.copyWith(color: palette.textSecondary),
                  ),
                  if (apiKeyProblem) ...[
                    const SizedBox(height: AppSpacing.xl),
                    const NoticeBanner(
                      type: NoticeType.warning,
                      title: 'Chave da API inválida ou vencida',
                      message: apiKeyProblemHint,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xl),
                  OutlinedButton.icon(
                    onPressed: _leaving ? null : _logout,
                    icon: const Icon(Icons.logout),
                    label: const Text('Sair'),
                  ),
                ],
              ),
      ),
    );
  }

  static String _firstName(String name) {
    final trimmed = name.trim();
    return trimmed.isEmpty ? trimmed : trimmed.split(RegExp(r'\s+')).first;
  }

  static String _roleLabel(UserRole role) => switch (role) {
    UserRole.admin => 'Administrador',
    UserRole.seller => 'Vendedor',
  };
}
