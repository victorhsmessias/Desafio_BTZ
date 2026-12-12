import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';

void main() {
  setUpAll(() => initializeDateFormatting(Formatters.locale));

  final local = DateTime(2026, 12, 3, 14, 5);

  test('data no padrão dd/MM/yyyy', () {
    expect(Formatters.date(local), '03/12/2026');
  });

  test('data e hora em 24 horas', () {
    expect(Formatters.dateTime(local), '03/12/2026 14:05');
    expect(Formatters.time(DateTime(2026, 12, 3, 23, 59)), '23:59');
  });

  test('horário UTC é exibido no fuso local', () {
    final utc = DateTime.utc(2026, 12, 3, 17, 30);
    final asLocal = utc.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');

    expect(Formatters.time(utc), '${two(asLocal.hour)}:${two(asLocal.minute)}');
  });

  test('valores em reais com milhar e negativos', () {
    String normalize(String s) => s.replaceAll(' ', ' ');

    expect(normalize(Formatters.cents(123456789)), 'R\$ 1.234.567,89');
    expect(normalize(Formatters.cents(-150)), contains('1,50'));
    expect(normalize(Formatters.cents(-150)), startsWith('-'));
  });

  group('tempo relativo', () {
    final now = DateTime(2026, 12, 11, 15, 30);

    test('menos de 1 hora em minutos', () {
      expect(Formatters.relative(now, now), 'agora');
      expect(
        Formatters.relative(now.subtract(const Duration(seconds: 59)), now),
        'agora',
      );
      expect(
        Formatters.relative(now.subtract(const Duration(minutes: 12)), now),
        'há 12 min',
      );
    });

    test('hoje e ontem com a hora', () {
      expect(
        Formatters.relative(DateTime(2026, 12, 11, 9, 14), now),
        'Hoje, 09:14',
      );
      expect(
        Formatters.relative(DateTime(2026, 12, 10, 18, 2), now),
        'Ontem, 18:02',
      );
    });

    test('dias anteriores só com a data', () {
      expect(Formatters.relative(DateTime(2026, 12, 2, 10), now), '02/12');
      expect(Formatters.relative(DateTime(2025, 12, 2, 10), now), '02/12/2025');
    });

    test('virada do dia: 23:50 de ontem às 00:20 ainda é minutos', () {
      final midnight = DateTime(2026, 12, 11, 0, 20);
      expect(
        Formatters.relative(DateTime(2026, 12, 10, 23, 50), midnight),
        'há 30 min',
      );
      expect(
        Formatters.relative(DateTime(2026, 12, 10, 22, 50), midnight),
        'Ontem, 22:50',
      );
    });

    test('momento da versão: só a hora hoje, com o dia nos outros dias', () {
      expect(Formatters.moment(DateTime(2026, 12, 11, 9, 5), now), '09:05');
      expect(
        Formatters.moment(DateTime(2026, 12, 10, 23, 59), now),
        '10/12, 23:59',
      );
      expect(
        Formatters.moment(DateTime(2025, 12, 11, 9, 5), now),
        '11/12/2025',
      );
    });

    test('cabeçalho de dia', () {
      expect(Formatters.dayHeader(DateTime(2026, 12, 11, 1), now), 'Hoje');
      expect(Formatters.dayHeader(DateTime(2026, 12, 10, 23), now), 'Ontem');
      expect(Formatters.dayHeader(DateTime(2026, 11, 30), now), '30/11');
    });

    test('"Atualizado há…"', () {
      expect(Formatters.elapsed(now, now), 'agora');
      expect(
        Formatters.elapsed(now.subtract(const Duration(minutes: 5)), now),
        'há 5 min',
      );
      expect(
        Formatters.elapsed(now.subtract(const Duration(hours: 3)), now),
        'há 3 h',
      );
    });

    test('criado em', () {
      expect(
        Formatters.created(DateTime(2026, 12, 11, 14, 32), now),
        'Criado hoje, 14:32',
      );
      expect(
        Formatters.created(DateTime(2026, 12, 10, 9, 5), now),
        'Criado ontem, 09:05',
      );
      expect(
        Formatters.created(DateTime(2026, 12, 2, 16, 45), now),
        'Criado em 02/12, 16:45',
      );
    });
  });
}
