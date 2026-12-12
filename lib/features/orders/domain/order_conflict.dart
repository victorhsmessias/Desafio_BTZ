import 'package:flutter/foundation.dart' show immutable, mapEquals;

import '../../catalog/domain/product.dart';
import 'conflict_reason.dart';
import 'order.dart';
import 'order_failures.dart';
import 'order_status.dart';

@immutable
class OrderConflict {
  const OrderConflict({
    required this.mine,
    required this.reason,
    this.server,
    this.isDelete = false,
    this.statusOnly = false,
    this.validation = const OrderValidationException(),
    this.unitByProduct = const {},
  });

  final Order mine;
  final Order? server;
  final ConflictReason reason;
  final bool isDelete;
  final bool statusOnly;
  final OrderValidationException validation;
  final Map<String, ProductUnit> unitByProduct;

  bool get canKeepMine => reason == ConflictReason.stale;

  bool get canFix => reason == ConflictReason.invalid;

  bool get canSaveAsDraft =>
      (reason == ConflictReason.statusBlocked ||
          reason == ConflictReason.deleted) &&
      !isDelete &&
      mine.items.isNotEmpty;
}

ConflictReason? classifyConflict({
  required Order mine,
  required Order server,
  required bool isDelete,
}) {
  if (isDelete || !sameContent(mine, server)) {
    return server.status.isEditable
        ? ConflictReason.stale
        : ConflictReason.statusBlocked;
  }
  return server.status.index < mine.status.index ? ConflictReason.stale : null;
}

/// O total fica de fora: o servidor recalcula com o preço atual. Sem os itens
/// no aparelho não houve edição, então só o status pode diferir.
bool sameContent(Order mine, Order server) =>
    !mine.itemsLoaded ||
    mine.customer.uuid == server.customer.uuid &&
        normalizedNotes(mine) == normalizedNotes(server) &&
        mapEquals(quantityByProduct(mine), quantityByProduct(server));

String normalizedNotes(Order order) => order.notes?.trim() ?? '';

Map<String, int> quantityByProduct(Order order) {
  final quantities = <String, int>{};
  for (final item in order.items) {
    quantities.update(
      item.productUuid,
      (q) => q + item.quantity,
      ifAbsent: () => item.quantity,
    );
  }
  return quantities;
}

List<OrderStatus> statusSteps(OrderStatus from, OrderStatus to) => [
  for (final status in OrderStatus.values)
    if (status.index > from.index && status.index <= to.index) status,
];
