import 'package:material_ui/material_ui.dart';

import '../theme/app_palette.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

/// Marca do app: ícone primário com o quadradinho vermelho, nome e
/// "Força de vendas".
class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key});

  static const _iconBox = 48.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final palette = context.palette;

    return Semantics(
      label: 'Pedidos em Campo, força de vendas',
      excludeSemantics: true,
      child: Row(
        children: [
          SizedBox(
            width: _iconBox + AppSpacing.xs,
            height: _iconBox + AppSpacing.xs,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  bottom: 0,
                  child: Container(
                    width: _iconBox,
                    height: _iconBox,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(AppRadius.button),
                    ),
                    child: Icon(
                      Icons.view_in_ar_outlined,
                      color: scheme.onPrimary,
                      size: 26,
                    ),
                  ),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    width: AppSizes.brandMark,
                    height: AppSizes.brandMark,
                    decoration: BoxDecoration(
                      color: palette.brand,
                      borderRadius: BorderRadius.circular(AppRadius.brandMark),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Pedidos em Campo', style: text.screenTitle),
              Text(
                'Força de vendas',
                style: text.body.copyWith(color: palette.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
