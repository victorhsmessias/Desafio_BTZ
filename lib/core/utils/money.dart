/// Converte sobre o texto, sem passar por `double`, para não acumular erro de
/// ponto flutuante.
abstract final class Money {
  static final _pattern = RegExp(r'^(-)?(\d+)(?:\.(\d{1,2}))?$');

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
    if ((double.parse(fixed) - value).abs() > 1e-9) {
      throw FormatException('Valor monetário com mais de 2 casas', value);
    }
    return fixed;
  }
}
