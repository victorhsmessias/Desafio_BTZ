import 'package:intl/intl.dart';

/// Formatadores em pt_BR. Chame `initializeDateFormatting('pt_BR')` antes
/// de usar as funções de data (feito no `main`).
abstract final class Formatters {
  static const locale = 'pt_BR';

  static final _currency = NumberFormat.currency(
    locale: locale,
    symbol: r'R$',
    decimalDigits: 2,
  );

  /// `128450` → `"R$ 1.284,50"`.
  ///
  /// A divisão só acontece na exibição; cálculos ficam sempre em centavos.
  static String cents(int cents) => _currency.format(cents / 100);

  /// `03/12/2026`.
  static String date(DateTime value) =>
      DateFormat('dd/MM/yyyy', locale).format(value.toLocal());

  /// `03/12/2026 14:30`.
  static String dateTime(DateTime value) =>
      DateFormat('dd/MM/yyyy HH:mm', locale).format(value.toLocal());

  /// `14:30`.
  static String time(DateTime value) =>
      DateFormat('HH:mm', locale).format(value.toLocal());
}
