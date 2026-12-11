import 'package:flutter/foundation.dart' show immutable;

/// Item do pedido, com o preço gravado na hora (em centavos).
@immutable
class OrderItem {
  const OrderItem({
    required this.productUuid,
    required this.productName,
    required this.quantity,
    required this.unitPriceCents,
    required this.totalCents,
    required this.position,
  });

  static const minQuantity = 1;
  static const maxQuantity = 9999;

  final String productUuid;
  final String productName;
  final int quantity;
  final int unitPriceCents;
  final int totalCents;
  final int position;

  OrderItem copyWith({
    String? productUuid,
    String? productName,
    int? quantity,
    int? unitPriceCents,
    int? totalCents,
    int? position,
  }) {
    return OrderItem(
      productUuid: productUuid ?? this.productUuid,
      productName: productName ?? this.productName,
      quantity: quantity ?? this.quantity,
      unitPriceCents: unitPriceCents ?? this.unitPriceCents,
      totalCents: totalCents ?? this.totalCents,
      position: position ?? this.position,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OrderItem &&
      other.productUuid == productUuid &&
      other.productName == productName &&
      other.quantity == quantity &&
      other.unitPriceCents == unitPriceCents &&
      other.totalCents == totalCents &&
      other.position == position;

  @override
  int get hashCode => Object.hash(
    productUuid,
    productName,
    quantity,
    unitPriceCents,
    totalCents,
    position,
  );

  @override
  String toString() =>
      'OrderItem($productName, $quantity × $unitPriceCents = $totalCents)';
}
