import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_failures.dart';

void main() {
  group('OrderValidationException.fromFieldErrors', () {
    test('items.3.quantity vai para o item 3', () {
      final error = OrderValidationException.fromFieldErrors({
        'items.3.quantity': ['A quantidade deve ser no máximo 9999.'],
      });

      expect(error.items, {
        3: ['A quantidade deve ser no máximo 9999.'],
      });
      expect(error.customer, isEmpty);
      expect(error.notes, isEmpty);
      expect(error.general, isEmpty);
    });

    test('vários erros do mesmo item são agrupados pelo índice', () {
      final error = OrderValidationException.fromFieldErrors({
        'items.0.product_uuid': ['Produto inativo.'],
        'items.0.quantity': ['Quantidade inválida.'],
        'items.12': ['Item inválido.'],
      });

      expect(error.items[0], ['Produto inativo.', 'Quantidade inválida.']);
      expect(error.items[12], ['Item inválido.']);
      expect(error.general, isEmpty);
    });

    test('customer_uuid vai para o cliente', () {
      final error = OrderValidationException.fromFieldErrors({
        'customer_uuid': ['O cliente é obrigatório.'],
      });

      expect(error.customer, ['O cliente é obrigatório.']);
      expect(error.items, isEmpty);
      expect(error.general, isEmpty);
    });

    test('notes vai para a observação', () {
      final error = OrderValidationException.fromFieldErrors({
        'notes': ['A observação deve ter no máximo 1000 caracteres.'],
      });

      expect(error.notes, ['A observação deve ter no máximo 1000 caracteres.']);
      expect(error.general, isEmpty);
    });

    test('chave sem índice (items) ou desconhecida vai para general', () {
      final error = OrderValidationException.fromFieldErrors({
        'items': ['O pedido precisa de ao menos um item.'],
        'items.abc': ['Formato inesperado.'],
        'version': ['A versão é obrigatória.'],
      });

      expect(error.items, isEmpty);
      expect(
        error.general,
        unorderedEquals([
          'O pedido precisa de ao menos um item.',
          'Formato inesperado.',
          'A versão é obrigatória.',
        ]),
      );
    });

    test('guarda a mensagem da API e devolve listas imutáveis', () {
      final error = OrderValidationException.fromFieldErrors({
        'customer_uuid': ['x'],
      }, message: 'Dados inválidos.');

      expect(error.message, 'Dados inválidos.');
      expect(() => error.customer.add('y'), throwsUnsupportedError);
      expect(() => error.items[1] = const [], throwsUnsupportedError);
    });

    test('sem erros fica tudo vazio', () {
      final error = OrderValidationException.fromFieldErrors(const {});

      expect(error.customer, isEmpty);
      expect(error.notes, isEmpty);
      expect(error.items, isEmpty);
      expect(error.general, isEmpty);
    });
  });
}
