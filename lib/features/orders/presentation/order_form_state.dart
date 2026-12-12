import 'package:flutter/foundation.dart' show immutable, listEquals, mapEquals;

import '../../catalog/domain/customer.dart';
import '../../catalog/domain/product.dart';
import '../domain/order.dart';
import '../domain/order_input.dart';
import '../domain/order_item.dart';

enum OrderFormPhase { loading, ready, saving, notEditable, loadError }

@immutable
class OrderFormLine {
  const OrderFormLine({
    required this.productUuid,
    required this.name,
    required this.unitPriceCents,
    required this.quantity,
    this.sku,
    this.unit,
    this.unavailable = false,
  });

  factory OrderFormLine.fromProduct(Product product, {int quantity = 1}) =>
      OrderFormLine(
        productUuid: product.uuid,
        name: product.name,
        sku: product.sku,
        unit: product.unit,
        unitPriceCents: product.priceCents,
        quantity: quantity,
      );

  final String productUuid;
  final String name;
  final String? sku;
  final ProductUnit? unit;
  final int unitPriceCents;
  final int quantity;
  final bool unavailable;

  int get totalCents => quantity * unitPriceCents;

  OrderFormLine withQuantity(int quantity) => OrderFormLine(
    productUuid: productUuid,
    name: name,
    sku: sku,
    unit: unit,
    unitPriceCents: unitPriceCents,
    quantity: quantity,
    unavailable: unavailable,
  );

  OrderFormLine withAvailability(bool unavailable) => OrderFormLine(
    productUuid: productUuid,
    name: name,
    sku: sku,
    unit: unit,
    unitPriceCents: unitPriceCents,
    quantity: quantity,
    unavailable: unavailable,
  );

  @override
  bool operator ==(Object other) =>
      other is OrderFormLine &&
      other.productUuid == productUuid &&
      other.name == name &&
      other.sku == sku &&
      other.unit == unit &&
      other.unitPriceCents == unitPriceCents &&
      other.quantity == quantity &&
      other.unavailable == unavailable;

  @override
  int get hashCode => Object.hash(
    productUuid,
    name,
    sku,
    unit,
    unitPriceCents,
    quantity,
    unavailable,
  );
}

@immutable
class OrderFormErrors {
  const OrderFormErrors({
    this.customer,
    this.items,
    this.lines = const {},
    this.notes,
  });

  final String? customer;
  final String? items;
  final Map<String, String> lines;
  final String? notes;

  bool get isEmpty =>
      customer == null && items == null && lines.isEmpty && notes == null;

  @override
  bool operator ==(Object other) =>
      other is OrderFormErrors &&
      other.customer == customer &&
      other.items == items &&
      mapEquals(other.lines, lines) &&
      other.notes == notes;

  @override
  int get hashCode => Object.hash(
    customer,
    items,
    Object.hashAllUnordered(lines.entries.map((e) => (e.key, e.value))),
    notes,
  );
}

@immutable
class OrderFormState {
  const OrderFormState({
    required this.localId,
    required this.phase,
    this.baseVersion,
    this.customer,
    this.customerLocation,
    this.lines = const [],
    this.notes = '',
    this.showErrors = false,
    this.dirty = false,
    this.serverErrors = const OrderFormErrors(),
    this.submitError,
    this.loadError,
  });

  static const Object _unset = Object();

  static const customerRequired = 'Escolha o cliente do pedido.';
  static const itemsRequired = 'Adicione pelo menos um produto.';
  static const itemsLimit =
      'O pedido pode ter no máximo ${Order.maxItems} produtos.';
  static const quantityRange =
      'A quantidade vai de ${OrderItem.minQuantity} a ${OrderItem.maxQuantity}.';
  static const productUnavailable =
      'Produto inativo ou fora do catálogo. Remova para salvar.';
  static const notesTooLong =
      'A observação pode ter no máximo ${Order.maxNotesLength} caracteres.';

  final String? localId;
  final OrderFormPhase phase;
  final int? baseVersion;
  final OrderCustomer? customer;
  final String? customerLocation;
  final List<OrderFormLine> lines;
  final String notes;
  final bool showErrors;
  final bool dirty;
  final OrderFormErrors serverErrors;
  final Object? submitError;
  final Object? loadError;

  bool get isEditing => localId != null;
  bool get isSaving => phase == OrderFormPhase.saving;
  bool get canAddMore => lines.length < Order.maxItems;

  int get totalCents => lines.fold(0, (sum, l) => sum + l.totalCents);
  int get unitCount => lines.fold(0, (sum, l) => sum + l.quantity);

  String? get normalizedNotes {
    final trimmed = notes.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  OrderFormErrors get validation {
    final lineErrors = <String, String>{};
    for (final line in lines) {
      if (line.unavailable) {
        lineErrors[line.productUuid] = productUnavailable;
      } else if (line.quantity < OrderItem.minQuantity ||
          line.quantity > OrderItem.maxQuantity) {
        lineErrors[line.productUuid] = quantityRange;
      }
    }
    return OrderFormErrors(
      customer: customer == null ? customerRequired : null,
      items: lines.isEmpty
          ? itemsRequired
          : lines.length > Order.maxItems
          ? itemsLimit
          : null,
      lines: lineErrors,
      // Conta por code point, como o servidor (um emoji conta 1, não 2).
      notes: notes.trim().runes.length > Order.maxNotesLength
          ? notesTooLong
          : null,
    );
  }

  OrderFormErrors get visibleErrors {
    final local = showErrors ? validation : const OrderFormErrors();
    return OrderFormErrors(
      customer: local.customer ?? serverErrors.customer,
      items: local.items ?? serverErrors.items,
      lines: {...serverErrors.lines, ...local.lines},
      notes: local.notes ?? serverErrors.notes,
    );
  }

  OrderInput toInput() => OrderInput(
    customer: customer!,
    notes: normalizedNotes,
    items: [
      for (final line in lines)
        OrderLineInput(
          productUuid: line.productUuid,
          productName: line.name,
          quantity: line.quantity,
          unitPriceCents: line.unitPriceCents,
        ),
    ],
  );

  OrderFormState copyWith({
    OrderFormPhase? phase,
    int? baseVersion,
    Object? customer = _unset,
    Object? customerLocation = _unset,
    List<OrderFormLine>? lines,
    String? notes,
    bool? showErrors,
    bool? dirty,
    OrderFormErrors? serverErrors,
    Object? submitError = _unset,
    Object? loadError = _unset,
  }) {
    return OrderFormState(
      localId: localId,
      phase: phase ?? this.phase,
      baseVersion: baseVersion ?? this.baseVersion,
      customer: identical(customer, _unset)
          ? this.customer
          : customer as OrderCustomer?,
      customerLocation: identical(customerLocation, _unset)
          ? this.customerLocation
          : customerLocation as String?,
      lines: lines ?? this.lines,
      notes: notes ?? this.notes,
      showErrors: showErrors ?? this.showErrors,
      dirty: dirty ?? this.dirty,
      serverErrors: serverErrors ?? this.serverErrors,
      submitError: identical(submitError, _unset)
          ? this.submitError
          : submitError,
      loadError: identical(loadError, _unset) ? this.loadError : loadError,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OrderFormState &&
      other.localId == localId &&
      other.phase == phase &&
      other.baseVersion == baseVersion &&
      other.customer == customer &&
      other.customerLocation == customerLocation &&
      listEquals(other.lines, lines) &&
      other.notes == notes &&
      other.showErrors == showErrors &&
      other.dirty == dirty &&
      other.serverErrors == serverErrors &&
      other.submitError == submitError &&
      other.loadError == loadError;

  @override
  int get hashCode => Object.hash(
    localId,
    phase,
    baseVersion,
    customer,
    customerLocation,
    Object.hashAll(lines),
    notes,
    showErrors,
    dirty,
    serverErrors,
    submitError,
    loadError,
  );
}

String? customerLocationOf(Customer customer) {
  if (customer.city.isEmpty) return null;
  return customer.state.isEmpty
      ? customer.city
      : '${customer.city}, ${customer.state}';
}
