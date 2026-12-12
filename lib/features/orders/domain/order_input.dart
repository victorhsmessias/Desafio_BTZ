import 'package:flutter/foundation.dart' show immutable, listEquals;

import 'order.dart';

/// Item do pedido como o formulário monta.
///
/// Leva nome e preço do catálogo em cache além do que a API pede
/// (`product_uuid` e `quantity`): com eles o repositório consegue gravar o
/// pedido no aparelho antes de sincronizar (fase 5) e estimar o total.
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

/// Dados de um pedido para criar ou editar (cliente, observação e itens).
@immutable
class OrderInput {
  const OrderInput({required this.customer, required this.items, this.notes});

  final OrderCustomer customer;
  final String? notes;
  final List<OrderLineInput> items;

  /// Total estimado com os preços do catálogo em cache (centavos).
  int get totalCents => items.fold(0, (sum, i) => sum + i.totalCents);

  /// Corpo do `POST /orders` (o `PUT` acrescenta a `version`).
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
