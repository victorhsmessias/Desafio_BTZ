import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

void main() {
  test('fromApi converte os valores da API', () {
    expect(OrderStatus.fromApi('draft'), OrderStatus.draft);
    expect(OrderStatus.fromApi('sent'), OrderStatus.sent);
    expect(OrderStatus.fromApi('invoiced'), OrderStatus.invoiced);
  });

  test('fromApi lança FormatException para status desconhecido', () {
    for (final value in ['', 'cancelled', 'rascunho']) {
      expect(
        () => OrderStatus.fromApi(value),
        throwsFormatException,
        reason: value,
      );
    }
  });

  test('apiValue faz ida e volta com fromApi', () {
    for (final status in OrderStatus.values) {
      expect(OrderStatus.fromApi(status.apiValue), status);
    }
  });

  test('só rascunho pode ser editado ou excluído', () {
    expect(OrderStatus.draft.isEditable, isTrue);
    expect(OrderStatus.sent.isEditable, isFalse);
    expect(OrderStatus.invoiced.isEditable, isFalse);
  });

  test('rótulos em pt-BR para o chip de status', () {
    expect(OrderStatus.draft.label, 'Rascunho');
    expect(OrderStatus.sent.label, 'Enviado');
    expect(OrderStatus.invoiced.label, 'Faturado');
  });
}
