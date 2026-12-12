/// O pedido não existe mais: nem no aparelho nem no servidor (404 E33).
class OrderNotFoundException implements Exception {
  const OrderNotFoundException(this.localId);

  final String localId;

  @override
  String toString() => 'OrderNotFoundException($localId)';
}

/// Causa do 409.
enum OrderConflictKind {
  /// E35: o pedido mudou no servidor depois da versão lida.
  staleVersion,

  /// E34: o status atual não permite a operação (ex.: editar um pedido que
  /// já foi enviado) ou a transição é proibida.
  statusNotAllowed,
}

/// A API recusou a operação com 409. O pedido do servidor já foi relido e
/// gravado no aparelho quando possível.
class OrderConflictException implements Exception {
  const OrderConflictException({
    required this.localId,
    required this.kind,
    this.message,
    this.reloaded = true,
  });

  final String localId;

  /// Sem a releitura ([reloaded] `false`), a causa não é conhecida e fica
  /// [OrderConflictKind.staleVersion].
  final OrderConflictKind kind;

  /// `true` se o pedido do servidor foi relido e gravado no aparelho.
  final bool reloaded;

  /// Mensagem da API, quando houver.
  final String? message;

  @override
  String toString() => 'OrderConflictException($localId, ${kind.name})';
}

/// Validação recusada pela API (422 E12), com os erros por campo.
class OrderValidationException implements Exception {
  const OrderValidationException({
    this.message,
    this.customer = const [],
    this.notes = const [],
    this.items = const {},
    this.general = const [],
  });

  /// Separa os erros da API (`customer_uuid`, `notes`, `items.3.quantity`,
  /// `items`...) por campo do formulário.
  factory OrderValidationException.fromFieldErrors(
    Map<String, List<String>> errors, {
    String? message,
  }) {
    final customer = <String>[];
    final notes = <String>[];
    final items = <int, List<String>>{};
    final general = <String>[];
    final itemKey = RegExp(r'^items\.(\d+)(\.|$)');
    errors.forEach((key, messages) {
      final item = itemKey.firstMatch(key);
      if (item != null) {
        items.putIfAbsent(int.parse(item.group(1)!), () => []).addAll(messages);
      } else if (key.startsWith('customer')) {
        customer.addAll(messages);
      } else if (key.startsWith('notes')) {
        notes.addAll(messages);
      } else {
        general.addAll(messages);
      }
    });
    return OrderValidationException(
      message: message,
      customer: List.unmodifiable(customer),
      notes: List.unmodifiable(notes),
      items: Map.unmodifiable(items),
      general: List.unmodifiable(general),
    );
  }

  final String? message;
  final List<String> customer;
  final List<String> notes;

  /// Erros por item, pelo índice na lista enviada (0 = primeiro).
  final Map<int, List<String>> items;

  /// Erros sem campo do formulário (ex.: `items` sem índice).
  final List<String> general;

  @override
  String toString() => 'OrderValidationException($message)';
}

/// A API recusou por permissão (403 E36: só o admin fatura).
class OrderForbiddenException implements Exception {
  const OrderForbiddenException({this.message});

  final String? message;

  @override
  String toString() => 'OrderForbiddenException($message)';
}

/// O pedido não pode ser editado no aparelho: não é rascunho ou os itens
/// ainda não foram baixados.
class OrderNotEditableException implements Exception {
  const OrderNotEditableException(this.localId, {this.itemsMissing = false});

  final String localId;

  /// `true` se o motivo é não ter os itens em cache.
  final bool itemsMissing;

  @override
  String toString() =>
      'OrderNotEditableException($localId, itemsMissing: $itemsMissing)';
}
