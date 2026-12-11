import 'package:material_ui/material_ui.dart';

import '../theme/app_palette.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

enum NoticeType { info, warning, error }

/// Aviso em caixa (informativo, atenção ou erro), conforme o DESIGN.md.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({
    super.key,
    required this.type,
    required this.message,
    this.title,
  });

  final NoticeType type;
  final String? title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final text = Theme.of(context).textTheme;
    final (tone, icon) = switch (type) {
      NoticeType.info => (palette.noticeInfo, Icons.info_outline),
      NoticeType.warning => (
        palette.noticeWarning,
        Icons.warning_amber_rounded,
      ),
      NoticeType.error => (palette.noticeError, Icons.error_outline),
    };

    return Semantics(
      liveRegion: type == NoticeType.error,
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.lg),
        decoration: BoxDecoration(
          color: tone.background,
          border: Border.all(color: tone.border ?? tone.background),
          borderRadius: BorderRadius.circular(AppRadius.button),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: tone.foreground, size: 22),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null) ...[
                    Text(
                      title!,
                      style: text.body.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: AppSpacing.xs / 2),
                  ],
                  Text(
                    message,
                    style: text.body.copyWith(
                      color: title == null ? tone.foreground : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
