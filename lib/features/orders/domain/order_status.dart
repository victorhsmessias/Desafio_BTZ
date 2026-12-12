/// Status do pedido na API: `draft → sent → invoiced`.
///
/// Os nomes do enum são os valores da API (também gravados no SQLite).
enum OrderStatus {
  draft('Rascunho'),
  sent('Enviado'),
  invoiced('Faturado');

  const OrderStatus(this.label);

  /// Rótulo em pt-BR exibido no chip de status.
  final String label;

  /// Valor enviado e recebido pela API.
  String get apiValue => name;

  /// Só rascunho pode ser editado ou excluído.
  bool get isEditable => this == OrderStatus.draft;

  /// Status de onde se chega a este (`sent ← draft`, `invoiced ← sent`).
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
