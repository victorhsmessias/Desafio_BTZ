import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/sync/sync_status.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/conflict_reason.dart';
import '../domain/order.dart';
import '../domain/order_conflict.dart';
import '../domain/order_input.dart';
import '../domain/order_item.dart';
import '../domain/order_status.dart';
import 'models/conflict_snapshot.dart';
import 'models/order_dto.dart';

class OrdersLocalStore {
  OrdersLocalStore({required this._db, required this._newId});

  final AppDatabase _db;
  final IdGenerator _newId;

  Future<OrderRow?> find(String ownerUuid, String localId) =>
      (_db.select(_db.orders)..where(
            (o) =>
                o.ownerUserUuid.equals(ownerUuid) & o.localId.equals(localId),
          ))
          .getSingleOrNull();

  Future<List<OrderItemRow>> items(String localId) =>
      (_db.select(_db.orderItems)
            ..where((i) => i.orderLocalId.equals(localId))
            ..orderBy([(i) => OrderingTerm.asc(i.position)]))
          .get();

  Future<Order?> load(String ownerUuid, String localId) async {
    final row = await find(ownerUuid, localId);
    return row == null ? null : toOrder(row, await items(localId));
  }

  Future<OrderRow?> findByServerUuid(String ownerUuid, String serverUuid) =>
      (_db.select(_db.orders)..where(
            (o) =>
                o.ownerUserUuid.equals(ownerUuid) &
                o.serverUuid.equals(serverUuid),
          ))
          .getSingleOrNull();

  Future<void> update(String localId, OrdersCompanion changes) => (_db.update(
    _db.orders,
  )..where((o) => o.localId.equals(localId))).write(changes);

  Future<void> delete(String localId) =>
      (_db.delete(_db.orders)..where((o) => o.localId.equals(localId))).go();

  Future<void> replaceItems(String localId, List<OrderLineInput> lines) =>
      _replaceItems(localId, [
        for (final (index, line) in lines.indexed)
          OrderItemsCompanion.insert(
            orderLocalId: localId,
            productUuid: line.productUuid,
            productName: line.productName,
            quantity: line.quantity,
            unitPriceCents: line.unitPriceCents,
            totalCents: line.totalCents,
            position: index + 1,
          ),
      ]);

  Future<void> _replaceItems(
    String localId,
    List<OrderItemsCompanion> items,
  ) async {
    await (_db.delete(
      _db.orderItems,
    )..where((i) => i.orderLocalId.equals(localId))).go();
    await _db.batch((batch) => batch.insertAll(_db.orderItems, items));
  }

  Future<void> _replaceItemsFromDto(String localId, OrderDto dto) =>
      _replaceItems(localId, [
        for (final item in dto.items!)
          OrderItemsCompanion.insert(
            orderLocalId: localId,
            productUuid: item.productUuid,
            productName: item.productName,
            quantity: item.quantity,
            unitPriceCents: item.unitPriceCents,
            totalCents: item.totalCents,
            position: item.position,
          ),
      ]);

  /// Pedido com mudança local nunca é sobrescrito pela API.
  ///
  /// [known] são os pedidos que estavam no aparelho antes da requisição: se um
  /// deles não está mais, foi excluído enquanto a resposta vinha e não volta.
  Future<void> upsertFetched(
    String ownerUuid,
    OrderDto dto, {
    required Set<String> known,
  }) async {
    final existing = await findByServerUuid(ownerUuid, dto.uuid);
    if (existing == null && known.contains(dto.uuid)) return;
    if (existing != null && existing.syncStatus != SyncStatus.synced) {
      if (!existing.itemsLoaded &&
          dto.items != null &&
          dto.version == existing.version) {
        await _replaceItemsFromDto(existing.localId, dto);
        await update(
          existing.localId,
          const OrdersCompanion(itemsLoaded: Value(true)),
        );
      }
      return;
    }
    // Resposta atrasada: não troca uma versão mais nova por uma mais velha.
    final cachedVersion = existing?.version;
    if (cachedVersion != null && dto.version < cachedVersion) return;

    final versionChanged = existing != null && cachedVersion != dto.version;
    final localId = existing?.localId ?? _newId();
    await _write(
      ownerUuid,
      localId,
      dto,
      itemsLoaded:
          dto.items != null ||
          (existing != null && !versionChanged && existing.itemsLoaded),
    );
    if (dto.items == null && versionChanged) {
      await _replaceItems(localId, const []);
    }
  }

  Future<void> writeSynced(
    String ownerUuid,
    String localId,
    OrderDto dto,
  ) async {
    final existing = await find(ownerUuid, localId);
    await _write(
      ownerUuid,
      localId,
      dto,
      itemsLoaded: dto.items != null || (existing?.itemsLoaded ?? false),
    );
  }

  Future<ConflictReason?> classify(
    String ownerUuid,
    String localId,
    OrderDto server, {
    required bool isDelete,
  }) async => classifyConflict(
    mine: (await load(ownerUuid, localId))!,
    server: server.toDomain(localId: localId, ownerUserUuid: ownerUuid),
    isDelete: isDelete,
  );

  Future<void> markConflict(
    String localId, {
    required ConflictReason reason,
    required ConflictSnapshot snapshot,
    required String message,
  }) => update(
    localId,
    OrdersCompanion(
      syncStatus: const Value(SyncStatus.conflict),
      conflictReason: Value(reason.value),
      conflictServerJson: Value(snapshot.encode()),
      lastError: Value(message),
    ),
  );

  Future<void> _write(
    String ownerUuid,
    String localId,
    OrderDto dto, {
    required bool itemsLoaded,
  }) async {
    await _db
        .into(_db.orders)
        .insertOnConflictUpdate(
          OrdersCompanion.insert(
            localId: localId,
            serverUuid: Value(dto.uuid),
            ownerUserUuid: ownerUuid,
            status: dto.status,
            customerUuid: dto.customer.uuid,
            customerName: dto.customer.name,
            customerDocument: Value(dto.customer.document),
            sellerUuid: Value(dto.seller?.uuid),
            sellerName: Value(dto.seller?.name),
            notes: Value(dto.notes),
            totalCents: dto.totalCents,
            version: Value(dto.version),
            createdAt: dto.createdAt.toUtc(),
            updatedAt: dto.updatedAt.toUtc(),
            itemsLoaded: Value(itemsLoaded),
            syncStatus: const Value(SyncStatus.synced),
            conflictReason: const Value(null),
            conflictServerJson: const Value(null),
            lastError: const Value(null),
          ),
        );
    if (dto.items != null) await _replaceItemsFromDto(localId, dto);
  }

  Future<Set<String>> knownServerUuids(String ownerUuid) async {
    final uuid = _db.orders.serverUuid;
    final query = _db.selectOnly(_db.orders)
      ..addColumns([uuid])
      ..where(_db.orders.ownerUserUuid.equals(ownerUuid) & uuid.isNotNull());
    return (await query.map((row) => row.read(uuid)!).get()).toSet();
  }

  Future<Set<String>> syncedLocalIds(
    String ownerUuid,
    OrderStatus? status,
  ) async {
    final id = _db.orders.localId;
    final query = _db.selectOnly(_db.orders)
      ..addColumns([id])
      ..where(
        _db.orders.ownerUserUuid.equals(ownerUuid) &
            _db.orders.syncStatus.equalsValue(SyncStatus.synced),
      );
    if (status != null) query.where(_db.orders.status.equalsValue(status));
    return (await query.map((row) => row.read(id)!).get()).toSet();
  }

  /// Apaga os pedidos que sumiram do servidor no trecho coberto pela página.
  ///
  /// Só saem os de [candidates] (sincronizados antes da requisição): um pedido
  /// que terminou de subir enquanto a lista vinha não está nela, mas existe. O
  /// limite das datas é estrito para não apagar um pedido com o mesmo horário
  /// que veio na página vizinha.
  Future<void> reconcile(
    String ownerUuid,
    Paged<OrderDto> result,
    OrderStatus? status, {
    required Set<String> candidates,
  }) async {
    final isFirst = result.meta.currentPage <= 1;
    final isLast = !result.meta.hasMore;
    if (candidates.isEmpty || (result.items.isEmpty && !isFirst)) return;

    final delete = _db.delete(_db.orders)
      ..where(
        (o) =>
            o.ownerUserUuid.equals(ownerUuid) &
            o.syncStatus.equalsValue(SyncStatus.synced) &
            o.localId.isIn(candidates),
      );
    if (status != null) delete.where((o) => o.status.equalsValue(status));

    if (result.items.isNotEmpty) {
      final dates = result.items.map((o) => o.createdAt.toUtc()).toList()
        ..sort();
      final oldest = dates.first;
      final newest = dates.last;
      delete.where(
        (o) => o.serverUuid.isNotIn(result.items.map((dto) => dto.uuid)),
      );
      if (!isFirst) {
        delete.where((o) => o.createdAt.isSmallerThanValue(newest));
      }
      if (!isLast) {
        delete.where((o) => o.createdAt.isBiggerThanValue(oldest));
      }
    }
    await delete.go();
  }

  static Order toOrder(OrderRow r, [List<OrderItemRow>? items]) => Order(
    localId: r.localId,
    serverUuid: r.serverUuid,
    ownerUserUuid: r.ownerUserUuid,
    status: r.status,
    customer: OrderCustomer(
      uuid: r.customerUuid,
      name: r.customerName,
      document: r.customerDocument,
    ),
    seller: r.sellerUuid == null
        ? null
        : OrderSeller(uuid: r.sellerUuid!, name: r.sellerName ?? ''),
    notes: r.notes,
    totalCents: r.totalCents,
    version: r.version,
    createdAt: r.createdAt,
    updatedAt: r.updatedAt,
    itemsLoaded: r.itemsLoaded,
    syncStatus: r.syncStatus,
    conflictReason: r.conflictReason == null
        ? null
        : ConflictReason.fromValue(r.conflictReason!),
    lastError: r.lastError,
    items: [
      for (final i in items ?? const <OrderItemRow>[])
        OrderItem(
          productUuid: i.productUuid,
          productName: i.productName,
          quantity: i.quantity,
          unitPriceCents: i.unitPriceCents,
          totalCents: i.totalCents,
          position: i.position,
        ),
    ],
  );
}

final ordersLocalStoreProvider = Provider<OrdersLocalStore>(
  (ref) => OrdersLocalStore(
    db: ref.watch(appDatabaseProvider),
    newId: ref.watch(idGeneratorProvider),
  ),
);
