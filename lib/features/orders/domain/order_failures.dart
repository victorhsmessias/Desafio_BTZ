/// O pedido não existe mais: nem no aparelho nem no servidor (404 E33).
class OrderNotFoundException implements Exception {
  const OrderNotFoundException(this.localId);

  final String localId;

  @override
  String toString() => 'OrderNotFoundException($localId)';
}
