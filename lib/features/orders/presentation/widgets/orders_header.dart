import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../domain/order_status.dart';

/// Cabeçalho primário da lista: marca, título, [trailing] (avatar), busca
/// e chips de filtro por status.
class OrdersHeader extends StatelessWidget {
  const OrdersHeader({
    super.key,
    required this.title,
    required this.trailing,
    required this.searchController,
    required this.onSearchChanged,
    required this.filter,
    required this.onFilterChanged,
    this.selectedCount,
  });

  final String title;
  final Widget trailing;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final OrderStatus? filter;
  final ValueChanged<OrderStatus?> onFilterChanged;

  /// Total exibido no chip selecionado (`Todos · 24`).
  final int? selectedCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final palette = context.palette;
    final onPrimary = scheme.onPrimary;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        color: scheme.primary,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screen + AppSpacing.xs,
              AppSpacing.lg,
              AppSpacing.screen + AppSpacing.xs,
              AppSpacing.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ExcludeSemantics(
                            child: Row(
                              children: [
                                Container(
                                  width: AppSpacing.sm + 1,
                                  height: AppSpacing.sm + 1,
                                  decoration: BoxDecoration(
                                    color: palette.brand,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.brandMark - 1,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Text(
                                  'Pedidos em Campo',
                                  style: text.caption.copyWith(
                                    color: onPrimary.withValues(alpha: 0.85),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Semantics(
                            header: true,
                            child: Text(
                              title,
                              style: text.display.copyWith(color: onPrimary),
                            ),
                          ),
                        ],
                      ),
                    ),
                    trailing,
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                _SearchField(
                  controller: searchController,
                  onChanged: onSearchChanged,
                ),
                const SizedBox(height: AppSpacing.md),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  child: Row(
                    children: [
                      for (final option in const [
                        null,
                        OrderStatus.draft,
                        OrderStatus.sent,
                        OrderStatus.invoiced,
                      ]) ...[
                        _FilterChip(
                          label: option?.label ?? 'Todos',
                          count: option == filter ? selectedCount : null,
                          selected: option == filter,
                          onTap: () => onFilterChanged(option),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final onPrimary = scheme.onPrimary;
    final hint = onPrimary.withValues(alpha: 0.72);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.field),
      borderSide: BorderSide.none,
    );

    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      cursorColor: onPrimary,
      style: text.body.copyWith(color: onPrimary),
      decoration: InputDecoration(
        hintText: 'Buscar cliente ou CNPJ',
        hintStyle: text.body.copyWith(color: hint),
        prefixIcon: Icon(Icons.search, color: hint),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Limpar busca',
                  icon: Icon(Icons.close, color: hint),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
        ),
        filled: true,
        fillColor: onPrimary.withValues(alpha: 0.12),
        border: border,
        enabledBorder: border,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          borderSide: BorderSide(color: onPrimary.withValues(alpha: 0.5)),
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final onPrimary = scheme.onPrimary;
    final shape = StadiumBorder(
      side: BorderSide(
        color: selected ? onPrimary : onPrimary.withValues(alpha: 0.4),
        width: 1.5,
      ),
    );
    final display = count == null ? label : '$label · $count';

    return Semantics(
      button: true,
      selected: selected,
      label: count == null ? label : '$label, $count pedidos',
      excludeSemantics: true,
      child: Material(
        color: selected ? onPrimary : Colors.transparent,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSizes.minTouch),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: Center(
                widthFactor: 1,
                child: Text(
                  display,
                  style: text.labelLarge?.copyWith(
                    color: selected ? scheme.primary : onPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
