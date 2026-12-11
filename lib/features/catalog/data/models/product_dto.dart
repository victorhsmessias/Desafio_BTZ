import '../../../../core/utils/money.dart';
import '../../domain/product.dart';

/// Conversão do `ProductResource` da API (preço em texto → centavos).
abstract final class ProductDto {
  static Product fromJson(Map<String, dynamic> json) => Product(
    uuid: json['uuid'] as String,
    sku: json['sku'] as String,
    name: json['name'] as String,
    unit: ProductUnit.fromApi(json['unit'] as String),
    priceCents: Money.parseCents(json['price']),
    active: json['active'] as bool? ?? true,
  );
}
