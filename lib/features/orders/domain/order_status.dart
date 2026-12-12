enum OrderStatus {
  draft('Rascunho'),
  sent('Enviado'),
  invoiced('Faturado');

  const OrderStatus(this.label);

  final String label;

  String get apiValue => name;

  bool get isEditable => this == OrderStatus.draft;

  OrderStatus? get previous => switch (this) {
    OrderStatus.draft => null,
    OrderStatus.sent => OrderStatus.draft,
    OrderStatus.invoiced => OrderStatus.sent,
  };

  static OrderStatus fromApi(String value) => OrderStatus.values.firstWhere(
    (s) => s.name == value,
    orElse: () => throw FormatException('Status de pedido desconhecido', value),
  );
}
