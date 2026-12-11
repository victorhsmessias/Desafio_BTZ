/// Conversão de dinheiro entre o texto da API (`"18.90"`) e centavos (`int`).
///
/// Sem `double` no caminho: a conversão é feita sobre o texto, para não
/// acumular erro de ponto flutuante.
abstract final class Money {
  static final _pattern = RegExp(r'^(-)?(\d+)(?:\.(\d{1,2}))?$');

  /// `"18.90"` → `1890`, `"10"` → `1000`, `"1234.5"` → `123450`.
  ///
  /// Aceita também números (`18.9`) vindos de JSON, convertidos pelo texto.
  /// Lança [FormatException] para entradas inválidas ou com mais de 2 casas.
  static int parseCents(Object? value) {
    final text = switch (value) {
      String s => s.trim(),
      int i => '$i',
      double d => _doubleToText(d),
      _ => throw FormatException('Valor monetário inválido', value),
    };
    final match = _pattern.firstMatch(text);
    if (match == null) {
      throw FormatException('Valor monetário inválido', value);
    }
    final negative = match.group(1) != null;
    final units = int.parse(match.group(2)!);
    final fraction = (match.group(3) ?? '').padRight(2, '0');
    final cents = units * 100 + int.parse(fraction);
    return negative ? -cents : cents;
  }

  /// `1890` → `"18.90"` (formato aceito pela API).
  static String toApi(int cents) {
    final sign = cents < 0 ? '-' : '';
    final abs = cents.abs();
    final units = abs ~/ 100;
    final fraction = (abs % 100).toString().padLeft(2, '0');
    return '$sign$units.$fraction';
  }

  static String _doubleToText(double value) {
    if (!value.isFinite) {
      throw FormatException('Valor monetário inválido', value);
    }
    final fixed = value.toStringAsFixed(2);
    // Garante que não havia mais de 2 casas significativas.
    if ((double.parse(fixed) - value).abs() > 1e-9) {
      throw FormatException('Valor monetário com mais de 2 casas', value);
    }
    return fixed;
  }
}
