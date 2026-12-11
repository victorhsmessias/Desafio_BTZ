import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../auth/domain/auth_user.dart';

/// Avatar com as iniciais do usuário; abre o menu com o perfil e "Sair".
class UserAvatarMenu extends StatelessWidget {
  const UserAvatarMenu({
    super.key,
    required this.user,
    required this.onLogout,
    this.enabled = true,
  });

  final AuthUser user;
  final VoidCallback onLogout;
  final bool enabled;

  static const _size = 48.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final palette = context.palette;

    return PopupMenuButton<_MenuAction>(
      enabled: enabled,
      tooltip: 'Conta de ${user.name}',
      position: PopupMenuPosition.under,
      onSelected: (action) => switch (action) {
        _MenuAction.logout => onLogout(),
      },
      itemBuilder: (context) => [
        PopupMenuItem<_MenuAction>(
          enabled: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(user.name, style: text.item),
              Text(
                '${roleLabel(user.role)} · ${user.email}',
                style: text.caption.copyWith(color: palette.textSecondary),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<_MenuAction>(
          value: _MenuAction.logout,
          child: Row(
            children: [
              Icon(Icons.logout),
              SizedBox(width: AppSpacing.md),
              Text('Sair'),
            ],
          ),
        ),
      ],
      child: Container(
        width: _size,
        height: _size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.surface,
          shape: BoxShape.circle,
        ),
        child: Text(
          initials(user.name),
          style: text.item.copyWith(
            color: scheme.primary,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  /// "Bia Vendedora" → "BV"; "Ana" → "A".
  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return '?';
    final first = parts.first.characters.first;
    final last = parts.length > 1 ? parts.last.characters.first : '';
    return '$first$last'.toUpperCase();
  }

  static String roleLabel(UserRole role) => switch (role) {
    UserRole.admin => 'Administrador',
    UserRole.seller => 'Vendedor',
  };
}

enum _MenuAction { logout }
