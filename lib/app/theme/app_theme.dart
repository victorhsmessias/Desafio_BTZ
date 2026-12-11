import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_palette.dart';
import 'app_spacing.dart';
import 'app_typography.dart';

/// Temas Material 3 com os tokens do design system.
abstract final class AppTheme {
  static ThemeData light() => _build(
    scheme: const ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.primary,
      onPrimary: AppColors.onPrimary,
      primaryContainer: AppColors.sentBg,
      onPrimaryContainer: AppColors.primary,
      secondary: AppColors.primary,
      onSecondary: AppColors.onPrimary,
      tertiary: AppColors.brand,
      onTertiary: AppColors.onPrimary,
      error: AppColors.conflictFg,
      onError: AppColors.onPrimary,
      errorContainer: AppColors.errorBg,
      onErrorContainer: AppColors.errorFg,
      surface: AppColors.surface,
      onSurface: AppColors.text,
      onSurfaceVariant: AppColors.textSecondary,
      surfaceContainerLowest: AppColors.surface,
      surfaceContainerLow: AppColors.background,
      surfaceContainer: AppColors.background,
      surfaceContainerHigh: AppColors.divider,
      surfaceContainerHighest: AppColors.border,
      outline: AppColors.inputBorder,
      outlineVariant: AppColors.border,
      inverseSurface: AppColors.snackbar,
      onInverseSurface: AppColors.surface,
      inversePrimary: AppColors.darkPrimary,
      shadow: AppColors.text,
      scrim: AppColors.text,
    ),
    palette: AppPalette.light,
    background: AppColors.background,
  );

  static ThemeData dark() => _build(
    scheme: const ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.darkPrimary,
      onPrimary: AppColors.darkOnPrimary,
      primaryContainer: AppColors.darkInfoBg,
      onPrimaryContainer: AppColors.darkPrimary,
      secondary: AppColors.darkPrimary,
      onSecondary: AppColors.darkOnPrimary,
      tertiary: AppColors.brand,
      onTertiary: AppColors.onPrimary,
      error: AppColors.darkConflictFg,
      onError: AppColors.darkOnPrimary,
      errorContainer: AppColors.darkConflictBg,
      onErrorContainer: AppColors.darkConflictFg,
      surface: AppColors.darkSurface,
      onSurface: AppColors.darkText,
      onSurfaceVariant: AppColors.darkTextSecondary,
      surfaceContainerLowest: AppColors.darkBackground,
      surfaceContainerLow: AppColors.darkBackground,
      surfaceContainer: AppColors.darkSurface,
      surfaceContainerHigh: AppColors.darkBorder,
      surfaceContainerHighest: AppColors.darkBorder,
      outline: AppColors.darkBorder,
      outlineVariant: AppColors.darkBorder,
      inverseSurface: AppColors.darkSnackbar,
      onInverseSurface: AppColors.darkOnPrimary,
      inversePrimary: AppColors.primary,
      shadow: AppColors.darkBackground,
      scrim: AppColors.darkBackground,
    ),
    palette: AppPalette.dark,
    background: AppColors.darkBackground,
  );

  static ThemeData _build({
    required ColorScheme scheme,
    required AppPalette palette,
    required Color background,
  }) {
    final textTheme = AppTypography.textTheme(
      text: scheme.onSurface,
      secondary: palette.textSecondary,
    );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.button),
    );
    const buttonSize = Size(AppSizes.minTouch, AppSizes.button);

    OutlineInputBorder fieldBorder(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      fontFamily: AppTypography.fontFamily,
      textTheme: textTheme,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      dividerColor: palette.divider,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      extensions: [palette],
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.screenTitle,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style:
            FilledButton.styleFrom(
              backgroundColor: scheme.primary,
              foregroundColor: scheme.onPrimary,
              minimumSize: buttonSize,
              shape: buttonShape,
              textStyle: textTheme.labelLarge,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
            ).copyWith(
              overlayColor: WidgetStatePropertyAll(
                palette.primaryPressed.withValues(alpha: 0.4),
              ),
            ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.primary,
          backgroundColor: scheme.surface,
          minimumSize: buttonSize,
          shape: buttonShape,
          side: BorderSide(color: palette.border, width: 1.5),
          textStyle: textTheme.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          minimumSize: const Size(AppSizes.minTouch, AppSizes.minTouch),
          textStyle: textTheme.labelLarge,
          shape: buttonShape,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(AppSizes.minTouch, AppSizes.minTouch),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 6,
        highlightElevation: 2,
        extendedSizeConstraints: const BoxConstraints.tightFor(
          height: AppSizes.fabExtended,
        ),
        extendedTextStyle: textTheme.labelLarge,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.fab),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        hintStyle: textTheme.body.copyWith(color: palette.textSecondary),
        labelStyle: textTheme.body.copyWith(color: palette.label),
        floatingLabelStyle: textTheme.body.copyWith(color: scheme.primary),
        prefixIconColor: palette.textSecondary,
        suffixIconColor: palette.textSecondary,
        border: fieldBorder(palette.inputBorder),
        enabledBorder: fieldBorder(palette.inputBorder),
        focusedBorder: fieldBorder(scheme.primary, 2),
        errorBorder: fieldBorder(scheme.error),
        focusedErrorBorder: fieldBorder(scheme.error, 2),
        disabledBorder: fieldBorder(palette.divider),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: palette.border),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: palette.statusDraft.background,
        labelStyle: textTheme.labelMedium?.copyWith(
          color: palette.statusDraft.foreground,
        ),
        side: BorderSide.none,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.screenTitle,
        contentTextStyle: textTheme.body,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.snackbar,
        contentTextStyle: textTheme.body.copyWith(
          color: scheme.onInverseSurface,
        ),
        actionTextColor: scheme.inversePrimary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.button),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: palette.divider,
        thickness: 1,
        space: 1,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
    );
  }
}
