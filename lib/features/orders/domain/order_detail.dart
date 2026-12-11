import 'package:flutter/foundation.dart' show immutable, mapEquals;

import 'order.dart';

/// Pedido para a tela de detalhe: o pedido com os itens e o que vem do
/// catálogo em cache (cidade/UF do cliente e SKU dos produtos).
///
/// Os dados do catálogo podem faltar (cache ainda não baixado ou produto
/// excluído); a tela mostra o que tiver.
@immutable
class OrderDetail {
  const OrderDetail({
    required this.order,
    this.customerCity,
    this.customerState,
    this.skuByProduct = const {},
  });

  final Order order;
  final String? customerCity;
  final String? customerState;

  /// SKU por `product_uuid`.
  final Map<String, String> skuByProduct;

  /// `"Londrina, PR"`, ou `null` sem o cliente em cache.
  String? get customerLocation {
    final city = customerCity;
    final state = customerState;
    if (city == null || city.isEmpty) return null;
    return state == null || state.isEmpty ? city : '$city, $state';
  }

  @override
  bool operator ==(Object other) =>
      other is OrderDetail &&
      other.order == order &&
      other.customerCity == customerCity &&
      other.customerState == customerState &&
      mapEquals(other.skuByProduct, skuByProduct);

  @override
  int get hashCode => Object.hash(
    order,
    customerCity,
    customerState,
    Object.hashAllUnordered(skuByProduct.entries.map((e) => (e.key, e.value))),
  );
}
