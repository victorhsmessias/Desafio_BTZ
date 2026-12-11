import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

void main() {
  final summaryJson = <String, dynamic>{
    'uuid': 'srv-1',
    'status': 'sent',
    'customer': {
      'uuid': 'cust-1',
      'name': 'Mercado Bom',
      'document': '11.222.333/0001-81',
    },
    'seller': {'uuid': 'seller-1', 'name': 'Bia Vendedora'},
    'notes': null,
    'total': '50.85',
    'version': 3,
    'created_at': '2026-12-03T14:30:00-03:00',
    'updated_at': '2026-12-03T15:00:00-03:00',
  };

  test('resumo da lista: total em centavos e sem itens', () {
    final dto = OrderDto.fromJson(summaryJson);
    final order = dto.toDomain(localId: 'local-1', ownerUserUuid: 'user-1');

    expect(order.localId, 'local-1');
    expect(order.serverUuid, 'srv-1');
    expect(order.status, OrderStatus.sent);
    expect(order.totalCents, 5085);
    expect(order.version, 3);
    expect(order.customer.document, '11.222.333/0001-81');
    expect(order.seller?.name, 'Bia Vendedora');
    expect(order.notes, isNull);
    expect(order.itemsLoaded, isFalse);
    expect(order.items, isEmpty);
    expect(order.createdAt, DateTime.utc(2026, 12, 3, 17, 30));
  });

  test('detalhe: itens com preço em centavos', () {
    final dto = OrderDto.fromJson({
      ...summaryJson,
      'items': [
        {
          'product_uuid': 'prod-1',
          'product_name': 'Café',
          'quantity': 2,
          'unit_price': '18.90',
          'total': '37.80',
          'position': 1,
        },
        {
          'product_uuid': 'prod-2',
          'product_name': 'Açúcar',
          'quantity': 1,
          'unit_price': '13.05',
          'total': '13.05',
          'position': 2,
        },
      ],
    });
    final order = dto.toDomain(localId: 'local-1', ownerUserUuid: 'user-1');

    expect(order.itemsLoaded, isTrue);
    expect(order.items.map((i) => i.unitPriceCents), [1890, 1305]);
    expect(order.items.first.totalCents, 3780);
    expect(
      order.items.fold<int>(0, (sum, i) => sum + i.totalCents),
      order.totalCents,
    );
  });

  test('detalhe com lista de itens vazia conta como itens carregados', () {
    final order = OrderDto.fromJson({...summaryJson, 'items': <dynamic>[]})
        .toDomain(localId: 'local-1', ownerUserUuid: 'user-1');

    expect(order.itemsLoaded, isTrue);
    expect(order.items, isEmpty);
  });

  test('pedido sem vendedor e cliente sem documento', () {
    final order = OrderDto.fromJson({
      ...summaryJson,
      'seller': null,
      'customer': {'uuid': 'cust-1', 'name': 'Mercado Bom', 'document': null},
      'notes': 'Entregar pela manhã',
    }).toDomain(localId: 'local-1', ownerUserUuid: 'user-1');

    expect(order.seller, isNull);
    expect(order.customer.document, isNull);
    expect(order.notes, 'Entregar pela manhã');
    expect(order.ownerUserUuid, 'user-1');
  });

  test('status desconhecido falha na borda', () {
    expect(
      () => OrderDto.fromJson({...summaryJson, 'status': 'cancelled'}),
      throwsFormatException,
    );
  });
}
