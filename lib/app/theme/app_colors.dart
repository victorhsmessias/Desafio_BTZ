import 'dart:ui';

/// Valores brutos das cores do design system (docs/design/DESIGN.md).
///
/// Use só dentro de `lib/app/theme/`. Widgets leem as cores pelo
/// `ColorScheme` do tema ou pela extensão `AppPalette` (`context.palette`).
abstract final class AppColors {
  // Tema claro: base
  static const primary = Color(0xFF24216E);
  static const primaryDark = Color(0xFF1A1854);
  static const brand = Color(0xFFE2262C);
  static const text = Color(0xFF15152B);
  static const textSecondary = Color(0xFF5A5E76);
  static const label = Color(0xFF2E3247);
  static const labelAlt = Color(0xFF3E4258);
  static const background = Color(0xFFF4F5FA);
  static const surface = Color(0xFFFFFFFF);
  static const border = Color(0xFFE4E6EF);
  static const divider = Color(0xFFEEF0F5);
  static const inputBorderLogin = Color(0xFFCDD1DE);
  static const inputBorder = Color(0xFFDADCE7);
  static const offlineBar = Color(0xFF2D2F45);
  static const snackbar = Color(0xFF15152B);
  static const pendingCounter = Color(0xFFFFB020);
  static const onPendingCounter = Color(0xFF3D2600);
  static const onPrimary = Color(0xFFFFFFFF);

  // Badges de sincronização (R7)
  static const syncedBg = Color(0xFFE3F3EA);
  static const syncedFg = Color(0xFF136B42);
  static const pendingBg = Color(0xFFFFF0D4);
  static const pendingFg = Color(0xFF7E4D00);
  static const conflictBg = Color(0xFFFCE5E3);
  static const conflictFg = Color(0xFFA3221A);

  // Chips de status do pedido
  static const draftBg = Color(0xFFEEF0F6);
  static const draftFg = Color(0xFF3E4258);
  static const sentBg = Color(0xFFE7E6F7);
  static const sentFg = Color(0xFF24216E);
  static const invoicedBg = Color(0xFF24216E);
  static const invoicedFg = Color(0xFFFFFFFF);

  // Avisos
  static const infoBg = Color(0xFFF1F2FA);
  static const infoBorder = Color(0xFFDCDFEF);
  static const infoFg = Color(0xFF24216E);
  static const warningBg = Color(0xFFFFF6E5);
  static const warningBorder = Color(0xFFF6DDA8);
  static const warningFg = Color(0xFF6B4100);
  static const errorBg = Color(0xFFFCE5E3);
  static const errorBorder = Color(0xFFF5C6C1);
  static const errorFg = Color(0xFF8C1D16);
  static const diffBg = Color(0xFFFFF4DE);

  // Tema escuro (prévia)
  static const darkBackground = Color(0xFF11122A);
  static const darkSurface = Color(0xFF1B1C38);
  static const darkBorder = Color(0xFF2A2C4A);
  static const darkText = Color(0xFFECEDF7);
  static const darkTextSecondary = Color(0xFFA6A9C3);
  static const darkPrimary = Color(0xFFB7B4FF);
  static const darkOnPrimary = Color(0xFF15152B);
  static const darkPrimaryPressed = Color(0xFF9C98F5);
  static const darkNeutralChipBg = Color(0xFF2A2C4A);
  static const darkNeutralChipFg = Color(0xFFD5D7EA);
  static const darkPendingBg = Color(0xFF3D2C0E);
  static const darkPendingFg = Color(0xFFFFC870);
  static const darkSyncedBg = Color(0xFF173A2A);
  static const darkSyncedFg = Color(0xFF7DDBA8);
  // Conflito no escuro: mesmo padrão (fundo escuro saturado, texto claro).
  static const darkConflictBg = Color(0xFF45191A);
  static const darkConflictFg = Color(0xFFFF9C94);
  static const darkInfoBg = Color(0xFF22234A);
  static const darkInfoBorder = Color(0xFF34366A);
  static const darkWarningBorder = Color(0xFF5C4317);
  static const darkErrorBorder = Color(0xFF6B2724);
  static const darkDiffBg = Color(0xFF3A2F14);
  static const darkOfflineBar = Color(0xFF2A2C4A);
  static const darkSnackbar = Color(0xFFECEDF7);
}
