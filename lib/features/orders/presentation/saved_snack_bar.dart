import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_spacing.dart';

SnackBar savedSnackBar(
  BuildContext context, {
  required bool online,
  required String onlineMessage,
  required String offlineMessage,
}) {
  if (online) return SnackBar(content: Text(onlineMessage));
  return SnackBar(
    persist: false,
    content: Row(
      children: [
        Icon(
          Icons.cloud_upload_outlined,
          color: context.palette.pendingCounter.background,
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(child: Text(offlineMessage)),
      ],
    ),
    action: SnackBarAction(label: 'OK', onPressed: () {}),
  );
}
