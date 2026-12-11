import 'package:material_ui/material_ui.dart';

/// Sombras do design system. Cards não têm sombra, só borda.
abstract final class AppShadows {
  /// Sombra difusa do FAB, tingida com a cor primária.
  static List<BoxShadow> fab(Color primary) => [
    BoxShadow(
      color: primary.withValues(alpha: 0.28),
      blurRadius: 24,
      offset: const Offset(0, 8),
    ),
  ];

  /// Sombra leve de bottom sheets e barras fixas de rodapé.
  static List<BoxShadow> raised(Color shadow) => [
    BoxShadow(
      color: shadow.withValues(alpha: 0.08),
      blurRadius: 16,
      offset: const Offset(0, -2),
    ),
  ];
}
