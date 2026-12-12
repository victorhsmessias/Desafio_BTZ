import 'package:drift/drift.dart';

import '../../../features/orders/domain/order_status.dart';
import '../../sync/sync_status.dart';

/// Nunca usar `InsertMode.insertOrReplace` aqui: o REPLACE apaga a linha antes
/// de regravar e a FK em cascata leva os itens e a fila do pedido.
///
/// Datas sempre em UTC: em modo texto o drift guarda o fuso, e misturar local
/// com UTC quebra a ordenação.
@DataClassName('OrderRow')
@TableIndex(
  name: 'orders_owner_created_idx',
  columns: {#ownerUserUuid, #createdAt},
)
class Orders extends Table {
  TextColumn get localId => text()();
  TextColumn get serverUuid => text().nullable()();
  TextColumn get ownerUserUuid => text()();
  TextColumn get status => textEnum<OrderStatus>()();
  TextColumn get customerUuid => text()();
  TextColumn get customerName => text()();
  TextColumn get customerDocument => text().nullable()();
  TextColumn get sellerUuid => text().nullable()();
  TextColumn get sellerName => text().nullable()();
  TextColumn get notes => text().nullable()();
  IntColumn get totalCents => integer()();
  IntColumn get version => integer().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get itemsLoaded => boolean().withDefault(const Constant(false))();

  TextColumn get syncStatus =>
      textEnum<SyncStatus>().withDefault(Constant(SyncStatus.synced.name))();

  TextColumn get conflictReason => text().nullable()();
  TextColumn get conflictServerJson => text().nullable()();

  TextColumn get lastError => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {localId};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {ownerUserUuid, serverUuid},
  ];
}
