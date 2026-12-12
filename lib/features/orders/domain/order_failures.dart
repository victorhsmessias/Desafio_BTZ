class OrderNotFoundException implements Exception {
  const OrderNotFoundException(this.localId);

  final String localId;

  @override
  String toString() => 'OrderNotFoundException($localId)';
}

class OrderTransitionException implements Exception {
  const OrderTransitionException(this.localId);

  final String localId;

  @override
  String toString() => 'OrderTransitionException($localId)';
}

class OrderSyncStoppedException implements Exception {
  const OrderSyncStoppedException(this.localId);

  final String localId;

  @override
  String toString() => 'OrderSyncStoppedException($localId)';
}

class OrderConflictException implements Exception {
  const OrderConflictException(this.localId);

  final String localId;

  @override
  String toString() => 'OrderConflictException($localId)';
}

class OrderConflictChangedException implements Exception {
  const OrderConflictChangedException(this.localId);

  final String localId;

  @override
  String toString() => 'OrderConflictChangedException($localId)';
}

class OrderValidationException implements Exception {
  const OrderValidationException({
    this.message,
    this.customer = const [],
    this.notes = const [],
    this.items = const {},
    this.general = const [],
  });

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
  final Map<int, List<String>> items;
  final List<String> general;

  bool get hasFieldErrors =>
      customer.isNotEmpty || notes.isNotEmpty || items.isNotEmpty;

  @override
  String toString() => 'OrderValidationException($message)';
}

class OrderNotEditableException implements Exception {
  const OrderNotEditableException(this.localId, {this.itemsMissing = false});

  final String localId;
  final bool itemsMissing;

  @override
  String toString() =>
      'OrderNotEditableException($localId, itemsMissing: $itemsMissing)';
}
