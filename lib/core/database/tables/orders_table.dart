import 'package:drift/drift.dart';

import '../../../features/orders/domain/order_status.dart';

/// Pedidos (cache da API e, a partir da v2, pedidos criados offline).
///
/// `local_id` é o uuid do app; `server_uuid` e `version` só existem depois
/// de sincronizar. Dinheiro em centavos.
///
/// O cache é separado por usuário (`owner_user_uuid` é quem está logado, não
/// o vendedor do pedido): o admin e o vendedor podem ter, no mesmo aparelho,
/// uma linha cada para o mesmo pedido do servidor. Por isso o `server_uuid`
/// é único por dono, não no banco inteiro.
///
/// Regras para quem grava aqui:
/// - Upsert com `insertOnConflictUpdate` / `DoUpdate`, nunca
///   `InsertMode.insertOrReplace`: o REPLACE apaga a linha antes de regravar e
///   a FK em cascata levaria os itens de `order_items` junto.
/// - Datas sempre em UTC (`.toUtc()`) antes de gravar: em modo texto o drift
///   guarda o fuso, e misturar local com UTC quebra a ordenação por data.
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

  @override
  Set<Column<Object>> get primaryKey => {localId};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {ownerUserUuid, serverUuid},
  ];
}
