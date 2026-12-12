import 'package:material_ui/material_ui.dart';

import '../theme/app_palette.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

class OfflineBar extends StatelessWidget {
  const OfflineBar({super.key, this.title, required this.message});

  final String? title;
  final String message;

  factory OfflineBar.orders({Key? key, required int pending}) => OfflineBar(
    key: key,
    title: 'Você está offline.',
    message: switch (pending) {
      0 => 'O que você criar ou mudar fica salvo no aparelho.',
      1 => '1 alteração será enviada quando a conexão voltar.',
      _ => '$pending alterações serão enviadas quando a conexão voltar.',
    },
  );

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final text = Theme.of(context).textTheme.body
        .copyWith(color: palette.onOfflineBar, fontWeight: FontWeight.w500);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        width: double.infinity,
        color: palette.offlineBar,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.screen,
          vertical: AppSpacing.md,
        ),
        child: Row(
          children: [
            Icon(Icons.wifi_off_rounded, size: 20, color: palette.onOfflineBar),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    if (title != null)
                      TextSpan(
                        text: '$title ',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    TextSpan(text: message),
                  ],
                ),
                style: text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
