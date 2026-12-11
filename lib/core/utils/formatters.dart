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

  /// `03/12`.
  static String dayMonth(DateTime value) =>
      DateFormat('dd/MM', locale).format(value.toLocal());

  /// Quando algo aconteceu, relativo a [now] (horário local):
  /// `agora`, `há 12 min`, `Hoje, 09:14`, `Ontem, 18:02`, `02/12` (mesmo
  /// ano) ou `02/12/2025`.
  static String relative(DateTime value, DateTime now) {
    final local = value.toLocal();
    final current = now.toLocal();
    final elapsed = current.difference(local);
    if (!elapsed.isNegative && elapsed < const Duration(hours: 1)) {
      final minutes = elapsed.inMinutes;
      return minutes < 1 ? 'agora' : 'há $minutes min';
    }
    final days = _daysBetween(local, current);
    if (days == 0) return 'Hoje, ${time(local)}';
    if (days == 1) return 'Ontem, ${time(local)}';
    return local.year == current.year ? dayMonth(local) : date(local);
  }

  /// "Atualizado há…": `agora`, `há 5 min`, `há 2 h` ou a data/hora.
  static String elapsed(DateTime value, DateTime now) {
    final diff = now.difference(value);
    if (diff.isNegative || diff < const Duration(minutes: 1)) return 'agora';
    if (diff < const Duration(hours: 1)) return 'há ${diff.inMinutes} min';
    if (diff < const Duration(hours: 24)) return 'há ${diff.inHours} h';
    return 'em ${dateTime(value)}';
  }

  /// Cabeçalho de seção da lista: `Hoje`, `Ontem` ou `02/12` (`02/12/2025`
  /// em outro ano). O widget põe em maiúsculas.
  static String dayHeader(DateTime value, DateTime now) {
    final local = value.toLocal();
    final current = now.toLocal();
    final days = _daysBetween(local, current);
    if (days == 0) return 'Hoje';
    if (days == 1) return 'Ontem';
    return local.year == current.year ? dayMonth(local) : date(local);
  }

  /// `Criado hoje, 14:32`, `Criado ontem, 09:10` ou `Criado em 02/12, 16:45`.
  static String created(DateTime value, DateTime now) {
    final day = switch (dayHeader(value, now)) {
      'Hoje' => 'hoje',
      'Ontem' => 'ontem',
      final other => 'em $other',
    };
    return 'Criado $day, ${time(value)}';
  }

  /// Dias de calendário entre [from] e [to] (ignora o horário e o horário
  /// de verão, comparando as datas em UTC).
  static int _daysBetween(DateTime from, DateTime to) {
    final a = DateTime.utc(from.year, from.month, from.day);
    final b = DateTime.utc(to.year, to.month, to.day);
    return b.difference(a).inDays;
  }
}
