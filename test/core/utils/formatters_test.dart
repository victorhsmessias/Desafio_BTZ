import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';

void main() {
  setUpAll(() => initializeDateFormatting(Formatters.locale));

  // Datas locais: os formatadores convertem para o fuso do aparelho.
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
}
