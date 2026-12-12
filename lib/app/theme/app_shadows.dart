import 'package:material_ui/material_ui.dart';

abstract final class AppShadows {
  static List<BoxShadow> fab(Color primary) => [
    BoxShadow(
      color: primary.withValues(alpha: 0.28),
      blurRadius: 24,
      offset: const Offset(0, 8),
    ),
  ];

  static List<BoxShadow> focusHalo(Color primary) => [
    BoxShadow(color: primary.withValues(alpha: 0.12), spreadRadius: 4),
  ];

  static List<BoxShadow> raised(Color shadow) => [
    BoxShadow(
      color: shadow.withValues(alpha: 0.08),
      blurRadius: 16,
      offset: const Offset(0, -2),
    ),
  ];
}
