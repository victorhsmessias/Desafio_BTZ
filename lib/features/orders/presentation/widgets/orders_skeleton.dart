import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../app/theme/app_spacing.dart';

/// Skeleton da primeira carga da lista (antes de existir cache).
class OrdersSkeleton extends StatelessWidget {
  const OrdersSkeleton({super.key, this.count = 6});

  final int count;

  static const _titleWidths = [0.55, 0.45, 0.6, 0.42, 0.5, 0.58];

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Carregando pedidos',
      excludeSemantics: true,
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.screen),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
        itemBuilder: (context, index) => _SkeletonCard(
          titleWidth: _titleWidths[index % _titleWidths.length],
        ),
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard({required this.titleWidth});

  final double titleWidth;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SkeletonBar(width: width * titleWidth, height: 16),
                    const Spacer(),
                    SkeletonBar(width: width * 0.22, height: 16),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                SkeletonBar(width: width * 0.4, height: 12),
                const SizedBox(height: AppSpacing.md),
                const Row(
                  children: [
                    SkeletonBar(width: 72, height: 26),
                    SizedBox(width: AppSpacing.sm),
                    SkeletonBar(width: 104, height: 26),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Barra cinza arredondada usada nos skeletons.
class SkeletonBar extends StatelessWidget {
  const SkeletonBar({super.key, required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.palette.statusDraft.background,
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
    );
  }
}
