import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/features/orders/data/models/conflict_snapshot.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

import '../../../../helpers/order_fixtures.dart';

void main() {
  Order domain(OrderDto dto) =>
      dto.toDomain(localId: 'local-1', ownerUserUuid: 'user-1');

  test('pedido com itens e erros: ida e volta sem perder nada', () {
    final order = orderDto(
      1,
      status: OrderStatus.sent,
      version: 7,
      totalCents: 27072,
      items: const [coffee, sugar],
    );
    const errors = {
      'items.0.quantity': ['Quantidade inválida.', 'Outro erro.'],
      'notes': ['Longa demais.'],
    };

    final decoded = ConflictSnapshot.decode(
      ConflictSnapshot(order: order, fieldErrors: errors).encode(),
    );

    expect(domain(decoded.order!), domain(order));
    expect(decoded.fieldErrors, errors);
  });

  test('os valores vão como texto, no formato da API', () {
    final json = orderDto(1, totalCents: 1805, items: const [coffee]).toJson();

    expect(json['total'], '18.05');
    final item = (json['items']! as List).single as Map<String, Object?>;
    expect(item['unit_price'], '18.90');
    expect(item['total'], '226.80');
  });

  test('pedido sem itens, vendedor, documento e observação', () {
    final order = OrderDto(
      uuid: 'srv-1',
      status: OrderStatus.draft,
      customer: const OrderCustomer(uuid: 'cust-1', name: 'Cliente'),
      totalCents: 5,
      version: 1,
      createdAt: fixtureBase,
      updatedAt: fixtureBase,
    );

    final decoded = ConflictSnapshot.decode(
      ConflictSnapshot(order: order).encode(),
    );

    expect(domain(decoded.order!), domain(order));
    expect(decoded.order!.items, isNull);
    expect(decoded.fieldErrors, isEmpty);
  });

  test('lista de itens vazia é diferente de itens não baixados', () {
    final decoded = ConflictSnapshot.decode(
      ConflictSnapshot(order: orderDto(1, items: const [])).encode(),
    );

    expect(decoded.order!.items, isEmpty);
  });

  test('só os erros, sem pedido no servidor, e coluna nula', () {
    final onlyErrors = ConflictSnapshot.decode(
      const ConflictSnapshot(
        fieldErrors: {
          'customer_uuid': ['Cliente inválido.'],
        },
      ).encode(),
    );
    final empty = ConflictSnapshot.decode(null);

    expect(onlyErrors.order, isNull);
    expect(onlyErrors.fieldErrors.keys, ['customer_uuid']);
    expect(empty.order, isNull);
    expect(empty.fieldErrors, isEmpty);
  });
}
