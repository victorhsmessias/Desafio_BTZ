import 'package:drift/drift.dart';

import 'orders_table.dart';

/// Itens do pedido, com o preço gravado na hora (centavos).
@DataClassName('OrderItemRow')
@TableIndex(name: 'order_items_order_idx', columns: {#orderLocalId})
class OrderItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get orderLocalId =>
      text().references(Orders, #localId, onDelete: KeyAction.cascade)();
  TextColumn get productUuid => text()();
  TextColumn get productName => text()();
  IntColumn get quantity => integer()();
  IntColumn get unitPriceCents => integer()();
  IntColumn get totalCents => integer()();
  IntColumn get position => integer()();
}
