import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';
import 'package:pedidos_em_campo/core/utils/money.dart';

void main() {
  group('Money.parseCents', () {
    test('converte o texto da API em centavos', () {
      expect(Money.parseCents('18.90'), 1890);
      expect(Money.parseCents('0.01'), 1);
      expect(Money.parseCents('50.85'), 5085);
      expect(Money.parseCents('99999999.99'), 9999999999);
    });

    test('aceita inteiro, uma casa e espaços', () {
      expect(Money.parseCents('10'), 1000);
      expect(Money.parseCents('1234.5'), 123450);
      expect(Money.parseCents(' 7.00 '), 700);
    });

    test('aceita números vindos do JSON sem erro de ponto flutuante', () {
      expect(Money.parseCents(18.9), 1890);
      expect(Money.parseCents(0.29), 29);
      expect(Money.parseCents(5), 500);
    });

    test('rejeita entradas inválidas', () {
      for (final value in <Object?>[
        '',
        'abc',
        '1,50',
        '1.234',
        '18.',
        null,
        double.nan,
      ]) {
        expect(
          () => Money.parseCents(value),
          throwsFormatException,
          reason: '$value',
        );
      }
    });
  });

  group('Money.toApi', () {
    test('converte centavos no texto da API', () {
      expect(Money.toApi(1890), '18.90');
      expect(Money.toApi(5), '0.05');
      expect(Money.toApi(100000), '1000.00');
      expect(Money.toApi(-150), '-1.50');
    });

    test('ida e volta preserva o valor', () {
      for (final cents in [0, 1, 99, 100, 1890, 123456789]) {
        expect(Money.parseCents(Money.toApi(cents)), cents);
      }
    });
  });

  group('Formatters.cents', () {
    // O intl usa espaço não separável entre o símbolo e o valor.
    String normalize(String s) => s.replaceAll(' ', ' ');

    test('formata em reais no padrão pt_BR', () {
      expect(normalize(Formatters.cents(128450)), 'R\$ 1.284,50');
      expect(normalize(Formatters.cents(5)), 'R\$ 0,05');
      expect(normalize(Formatters.cents(0)), 'R\$ 0,00');
    });
  });
}
