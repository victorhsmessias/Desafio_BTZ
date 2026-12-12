import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/sync/sync_status.dart';

class SyncBadge extends StatelessWidget {
  const SyncBadge({super.key, required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final (tone, icon) = switch (status) {
      SyncStatus.synced => (palette.syncSynced, Icons.check_circle_outline),
      SyncStatus.pending => (palette.syncPending, Icons.cloud_upload_outlined),
      SyncStatus.conflict => (
        palette.syncConflict,
        Icons.warning_amber_rounded,
      ),
    };
    return Semantics(
      label: 'Sincronização: ${status.label}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs + 1,
        ),
        decoration: BoxDecoration(
          color: tone.background,
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: tone.foreground),
            const SizedBox(width: AppSpacing.xs),
            Text(
              status.label,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: tone.foreground),
            ),
          ],
        ),
      ),
    );
  }
}
