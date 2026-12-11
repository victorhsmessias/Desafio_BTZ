import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pedidos_em_campo/app/theme/app_palette.dart';
import 'package:pedidos_em_campo/app/theme/app_spacing.dart';
import 'package:pedidos_em_campo/app/theme/app_theme.dart';
import 'package:pedidos_em_campo/app/theme/app_typography.dart';

void main() {
  for (final (name, theme) in [
    ('claro', AppTheme.light()),
    ('escuro', AppTheme.dark()),
  ]) {
    group('tema $name', () {
      test('usa Manrope e tem a paleta semântica', () {
        expect(theme.textTheme.body.fontFamily, AppTypography.fontFamily);
        expect(theme.extension<AppPalette>(), isNotNull);
        expect(theme.useMaterial3, isTrue);
      });

      test('tipografia do DESIGN.md', () {
        expect(theme.textTheme.display.fontSize, 26);
        expect(theme.textTheme.display.fontWeight, FontWeight.w800);
        expect(
          theme.textTheme.value.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );
        expect(theme.textTheme.caption.fontSize, 12.5);
        expect(theme.textTheme.sectionLabel.fontWeight, FontWeight.w700);
      });

      test('botões com 52 de altura e raio 14', () {
        final style = theme.filledButtonTheme.style!;
        expect(style.minimumSize!.resolve({})!.height, AppSizes.button);
        final shape = style.shape!.resolve({})! as RoundedRectangleBorder;
        expect(shape.borderRadius, BorderRadius.circular(AppRadius.button));
      });
    });
  }

  test('cores do tema claro batem com o DESIGN.md', () {
    final theme = AppTheme.light();
    final palette = theme.extension<AppPalette>()!;
    expect(theme.colorScheme.primary, const Color(0xFF24216E));
    expect(theme.scaffoldBackgroundColor, const Color(0xFFF4F5FA));
    expect(palette.syncPending.background, const Color(0xFFFFF0D4));
    expect(palette.syncConflict.foreground, const Color(0xFFA3221A));
    expect(palette.statusInvoiced.background, const Color(0xFF24216E));
  });

  test('a paleta interpola entre claro e escuro', () {
    final mid = AppPalette.light.lerp(AppPalette.dark, 0.5);
    expect(
      mid.syncSynced.background,
      isNot(AppPalette.light.syncSynced.background),
    );
    expect(
      AppPalette.light.lerp(AppPalette.dark, 0).syncSynced,
      AppPalette.light.syncSynced,
    );
  });
}
