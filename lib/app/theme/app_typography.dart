import 'package:material_ui/material_ui.dart';

abstract final class AppTypography {
  static const fontFamily = 'Manrope';

  static const _tabular = [FontFeature.tabularFigures()];

  static TextTheme textTheme({required Color text, required Color secondary}) {
    TextStyle style(
      double size,
      FontWeight weight, {
      double? letterSpacing,
      double? height,
      Color? color,
      List<FontFeature>? features,
    }) => TextStyle(
      fontFamily: fontFamily,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing ?? 0,
      height: height,
      color: color ?? text,
      fontFeatures: features,
    );

    return TextTheme(
      displayLarge: style(34, FontWeight.w800, letterSpacing: -0.68),
      displayMedium: style(30, FontWeight.w800, letterSpacing: -0.6),
      displaySmall: style(28, FontWeight.w800, letterSpacing: -0.56),
      headlineLarge: style(28, FontWeight.w800),
      headlineMedium: style(28, FontWeight.w800, height: 1.2),
      headlineSmall: style(
        26,
        FontWeight.w800,
        letterSpacing: -0.52,
        height: 1.2,
      ),
      titleLarge: style(22, FontWeight.w800, features: _tabular, height: 1.2),
      titleMedium: style(17, FontWeight.w800, height: 1.3),
      titleSmall: style(15, FontWeight.w700, height: 1.3),
      bodyLarge: style(14, FontWeight.w400, height: 1.45),
      bodyMedium: style(14, FontWeight.w400, height: 1.45),
      bodySmall: style(12.5, FontWeight.w500, color: secondary, height: 1.35),
      labelLarge: style(15, FontWeight.w700),
      labelMedium: style(13, FontWeight.w700),
      labelSmall: style(
        12,
        FontWeight.w700,
        letterSpacing: 0.72,
        color: secondary,
      ),
    );
  }
}

extension AppTextStyles on TextTheme {
  TextStyle get loginTitle => headlineMedium!;
  TextStyle get display => headlineSmall!;
  TextStyle get value => titleLarge!;
  TextStyle get screenTitle => titleMedium!;
  TextStyle get item => titleSmall!;
  TextStyle get body => bodyMedium!;
  TextStyle get caption => bodySmall!;

  TextStyle get sectionLabel => labelSmall!;
}
