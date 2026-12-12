import 'package:flutter/foundation.dart' show immutable;

import '../../../core/utils/formatters.dart';
import '../../catalog/presentation/product_unit_label.dart';
import '../domain/order.dart';
import '../domain/order_conflict.dart';

@immutable
class ConflictRow {
  const ConflictRow({
    required this.label,
    required this.mine,
    required this.server,
    required this.differs,
    this.mineMissing = false,
    this.serverMissing = false,
  });

  final String label;
  final String mine;
  final String? server;
  final bool differs;
  final bool mineMissing;
  final bool serverMissing;
}

List<ConflictRow> conflictRows(OrderConflict conflict) {
  final mine = conflict.mine;
  final server = conflict.server;
  final mineQuantities = quantityByProduct(mine);
  final serverQuantities = server == null
      ? const <String, int>{}
      : quantityByProduct(server);
  final names = {
    for (final item in [...?server?.items, ...mine.items])
      item.productUuid: item.productName,
  };

  String quantity(String product, int value) {
    final unit = conflict.unitByProduct[product];
    return unit == null ? '$value' : '$value ${unit.short}';
  }

  String notes(Order order) {
    final text = normalizedNotes(order);
    return text.isEmpty ? 'Sem observação' : text;
  }

  return [
    ConflictRow(
      label: 'Cliente',
      mine: mine.customer.name,
      server: server?.customer.name,
      differs: server != null && mine.customer.uuid != server.customer.uuid,
    ),
    ConflictRow(
      label: 'Status',
      mine: conflict.isDelete ? 'Excluído' : mine.status.label,
      server: server?.status.label,
      differs:
          server != null && (conflict.isDelete || mine.status != server.status),
      mineMissing: conflict.isDelete,
    ),
    for (final product in {...mineQuantities.keys, ...serverQuantities.keys})
      _itemRow(
        names[product]!,
        mineQuantities[product],
        serverQuantities[product],
        (value) => quantity(product, value),
        compare: server != null,
      ),
    ConflictRow(
      label: 'Observação',
      mine: notes(mine),
      server: server == null ? null : notes(server),
      differs:
          server != null && normalizedNotes(mine) != normalizedNotes(server),
    ),
  ];
}

ConflictRow conflictTotalRow(OrderConflict conflict) {
  final server = conflict.server;
  return ConflictRow(
    label: 'Total',
    mine: Formatters.cents(conflict.mine.totalCents),
    server: server == null ? null : Formatters.cents(server.totalCents),
    differs: server != null && server.totalCents != conflict.mine.totalCents,
  );
}

ConflictRow _itemRow(
  String name,
  int? mine,
  int? server,
  String Function(int value) format, {
  required bool compare,
}) => ConflictRow(
  label: name,
  mine: mine == null ? 'Fora do pedido' : format(mine),
  server: !compare
      ? null
      : server == null
      ? 'Removido'
      : format(server),
  differs: compare && mine != server,
  mineMissing: mine == null,
  serverMissing: compare && server == null,
);
