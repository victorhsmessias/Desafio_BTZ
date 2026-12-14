import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../app/theme/app_spacing.dart';

class SyncButton extends StatelessWidget {
  const SyncButton({
    super.key,
    required this.pending,
    required this.syncing,
    required this.onPressed,
  });

  final int pending;
  final bool syncing;
  final VoidCallback onPressed;

  static const _size = 48.0;

  @override
  Widget build(BuildContext context) {
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    final counter = context.palette.pendingCounter;
    final label = switch (pending) {
      > 0 when syncing => 'Sincronizando…',
      0 => 'Sincronizar agora',
      1 => 'Sincronizar agora, 1 pedido pendente',
      _ => 'Sincronizar agora, $pending pedidos pendentes',
    };

    return Semantics(
      button: true,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Material(
              color: onPrimary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadius.button),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onPressed,
                child: SizedBox.square(
                  dimension: _size,
                  child: Center(
                    child: syncing && pending > 0
                        ? SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: onPrimary,
                            ),
                          )
                        : Icon(Icons.cloud_upload_outlined, color: onPrimary),
                  ),
                ),
              ),
            ),
            if (pending > 0)
              Positioned(
                top: -AppSpacing.xs,
                right: -AppSpacing.xs,
                child: IgnorePointer(
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                      vertical: 1,
                    ),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: counter.background,
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      pending > 99 ? '99+' : '$pending',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: counter.foreground,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
