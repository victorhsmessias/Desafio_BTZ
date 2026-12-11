import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// Par de cores de fundo e conteúdo (texto/ícone) de chips, badges e avisos.
@immutable
class ToneColors {
  const ToneColors({
    required this.background,
    required this.foreground,
    this.border,
  });

  final Color background;
  final Color foreground;
  final Color? border;

  static ToneColors lerp(ToneColors a, ToneColors b, double t) => ToneColors(
    background: Color.lerp(a.background, b.background, t)!,
    foreground: Color.lerp(a.foreground, b.foreground, t)!,
    border: Color.lerp(a.border, b.border, t),
  );

  @override
  bool operator ==(Object other) =>
      other is ToneColors &&
      other.background == background &&
      other.foreground == foreground &&
      other.border == border;

  @override
  int get hashCode => Object.hash(background, foreground, border);
}

/// Cores semânticas que o `ColorScheme` não cobre.
///
/// Status do pedido usa [statusDraft]/[statusSent]/[statusInvoiced] (neutros);
/// sincronização usa [syncSynced]/[syncPending]/[syncConflict] (coloridos).
/// As duas famílias nunca se misturam.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.brand,
    required this.primaryPressed,
    required this.textSecondary,
    required this.label,
    required this.border,
    required this.divider,
    required this.inputBorder,
    required this.inputBorderLogin,
    required this.offlineBar,
    required this.onOfflineBar,
    required this.snackbar,
    required this.pendingCounter,
    required this.syncSynced,
    required this.syncPending,
    required this.syncConflict,
    required this.statusDraft,
    required this.statusSent,
    required this.statusInvoiced,
    required this.noticeInfo,
    required this.noticeWarning,
    required this.noticeError,
    required this.diff,
  });

  final Color brand;
  final Color primaryPressed;
  final Color textSecondary;
  final Color label;
  final Color border;
  final Color divider;
  final Color inputBorder;
  final Color inputBorderLogin;
  final Color offlineBar;
  final Color onOfflineBar;
  final Color snackbar;
  final ToneColors pendingCounter;
  final ToneColors syncSynced;
  final ToneColors syncPending;
  final ToneColors syncConflict;
  final ToneColors statusDraft;
  final ToneColors statusSent;
  final ToneColors statusInvoiced;
  final ToneColors noticeInfo;
  final ToneColors noticeWarning;
  final ToneColors noticeError;

  /// Fundo das células alteradas na tela de conflito.
  final Color diff;

  static const light = AppPalette(
    brand: AppColors.brand,
    primaryPressed: AppColors.primaryDark,
    textSecondary: AppColors.textSecondary,
    label: AppColors.label,
    border: AppColors.border,
    divider: AppColors.divider,
    inputBorder: AppColors.inputBorder,
    inputBorderLogin: AppColors.inputBorderLogin,
    offlineBar: AppColors.offlineBar,
    onOfflineBar: AppColors.surface,
    snackbar: AppColors.snackbar,
    pendingCounter: ToneColors(
      background: AppColors.pendingCounter,
      foreground: AppColors.onPendingCounter,
    ),
    syncSynced: ToneColors(
      background: AppColors.syncedBg,
      foreground: AppColors.syncedFg,
    ),
    syncPending: ToneColors(
      background: AppColors.pendingBg,
      foreground: AppColors.pendingFg,
    ),
    syncConflict: ToneColors(
      background: AppColors.conflictBg,
      foreground: AppColors.conflictFg,
    ),
    statusDraft: ToneColors(
      background: AppColors.draftBg,
      foreground: AppColors.draftFg,
    ),
    statusSent: ToneColors(
      background: AppColors.sentBg,
      foreground: AppColors.sentFg,
    ),
    statusInvoiced: ToneColors(
      background: AppColors.invoicedBg,
      foreground: AppColors.invoicedFg,
    ),
    noticeInfo: ToneColors(
      background: AppColors.infoBg,
      foreground: AppColors.infoFg,
      border: AppColors.infoBorder,
    ),
    noticeWarning: ToneColors(
      background: AppColors.warningBg,
      foreground: AppColors.warningFg,
      border: AppColors.warningBorder,
    ),
    noticeError: ToneColors(
      background: AppColors.errorBg,
      foreground: AppColors.errorFg,
      border: AppColors.errorBorder,
    ),
    diff: AppColors.diffBg,
  );

  static const dark = AppPalette(
    brand: AppColors.brand,
    primaryPressed: AppColors.darkPrimaryPressed,
    textSecondary: AppColors.darkTextSecondary,
    label: AppColors.darkNeutralChipFg,
    border: AppColors.darkBorder,
    divider: AppColors.darkBorder,
    inputBorder: AppColors.darkBorder,
    inputBorderLogin: AppColors.darkBorder,
    offlineBar: AppColors.darkOfflineBar,
    onOfflineBar: AppColors.darkText,
    snackbar: AppColors.darkSnackbar,
    pendingCounter: ToneColors(
      background: AppColors.pendingCounter,
      foreground: AppColors.onPendingCounter,
    ),
    syncSynced: ToneColors(
      background: AppColors.darkSyncedBg,
      foreground: AppColors.darkSyncedFg,
    ),
    syncPending: ToneColors(
      background: AppColors.darkPendingBg,
      foreground: AppColors.darkPendingFg,
    ),
    syncConflict: ToneColors(
      background: AppColors.darkConflictBg,
      foreground: AppColors.darkConflictFg,
    ),
    statusDraft: ToneColors(
      background: AppColors.darkNeutralChipBg,
      foreground: AppColors.darkNeutralChipFg,
    ),
    statusSent: ToneColors(
      background: AppColors.darkInfoBg,
      foreground: AppColors.darkPrimary,
    ),
    statusInvoiced: ToneColors(
      background: AppColors.darkPrimary,
      foreground: AppColors.darkOnPrimary,
    ),
    noticeInfo: ToneColors(
      background: AppColors.darkInfoBg,
      foreground: AppColors.darkPrimary,
      border: AppColors.darkInfoBorder,
    ),
    noticeWarning: ToneColors(
      background: AppColors.darkPendingBg,
      foreground: AppColors.darkPendingFg,
      border: AppColors.darkWarningBorder,
    ),
    noticeError: ToneColors(
      background: AppColors.darkConflictBg,
      foreground: AppColors.darkConflictFg,
      border: AppColors.darkErrorBorder,
    ),
    diff: AppColors.darkDiffBg,
  );

  @override
  AppPalette copyWith({
    Color? brand,
    Color? primaryPressed,
    Color? textSecondary,
    Color? label,
    Color? border,
    Color? divider,
    Color? inputBorder,
    Color? inputBorderLogin,
    Color? offlineBar,
    Color? onOfflineBar,
    Color? snackbar,
    ToneColors? pendingCounter,
    ToneColors? syncSynced,
    ToneColors? syncPending,
    ToneColors? syncConflict,
    ToneColors? statusDraft,
    ToneColors? statusSent,
    ToneColors? statusInvoiced,
    ToneColors? noticeInfo,
    ToneColors? noticeWarning,
    ToneColors? noticeError,
    Color? diff,
  }) {
    return AppPalette(
      brand: brand ?? this.brand,
      primaryPressed: primaryPressed ?? this.primaryPressed,
      textSecondary: textSecondary ?? this.textSecondary,
      label: label ?? this.label,
      border: border ?? this.border,
      divider: divider ?? this.divider,
      inputBorder: inputBorder ?? this.inputBorder,
      inputBorderLogin: inputBorderLogin ?? this.inputBorderLogin,
      offlineBar: offlineBar ?? this.offlineBar,
      onOfflineBar: onOfflineBar ?? this.onOfflineBar,
      snackbar: snackbar ?? this.snackbar,
      pendingCounter: pendingCounter ?? this.pendingCounter,
      syncSynced: syncSynced ?? this.syncSynced,
      syncPending: syncPending ?? this.syncPending,
      syncConflict: syncConflict ?? this.syncConflict,
      statusDraft: statusDraft ?? this.statusDraft,
      statusSent: statusSent ?? this.statusSent,
      statusInvoiced: statusInvoiced ?? this.statusInvoiced,
      noticeInfo: noticeInfo ?? this.noticeInfo,
      noticeWarning: noticeWarning ?? this.noticeWarning,
      noticeError: noticeError ?? this.noticeError,
      diff: diff ?? this.diff,
    );
  }

  @override
  AppPalette lerp(covariant AppPalette? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    ToneColors tone(ToneColors a, ToneColors b) => ToneColors.lerp(a, b, t);
    return AppPalette(
      brand: c(brand, other.brand),
      primaryPressed: c(primaryPressed, other.primaryPressed),
      textSecondary: c(textSecondary, other.textSecondary),
      label: c(label, other.label),
      border: c(border, other.border),
      divider: c(divider, other.divider),
      inputBorder: c(inputBorder, other.inputBorder),
      inputBorderLogin: c(inputBorderLogin, other.inputBorderLogin),
      offlineBar: c(offlineBar, other.offlineBar),
      onOfflineBar: c(onOfflineBar, other.onOfflineBar),
      snackbar: c(snackbar, other.snackbar),
      pendingCounter: tone(pendingCounter, other.pendingCounter),
      syncSynced: tone(syncSynced, other.syncSynced),
      syncPending: tone(syncPending, other.syncPending),
      syncConflict: tone(syncConflict, other.syncConflict),
      statusDraft: tone(statusDraft, other.statusDraft),
      statusSent: tone(statusSent, other.statusSent),
      statusInvoiced: tone(statusInvoiced, other.statusInvoiced),
      noticeInfo: tone(noticeInfo, other.noticeInfo),
      noticeWarning: tone(noticeWarning, other.noticeWarning),
      noticeError: tone(noticeError, other.noticeError),
      diff: c(diff, other.diff),
    );
  }
}

extension AppPaletteContext on BuildContext {
  /// Cores semânticas do tema atual.
  AppPalette get palette => Theme.of(this).extension<AppPalette>()!;
}
