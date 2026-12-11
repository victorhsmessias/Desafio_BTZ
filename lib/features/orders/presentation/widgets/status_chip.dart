import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../domain/order_status.dart';

/// Chip neutro do status do pedido (Rascunho, Enviado, Faturado).
///
/// Não confundir com o badge de sincronização: status usa só as cores
/// `status*` da paleta, nunca as de sincronização.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status});

  final OrderStatus status;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tone = switch (status) {
      OrderStatus.draft => palette.statusDraft,
      OrderStatus.sent => palette.statusSent,
      OrderStatus.invoiced => palette.statusInvoiced,
    };
    return Semantics(
      label: 'Status: ${status.label}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md - 2,
          vertical: AppSpacing.xs + 1,
        ),
        decoration: BoxDecoration(
          color: tone.background,
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        child: Text(
          status.label,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: tone.foreground),
        ),
      ),
    );
  }
}
