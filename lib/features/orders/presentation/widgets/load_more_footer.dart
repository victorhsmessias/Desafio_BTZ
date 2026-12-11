import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';

/// Rodapé do scroll infinito: carregando a próxima página, o erro dela com
/// "Tentar de novo", ou (com busca ativa) o botão para buscar em mais
/// pedidos.
class LoadMoreFooter extends StatelessWidget {
  const LoadMoreFooter.loading({super.key})
    : failedPage = null,
      onRetry = null,
      onLoadMore = null;

  const LoadMoreFooter.error({
    super.key,
    required int this.failedPage,
    required VoidCallback this.onRetry,
  }) : onLoadMore = null;

  const LoadMoreFooter.manual({
    super.key,
    required VoidCallback this.onLoadMore,
  }) : failedPage = null,
       onRetry = null;

  final int? failedPage;
  final VoidCallback? onRetry;
  final VoidCallback? onLoadMore;

  @override
  Widget build(BuildContext context) {
    final loadMore = onLoadMore;
    if (loadMore != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Center(
          child: TextButton.icon(
            onPressed: loadMore,
            icon: const Icon(Icons.expand_more),
            label: const Text('Buscar em mais pedidos'),
          ),
        ),
      );
    }

    final retry = onRetry;
    if (retry == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
        child: Center(
          child: SizedBox.square(
            dimension: 28,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              semanticsLabel: 'Carregando mais pedidos',
            ),
          ),
        ),
      );
    }

    final tone = context.palette.noticeError;
    final text = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.sm,
          AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          border: Border.all(color: tone.border ?? tone.background),
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: tone.foreground, size: 22),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                'Não carregou a página $failedPage',
                style: text.body.copyWith(color: tone.foreground),
              ),
            ),
            TextButton(
              onPressed: retry,
              style: TextButton.styleFrom(
                backgroundColor: tone.background,
                foregroundColor: tone.foreground,
                textStyle: text.labelMedium,
              ),
              child: const Text('Tentar de novo'),
            ),
          ],
        ),
      ),
    );
  }
}
