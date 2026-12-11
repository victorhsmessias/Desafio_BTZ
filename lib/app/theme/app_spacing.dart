/// Escala de espaçamento: 4 · 8 · 12 · 16 · 24 · 32.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  /// Padding lateral das telas.
  static const double screen = 16;

  /// Padding lateral da tela de login.
  static const double screenLogin = 28;
}

/// Raios de canto.
abstract final class AppRadius {
  static const double chip = 8;
  static const double button = 14;
  static const double field = 14;
  static const double fieldLogin = 10;
  static const double card = 16;
  static const double fab = 18;
  static const double sheet = 28;

  /// Quadradinho vermelho da marca.
  static const double brandMark = 3;
}

/// Alturas e áreas de toque.
abstract final class AppSizes {
  static const double button = 52;
  static const double fabExtended = 56;
  static const double minTouch = 44;

  /// Lado do quadradinho vermelho da marca.
  static const double brandMark = 12;
}
