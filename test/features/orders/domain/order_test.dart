import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_item.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

void main() {
  final now = DateTime.utc(2026, 12, 3, 17, 30);

  const cafe = OrderItem(
    productUuid: 'prod-1',
    productName: 'Café Torrado 500g',
    quantity: 2,
    unitPriceCents: 1890,
    totalCents: 3780,
    position: 1,
  );

  Order draft({List<OrderItem> items = const [cafe]}) => Order(
    localId: 'local-1',
    ownerUserUuid: 'user-1',
    status: OrderStatus.draft,
    customer: const OrderCustomer(
      uuid: 'cust-1',
      name: 'Mercado Bom Preço Ltda',
      document: '11.222.333/0001-81',
    ),
    totalCents: 3780,
    createdAt: now,
    updatedAt: now,
    itemsLoaded: true,
    items: items,
  );

  group('OrderItem', () {
    test('igualdade e hashCode por valor', () {
      final copy = cafe.copyWith();

      expect(copy, cafe);
      expect(copy.hashCode, cafe.hashCode);
      expect(cafe.copyWith(quantity: 3), isNot(cafe));
    });

    test('copyWith troca só os campos informados', () {
      final changed = cafe.copyWith(quantity: 3, totalCents: 5670);

      expect(changed.quantity, 3);
      expect(changed.totalCents, 5670);
      expect(changed.productUuid, cafe.productUuid);
      expect(changed.productName, cafe.productName);
      expect(changed.unitPriceCents, cafe.unitPriceCents);
      expect(changed.position, cafe.position);
    });

    test('limites de quantidade do SPEC (1 a 9999)', () {
      expect(OrderItem.minQuantity, 1);
      expect(OrderItem.maxQuantity, 9999);
    });
  });

  group('Order', () {
    test('pedido criado offline não está sincronizado até ter server_uuid', () {
      final local = draft();

      expect(local.serverUuid, isNull);
      expect(local.version, isNull);
      expect(local.existsOnServer, isFalse);
      expect(
        local.copyWith(serverUuid: 'srv-1', version: 1).existsOnServer,
        isTrue,
      );
    });

    test(
      'igualdade compara os itens pelo conteúdo, não pela instância da lista',
      () {
        final a = draft(items: [cafe]);
        final b = draft(items: [cafe.copyWith()]);

        expect(a, b);
        expect(a.hashCode, b.hashCode);
      },
    );

    test('pedidos com itens diferentes não são iguais', () {
      expect(draft(), isNot(draft(items: [cafe.copyWith(quantity: 5)])));
      expect(draft(), isNot(draft(items: const [])));
      expect(draft(), isNot(draft(items: [cafe, cafe.copyWith(position: 2)])));
    });

    test('igualdade considera cliente, vendedor e datas', () {
      final base = draft();

      expect(
        base.copyWith(
          customer: const OrderCustomer(
            uuid: 'cust-1',
            name: 'Mercado Bom Preço Ltda',
          ),
        ),
        isNot(base),
      );
      expect(
        base.copyWith(
          seller: const OrderSeller(uuid: 'seller-1', name: 'Bia'),
        ),
        isNot(base),
      );
      expect(
        base.copyWith(updatedAt: now.add(const Duration(minutes: 1))),
        isNot(base),
      );
    });

    test('copyWith sem argumentos devolve um pedido igual', () {
      final base = draft().copyWith(
        serverUuid: 'srv-1',
        version: 2,
        notes: 'Entregar pela manhã',
        seller: const OrderSeller(uuid: 'seller-1', name: 'Bia Vendedora'),
      );

      expect(base.copyWith(), base);
    });

    test('copyWith troca só os campos informados', () {
      final base = draft();
      final sent = base.copyWith(status: OrderStatus.sent, version: 4);

      expect(sent.status, OrderStatus.sent);
      expect(sent.version, 4);
      expect(sent.localId, base.localId);
      expect(sent.customer, base.customer);
      expect(sent.items, base.items);
      expect(sent.totalCents, base.totalCents);
      expect(sent.itemsLoaded, isTrue);
    });

    test('copyWith aceita null explícito para limpar campos anuláveis', () {
      final synced = draft().copyWith(
        serverUuid: 'srv-1',
        version: 2,
        notes: 'Entregar pela manhã',
        seller: const OrderSeller(uuid: 'seller-1', name: 'Bia Vendedora'),
      );

      final cleared = synced.copyWith(
        serverUuid: null,
        version: null,
        notes: null,
        seller: null,
      );

      expect(cleared.serverUuid, isNull);
      expect(cleared.version, isNull);
      expect(cleared.notes, isNull);
      expect(cleared.seller, isNull);
      expect(cleared.existsOnServer, isFalse);
      expect(
        synced.copyWith(status: OrderStatus.sent).notes,
        'Entregar pela manhã',
      );
    });

    test('por padrão o resumo não tem itens carregados', () {
      final summary = Order(
        localId: 'local-2',
        ownerUserUuid: 'user-1',
        status: OrderStatus.sent,
        customer: const OrderCustomer(uuid: 'cust-1', name: 'Mercado'),
        totalCents: 0,
        createdAt: now,
        updatedAt: now,
      );

      expect(summary.itemsLoaded, isFalse);
      expect(summary.items, isEmpty);
    });

    test('limites do formulário do SPEC', () {
      expect(Order.maxItems, 100);
      expect(Order.maxNotesLength, 1000);
    });
  });

  group('OrderCustomer e OrderSeller', () {
    test('igualdade por valor, inclusive o documento opcional', () {
      const a = OrderCustomer(uuid: 'c', name: 'Mercado', document: '1');
      const b = OrderCustomer(uuid: 'c', name: 'Mercado', document: '1');

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(const OrderCustomer(uuid: 'c', name: 'Mercado')));
      expect(
        const OrderSeller(uuid: 's', name: 'Bia'),
        const OrderSeller(uuid: 's', name: 'Bia'),
      );
      expect(
        const OrderSeller(uuid: 's', name: 'Bia'),
        isNot(const OrderSeller(uuid: 's2', name: 'Bia')),
      );
    });
  });
}
