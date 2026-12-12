import 'package:flutter/foundation.dart' show immutable, listEquals;

import 'order.dart';

@immutable
class OrderLineInput {
  const OrderLineInput({
    required this.productUuid,
    required this.productName,
    required this.quantity,
    required this.unitPriceCents,
  });

  final String productUuid;
  final String productName;
  final int quantity;
  final int unitPriceCents;

  int get totalCents => quantity * unitPriceCents;

  Map<String, Object?> toApiJson() => {
    'product_uuid': productUuid,
    'quantity': quantity,
  };

  @override
  bool operator ==(Object other) =>
      other is OrderLineInput &&
      other.productUuid == productUuid &&
      other.productName == productName &&
      other.quantity == quantity &&
      other.unitPriceCents == unitPriceCents;

  @override
  int get hashCode =>
      Object.hash(productUuid, productName, quantity, unitPriceCents);

  @override
  String toString() => 'OrderLineInput($productUuid × $quantity)';
}

@immutable
class OrderInput {
  const OrderInput({required this.customer, required this.items, this.notes});

  factory OrderInput.fromOrder(Order order) => OrderInput(
    customer: order.customer,
    notes: order.notes,
    items: [
      for (final item in order.items)
        OrderLineInput(
          productUuid: item.productUuid,
          productName: item.productName,
          quantity: item.quantity,
          unitPriceCents: item.unitPriceCents,
        ),
    ],
  );

  final OrderCustomer customer;
  final String? notes;
  final List<OrderLineInput> items;

  int get totalCents => items.fold(0, (sum, i) => sum + i.totalCents);

  Map<String, Object?> toApiJson() => {
    'customer_uuid': customer.uuid,
    'notes': notes,
    'items': [for (final item in items) item.toApiJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is OrderInput &&
      other.customer == customer &&
      other.notes == notes &&
      listEquals(other.items, items);

  @override
  int get hashCode => Object.hash(customer, notes, Object.hashAll(items));
}
