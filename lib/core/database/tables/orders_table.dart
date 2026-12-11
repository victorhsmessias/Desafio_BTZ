import 'package:drift/drift.dart';

import '../../../features/orders/domain/order_status.dart';

/// Pedidos (cache da API e, a partir da v2, pedidos criados offline).
///
/// `local_id` é o uuid do app; `server_uuid` e `version` só existem depois
/// de sincronizar. Dinheiro em centavos.
///
/// Regras para quem grava aqui:
/// - Upsert com `insertOnConflictUpdate` / `DoUpdate`, nunca
///   `InsertMode.insertOrReplace`: o REPLACE apaga a linha antes de regravar e
///   a FK em cascata levaria os itens de `order_items` junto.
/// - Datas sempre em UTC (`.toUtc()`) antes de gravar: em modo texto o drift
///   guarda o fuso, e misturar local com UTC quebra a ordenação por data.
@DataClassName('OrderRow')
@TableIndex(name: 'orders_owner_updated_idx', columns: {#ownerUserUuid, #updatedAt})
class Orders extends Table {
  TextColumn get localId => text()();
  TextColumn get serverUuid => text().nullable().unique()();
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

  @override
  Set<Column<Object>> get primaryKey => {localId};
}
