import 'package:flutter/foundation.dart' show immutable;

/// Unidade de venda do produto.
enum ProductUnit {
  un('UN'),
  box('BOX'),
  kg('KG');

  const ProductUnit(this.apiValue);

  /// Valor enviado e recebido pela API (`UN`, `BOX`, `KG`).
  final String apiValue;

  static ProductUnit fromApi(String value) => ProductUnit.values.firstWhere(
    (u) => u.apiValue == value.toUpperCase(),
    orElse: () => throw FormatException('Unidade desconhecida', value),
  );
}

/// Produto do catálogo, com preço em centavos.
@immutable
class Product {
  const Product({
    required this.uuid,
    required this.sku,
    required this.name,
    required this.unit,
    required this.priceCents,
    required this.active,
  });

  final String uuid;
  final String sku;
  final String name;
  final ProductUnit unit;
  final int priceCents;

  /// Produto inativo não entra em pedidos novos.
  final bool active;

  @override
  bool operator ==(Object other) =>
      other is Product &&
      other.uuid == uuid &&
      other.sku == sku &&
      other.name == name &&
      other.unit == unit &&
      other.priceCents == priceCents &&
      other.active == active;

  @override
  int get hashCode => Object.hash(uuid, sku, name, unit, priceCents, active);

  @override
  String toString() => 'Product($sku, $name, $priceCents)';
}
