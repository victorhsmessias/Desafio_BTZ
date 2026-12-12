import 'package:intl/intl.dart';

abstract final class Formatters {
  static const locale = 'pt_BR';

  static final _currency = NumberFormat.currency(
    locale: locale,
    symbol: r'R$',
    decimalDigits: 2,
  );

  static String cents(int cents) => _currency.format(cents / 100);

  static String date(DateTime value) =>
      DateFormat('dd/MM/yyyy', locale).format(value.toLocal());

  static String dateTime(DateTime value) =>
      DateFormat('dd/MM/yyyy HH:mm', locale).format(value.toLocal());

  static String time(DateTime value) =>
      DateFormat('HH:mm', locale).format(value.toLocal());

  static String dayMonth(DateTime value) =>
      DateFormat('dd/MM', locale).format(value.toLocal());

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

  static String moment(DateTime value, DateTime now) {
    final local = value.toLocal();
    final current = now.toLocal();
    if (_daysBetween(local, current) == 0) return time(local);
    return local.year == current.year
        ? '${dayMonth(local)}, ${time(local)}'
        : date(local);
  }

  static String elapsed(DateTime value, DateTime now) {
    final diff = now.difference(value);
    if (diff.isNegative || diff < const Duration(minutes: 1)) return 'agora';
    if (diff < const Duration(hours: 1)) return 'há ${diff.inMinutes} min';
    if (diff < const Duration(hours: 24)) return 'há ${diff.inHours} h';
    return 'em ${dateTime(value)}';
  }

  static String dayHeader(DateTime value, DateTime now) {
    final local = value.toLocal();
    final current = now.toLocal();
    final days = _daysBetween(local, current);
    if (days == 0) return 'Hoje';
    if (days == 1) return 'Ontem';
    return local.year == current.year ? dayMonth(local) : date(local);
  }

  static String created(DateTime value, DateTime now) {
    final day = switch (dayHeader(value, now)) {
      'Hoje' => 'hoje',
      'Ontem' => 'ontem',
      final other => 'em $other',
    };
    return 'Criado $day, ${time(value)}';
  }

  static int _daysBetween(DateTime from, DateTime to) {
    final a = DateTime.utc(from.year, from.month, from.day);
    final b = DateTime.utc(to.year, to.month, to.day);
    return b.difference(a).inDays;
  }
}
