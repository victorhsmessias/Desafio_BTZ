import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/network/api_config.dart';
import '../core/utils/formatters.dart';
import '../features/orders/domain/order_status.dart';
import 'theme/app_palette.dart';
import 'theme/app_spacing.dart';
import 'theme/app_typography.dart';

/// Tela provisória da fase 1: mostra o tema aplicado e se a API está
/// configurada no `.env`. Substituída pelo login e pela lista nas fases 2 e 3.
class PlaceholderPage extends ConsumerWidget {
  const PlaceholderPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(apiConfigProvider);
    final text = Theme.of(context).textTheme;
    final palette = context.palette;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.screen),
          children: [
            const _BrandMark(),
            const SizedBox(height: AppSpacing.xl),
            Text('Pedidos em Campo', style: text.display),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Fundação pronta. Login e lista de pedidos chegam nas próximas fases.',
              style: text.body.copyWith(color: palette.textSecondary),
            ),
            const SizedBox(height: AppSpacing.xl),
            _ConfigNotice(isConfigured: config.isConfigured),
            const SizedBox(height: AppSpacing.xl),
            Text('STATUS DO PEDIDO', style: text.sectionLabel),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final status in OrderStatus.values)
                  _Tag(label: status.label, tone: _statusTone(palette, status)),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),
            Text('SINCRONIZAÇÃO', style: text.sectionLabel),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                _Tag(
                  label: 'Sincronizado',
                  icon: Icons.check_circle_outline,
                  tone: palette.syncSynced,
                ),
                _Tag(
                  label: 'Pendente',
                  icon: Icons.cloud_upload_outlined,
                  tone: palette.syncPending,
                ),
                _Tag(
                  label: 'Conflito',
                  icon: Icons.warning_amber_rounded,
                  tone: palette.syncConflict,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xxl),
            Text(Formatters.cents(128450), style: text.value),
            const SizedBox(height: AppSpacing.lg),
            const FilledButton(onPressed: null, child: Text('Novo pedido')),
          ],
        ),
      ),
    );
  }

  static ToneColors _statusTone(AppPalette palette, OrderStatus status) =>
      switch (status) {
        OrderStatus.draft => palette.statusDraft,
        OrderStatus.sent => palette.statusSent,
        OrderStatus.invoiced => palette.statusInvoiced,
      };
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: [
        Container(
          width: AppSizes.brandMark,
          height: AppSizes.brandMark,
          decoration: BoxDecoration(
            color: palette.brand,
            borderRadius: BorderRadius.circular(AppRadius.brandMark),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          'PEDIDOS EM CAMPO · FORÇA DE VENDAS',
          style: Theme.of(context).textTheme.sectionLabel,
        ),
      ],
    );
  }
}

class _ConfigNotice extends StatelessWidget {
  const _ConfigNotice({required this.isConfigured});

  final bool isConfigured;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tone = isConfigured ? palette.noticeInfo : palette.noticeWarning;
    final message = isConfigured
        ? 'API configurada.'
        : 'API_BASE_URL ou API_KEY ausente. Rode com --dart-define-from-file=.env.';
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tone.background,
        border: Border.all(color: tone.border ?? tone.background),
        borderRadius: BorderRadius.circular(AppRadius.button),
      ),
      child: Row(
        children: [
          Icon(
            isConfigured ? Icons.check_circle_outline : Icons.info_outline,
            color: tone.foreground,
            size: 20,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.body.copyWith(
                color: tone.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.tone, this.icon});

  final String label;
  final ToneColors tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: tone.background,
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: tone.foreground),
            const SizedBox(width: AppSpacing.xs),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: tone.foreground,
            ),
          ),
        ],
      ),
    );
  }
}
