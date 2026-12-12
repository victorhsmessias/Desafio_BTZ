import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/sync/sync_notifier.dart';
import '../../../core/sync/sync_queue_dao.dart';
import '../../../core/sync/sync_status.dart';
import '../../../core/utils/clock.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/utils/text_search.dart';
import '../../catalog/domain/product.dart';
import '../domain/conflict_reason.dart';
import '../domain/order.dart';
import '../domain/order_conflict.dart';
import '../domain/order_detail.dart';
import '../domain/order_failures.dart';
import '../domain/order_input.dart';
import '../domain/order_status.dart';
import 'models/conflict_snapshot.dart';
import 'models/order_dto.dart';
import 'models/order_sync_payload.dart';
import 'order_sync_handler.dart' show orderChangedMessage, orderDeletedMessage;
import 'orders_api.dart';
import 'orders_local_store.dart';

class OrdersRepository {
  OrdersRepository({
    required this._api,
    required this._db,
    required this._store,
    required this._queue,
    required this._newId,
    required this._clock,
    this._onEnqueued,
  });

  static const defaultPerPage = 20;

  final OrdersApi _api;
  final AppDatabase _db;
  final OrdersLocalStore _store;
  final SyncQueueDao _queue;
  final IdGenerator _newId;
  final Clock _clock;

  final void Function()? _onEnqueued;

  Stream<List<Order>> watchOrders({
    required String ownerUuid,
    OrderStatus? status,
    String query = '',
  }) {
    final select = _db.select(_db.orders)
      ..where((o) => o.ownerUserUuid.equals(ownerUuid) & _isVisible(o));
    if (status != null) {
      select.where((o) => o.status.equalsValue(status));
    }
    select.orderBy([
      (o) => OrderingTerm.desc(o.createdAt),
      (o) => OrderingTerm.asc(o.localId),
    ]);
    final matches = TextSearch.nameOrDocument(query);
    return select.watch().map(
      (rows) => [
        for (final row in rows)
          if (matches(row.customerName, row.customerDocument))
            OrdersLocalStore.toOrder(row),
      ],
    );
  }

  Stream<Map<OrderStatus, int>> watchStatusCounts(String ownerUuid) {
    final orders = _db.orders;
    final count = orders.localId.count();
    final query = _db.selectOnly(orders)
      ..addColumns([orders.status, count])
      ..where(orders.ownerUserUuid.equals(ownerUuid) & _isVisible(orders))
      ..groupBy([orders.status]);
    return query.watch().map(
      (rows) => {
        for (final row in rows)
          row.readWithConverter(orders.status)!: row.read(count) ?? 0,
      },
    );
  }

  Stream<int> watchPendingCount(String ownerUuid) =>
      _queue.watchPendingOrders(ownerUuid);

  Stream<OrderDetail?> watchOrder({
    required String ownerUuid,
    required String localId,
  }) {
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {
            _db.orders,
            _db.orderItems,
            _db.customers,
            _db.products,
            _db.syncQueue,
          },
        )
        .watch()
        .asyncMap((_) => _loadDetail(ownerUuid, localId))
        .distinct();
  }

  Stream<List<String>> watchConflictIds(String ownerUuid) {
    final select = _db.select(_db.orders)
      ..where(
        (o) =>
            o.ownerUserUuid.equals(ownerUuid) &
            o.syncStatus.equalsValue(SyncStatus.conflict),
      )
      ..orderBy([
        (o) => OrderingTerm.desc(o.createdAt),
        (o) => OrderingTerm.asc(o.localId),
      ]);
    return select.map((o) => o.localId).watch();
  }

  Stream<OrderConflict?> watchConflict({
    required String ownerUuid,
    required String localId,
  }) => _db
      .customSelect(
        'SELECT 1',
        readsFrom: {_db.orders, _db.orderItems, _db.products, _db.syncQueue},
      )
      .watch()
      .asyncMap(
        (_) => _db.transaction(() => _loadConflict(ownerUuid, localId)),
      );

  Expression<bool> _isVisible($OrdersTable orders) {
    final queue = _db.syncQueue;
    return notExistsQuery(
      _db.selectOnly(queue)
        ..addColumns([queue.id])
        ..where(
          queue.orderLocalId.equalsExp(orders.localId) &
              queue.operation.equalsValue(SyncOperation.delete) &
              (queue.lastError.isNull() | queue.nextAttemptAt.isNotNull()),
        ),
    );
  }

  Future<PageMeta> fetchPage({
    required String ownerUuid,
    required int page,
    int perPage = defaultPerPage,
    OrderStatus? status,
  }) async {
    final candidates = await _store.syncedLocalIds(ownerUuid, status);
    final known = await _store.knownServerUuids(ownerUuid);
    final result = await _api.list(
      page: page,
      perPage: perPage,
      status: status,
    );
    await _db.transaction(() async {
      for (final dto in result.items) {
        await _store.upsertFetched(ownerUuid, dto, known: known);
      }
      await _store.reconcile(ownerUuid, result, status, candidates: candidates);
    });
    return result.meta;
  }

  Future<void> fetchDetail({
    required String ownerUuid,
    required String localId,
  }) async {
    final row = await _store.find(ownerUuid, localId);
    if (row == null) throw OrderNotFoundException(localId);
    final serverUuid = row.serverUuid;
    if (serverUuid == null) return;
    if (row.syncStatus != SyncStatus.synced && row.itemsLoaded) return;

    final OrderDto dto;
    try {
      dto = await _api.get(serverUuid);
    } on ApiException catch (error) {
      if (!error.isNotFound) rethrow;
      await _db.transaction(() async {
        final current = await _store.find(ownerUuid, localId);
        if (current?.syncStatus == SyncStatus.synced) {
          await _store.delete(localId);
        }
      });
      throw OrderNotFoundException(localId);
    }
    await _db.transaction(
      () => _store.upsertFetched(ownerUuid, dto, known: {serverUuid}),
    );
  }

  Future<String> createOrder({
    required String ownerUuid,
    required OrderInput input,
    OrderSeller? seller,
  }) async {
    final localId = await _db.transaction(
      () => _insertDraft(ownerUuid, input, seller),
    );
    _onEnqueued?.call();
    return localId;
  }

  Future<String> _insertDraft(
    String ownerUuid,
    OrderInput input,
    OrderSeller? seller,
  ) async {
    final localId = _newId();
    final now = _clock().toUtc();
    await _db
        .into(_db.orders)
        .insert(
          OrdersCompanion.insert(
            localId: localId,
            ownerUserUuid: ownerUuid,
            status: OrderStatus.draft,
            customerUuid: input.customer.uuid,
            customerName: input.customer.name,
            customerDocument: Value(input.customer.document),
            sellerUuid: Value(seller?.uuid),
            sellerName: Value(seller?.name),
            notes: Value(input.notes),
            totalCents: input.totalCents,
            createdAt: now,
            updatedAt: now,
            itemsLoaded: const Value(true),
            syncStatus: const Value(SyncStatus.pending),
          ),
        );
    await _store.replaceItems(localId, input.items);
    await _enqueue(
      ownerUuid,
      localId,
      SyncOperation.create,
      OrderSyncPayload(input: input),
    );
    return localId;
  }

  /// [baseVersion] é a `version` de quando a edição começou. Usar a do banco na
  /// hora de salvar sobrescreveria uma mudança do servidor sem conflito.
  Future<void> updateOrder({
    required String ownerUuid,
    required String localId,
    required OrderInput input,
    int? baseVersion,
  }) async {
    await _db.transaction(() async {
      final row = await _requireRow(ownerUuid, localId);
      final order = OrdersLocalStore.toOrder(row);
      // O conflito pode surgir com o formulário aberto: grava o que foi digitado
      // e deixa a escolha para a tela de conflito.
      final keepsConflict = order.hasConflict && !order.isEditable;
      final isEditable = order.isEditable || order.status.isEditable;
      final isDelete = (await _queue.forOrder(localId))
          .any((q) => q.operation == SyncOperation.delete);
      if (!isEditable || (keepsConflict && isDelete)) _requireNoConflict(row);
      if (!isEditable || !row.itemsLoaded) {
        throw OrderNotEditableException(localId, itemsMissing: isEditable);
      }
      final refusedVersion = await _dropDelete(localId);
      await _store.update(
        localId,
        OrdersCompanion(
          customerUuid: Value(input.customer.uuid),
          customerName: Value(input.customer.name),
          customerDocument: Value(input.customer.document),
          notes: Value(input.notes),
          totalCents: Value(input.totalCents),
          updatedAt: Value(_clock().toUtc()),
          syncStatus: keepsConflict
              ? const Value.absent()
              : const Value(SyncStatus.pending),
          conflictReason: keepsConflict
              ? const Value.absent()
              : const Value(null),
          conflictServerJson: keepsConflict
              ? const Value.absent()
              : const Value(null),
          lastError: keepsConflict ? const Value.absent() : const Value(null),
        ),
      );
      await _store.replaceItems(localId, input.items);
      if (keepsConflict) return;

      final queued = await _queue.forOrder(localId);
      final previous = queued
          .where(
            (q) =>
                q.operation == SyncOperation.create ||
                q.operation == SyncOperation.update,
          )
          .firstOrNull;
      if (previous == null) {
        await _enqueue(
          ownerUuid,
          localId,
          SyncOperation.update,
          OrderSyncPayload(
            input: input,
            version: refusedVersion ?? baseVersion ?? row.version,
          ),
        );
      } else {
        final version = OrderSyncPayload.decode(previous.payloadJson).version;
        await _queue.replace(
          previous.id,
          payloadJson: OrderSyncPayload(
            input: input,
            version: version,
          ).encode(),
        );
      }
    });
    _onEnqueued?.call();
  }

  Future<void> changeStatus({
    required String ownerUuid,
    required String localId,
    required OrderStatus target,
  }) async {
    await _db.transaction(() async {
      final row = await _requireRow(ownerUuid, localId);
      _requireNoConflict(row);
      if (row.status != target.previous) {
        throw OrderTransitionException(localId);
      }
      final queued = await _queue.forOrder(localId);
      if (queued.any(
        (q) => q.isStopped || q.operation == SyncOperation.delete,
      )) {
        throw OrderSyncStoppedException(localId);
      }
      await _store.update(
        localId,
        OrdersCompanion(
          status: Value(target),
          updatedAt: Value(_clock().toUtc()),
          syncStatus: const Value(SyncStatus.pending),
        ),
      );
      await _enqueue(
        ownerUuid,
        localId,
        SyncOperation.changeStatus,
        OrderSyncPayload(status: target, version: row.version),
      );
    });
    _onEnqueued?.call();
  }

  Future<void> deleteOrder({
    required String ownerUuid,
    required String localId,
  }) async {
    await _db.transaction(() async {
      final row = await _requireRow(ownerUuid, localId);
      _requireNoConflict(row);
      if (!row.status.isEditable) throw OrderNotEditableException(localId);
      if (row.serverUuid == null) return _store.delete(localId);

      // A exclusão parte da versão que o vendedor viu, não da mais nova.
      var version = row.version;
      for (final item in await _queue.forOrder(localId)) {
        version = OrderSyncPayload.decode(item.payloadJson).version ?? version;
        await _queue.remove(item.id);
      }
      await _store.update(
        localId,
        const OrdersCompanion(
          syncStatus: Value(SyncStatus.pending),
          lastError: Value(null),
        ),
      );
      await _enqueue(
        ownerUuid,
        localId,
        SyncOperation.delete,
        OrderSyncPayload(version: version),
      );
    });
    _onEnqueued?.call();
  }

  Future<void> keepMine({
    required String ownerUuid,
    required String localId,
  }) async {
    final (row: _, :snapshot, isDelete: _) = await _requireConflict(
      ownerUuid,
      localId,
      {ConflictReason.stale},
    );
    final shown = snapshot.order!;
    OrderDto? current = shown;
    try {
      current = await _api.get(shown.uuid);
    } on ApiException catch (error) {
      // Sem resposta, vale a versão mostrada: se ela já mudou, o envio recebe
      // outro 409.
      if (error.isNotFound) current = null;
    }

    final changed = await _db.transaction(() async {
      final (:row, snapshot: _, :isDelete) = await _requireConflict(
        ownerUuid,
        localId,
        {ConflictReason.stale},
      );
      final server = current;
      if (server == null) {
        if (isDelete) {
          await _store.delete(localId);
          return false;
        }
        await _store.markConflict(
          localId,
          reason: ConflictReason.deleted,
          snapshot: const ConflictSnapshot(),
          message: orderDeletedMessage,
        );
        return true;
      }
      if (server.version != shown.version) {
        final reason = await _store.classify(
          ownerUuid,
          localId,
          server,
          isDelete: isDelete,
        );
        if (reason == null) {
          await _useServer(ownerUuid, localId, server);
          return false;
        }
        await _store.markConflict(
          localId,
          reason: reason,
          snapshot: ConflictSnapshot(order: server),
          message: row.lastError ?? orderChangedMessage,
        );
        return true;
      }
      await _requeueMine(ownerUuid, localId, server, isDelete: isDelete);
      return false;
    });
    if (changed) throw OrderConflictChangedException(localId);
    _onEnqueued?.call();
  }

  /// Monta a fila de novo a partir do pedido do aparelho. Reenviar só a operação
  /// recusada deixaria valer o conteúdo do servidor quando ela é um envio.
  Future<void> _requeueMine(
    String ownerUuid,
    String localId,
    OrderDto dto, {
    required bool isDelete,
  }) async {
    final mine = (await _store.load(ownerUuid, localId))!;
    final server = dto.toDomain(localId: localId, ownerUserUuid: ownerUuid);
    await _queue.clearOrder(localId);
    Future<void> enqueue(SyncOperation operation, OrderSyncPayload payload) =>
        _enqueue(
          ownerUuid,
          localId,
          operation,
          payload.withVersion(dto.version),
        );

    if (isDelete) {
      await enqueue(SyncOperation.delete, const OrderSyncPayload());
    } else {
      if (!sameContent(mine, server)) {
        await enqueue(
          SyncOperation.update,
          OrderSyncPayload(input: OrderInput.fromOrder(mine)),
        );
      }
      for (final status in statusSteps(server.status, mine.status)) {
        await enqueue(
          SyncOperation.changeStatus,
          OrderSyncPayload(status: status),
        );
      }
    }
    await _store.update(
      localId,
      OrdersCompanion(
        version: Value(dto.version),
        syncStatus: const Value(SyncStatus.pending),
        conflictReason: const Value(null),
        conflictServerJson: const Value(null),
        lastError: const Value(null),
      ),
    );
  }

  Future<void> useServerVersion({
    required String ownerUuid,
    required String localId,
  }) => _db.transaction(() async {
    final (row: _, :snapshot, isDelete: _) = await _requireConflict(
      ownerUuid,
      localId,
    );
    await _useServer(ownerUuid, localId, snapshot.order);
  });

  Future<String> saveAsNewDraft({
    required String ownerUuid,
    required String localId,
    OrderSeller? seller,
  }) async {
    final newId = await _db.transaction(() async {
      final (row: _, :snapshot, isDelete: _) = await _requireConflict(
        ownerUuid,
        localId,
        {ConflictReason.statusBlocked, ConflictReason.deleted},
      );
      final mine = (await _store.load(ownerUuid, localId))!;
      if (mine.items.isEmpty) {
        throw OrderNotEditableException(localId, itemsMissing: true);
      }
      final id = await _insertDraft(
        ownerUuid,
        OrderInput.fromOrder(mine),
        seller,
      );
      await _useServer(ownerUuid, localId, snapshot.order);
      return id;
    });
    _onEnqueued?.call();
    return newId;
  }

  Future<void> _useServer(
    String ownerUuid,
    String localId,
    OrderDto? server,
  ) async {
    if (server == null) return _store.delete(localId);
    await _queue.clearOrder(localId);
    await _store.writeSynced(ownerUuid, localId, server);
  }

  Future<({OrderRow row, ConflictSnapshot snapshot, bool isDelete})>
  _requireConflict(
    String ownerUuid,
    String localId, [
    Set<ConflictReason>? allowed,
  ]) async {
    final row = await _requireRow(ownerUuid, localId);
    final reason = OrdersLocalStore.toOrder(row).conflictReason;
    if (reason == null || !(allowed?.contains(reason) ?? true)) {
      throw OrderConflictChangedException(localId);
    }
    final queued = await _queue.forOrder(localId);
    return (
      row: row,
      snapshot: ConflictSnapshot.decode(row.conflictServerJson),
      isDelete: queued.any((q) => q.operation == SyncOperation.delete),
    );
  }

  static void _requireNoConflict(OrderRow row) {
    if (row.syncStatus == SyncStatus.conflict) {
      throw OrderConflictException(row.localId);
    }
  }

  Future<OrderConflict?> _loadConflict(String ownerUuid, String localId) async {
    final mine = await _store.load(ownerUuid, localId);
    final reason = mine?.conflictReason;
    if (mine == null || reason == null) return null;
    final (row: _, :snapshot, :isDelete) = await _requireConflict(
      ownerUuid,
      localId,
    );
    final server = snapshot.order?.toDomain(
      localId: localId,
      ownerUserUuid: ownerUuid,
    );
    final products = await _products([
      for (final item in [...mine.items, ...?server?.items]) item.productUuid,
    ]);
    return OrderConflict(
      mine: server == null || mine.itemsLoaded
          ? mine
          : server.copyWith(status: mine.status, updatedAt: mine.updatedAt),
      server: server,
      reason: reason,
      isDelete: isDelete,
      statusOnly: !mine.itemsLoaded,
      validation: OrderValidationException.fromFieldErrors(
        snapshot.fieldErrors,
        message: mine.lastError,
      ),
      unitByProduct: {
        for (final p in products) p.uuid: ProductUnit.fromApi(p.unit),
      },
    );
  }

  Future<void> _enqueue(
    String ownerUuid,
    String localId,
    SyncOperation operation,
    OrderSyncPayload payload,
  ) => _queue.enqueue(
    orderLocalId: localId,
    userUuid: ownerUuid,
    operation: operation,
    payloadJson: payload.encode(),
    createdAt: _clock(),
  );

  /// Devolve a `version` da exclusão descartada: partir de uma mais nova
  /// sobrescreveria a mudança do servidor sem conflito.
  Future<int?> _dropDelete(String localId) async {
    int? version;
    for (final item in await _queue.forOrder(localId)) {
      if (item.operation != SyncOperation.delete) continue;
      version = OrderSyncPayload.decode(item.payloadJson).version;
      await _queue.remove(item.id);
    }
    return version;
  }

  Future<OrderRow> _requireRow(String ownerUuid, String localId) async {
    final row = await _store.find(ownerUuid, localId);
    if (row == null) throw OrderNotFoundException(localId);
    return row;
  }

  Future<OrderDetail?> _loadDetail(String ownerUuid, String localId) async {
    final row =
        await (_db.select(_db.orders)..where(
              (o) =>
                  o.ownerUserUuid.equals(ownerUuid) &
                  o.localId.equals(localId) &
                  _isVisible(o),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    final items = await _store.items(localId);
    final customer = await (_db.select(
      _db.customers,
    )..where((c) => c.uuid.equals(row.customerUuid))).getSingleOrNull();
    final products = await _products(items.map((i) => i.productUuid));

    return OrderDetail(
      order: OrdersLocalStore.toOrder(row, items),
      customerCity: customer?.city,
      customerState: customer?.state,
      skuByProduct: {for (final p in products) p.uuid: p.sku},
    );
  }

  Future<List<ProductRow>> _products(Iterable<String> uuids) => (_db.select(
    _db.products,
  )..where((p) => p.uuid.isIn(uuids.toSet()))).get();
}

final ordersRepositoryProvider = Provider<OrdersRepository>(
  (ref) => OrdersRepository(
    api: ref.watch(ordersApiProvider),
    db: ref.watch(appDatabaseProvider),
    store: ref.watch(ordersLocalStoreProvider),
    queue: ref.watch(syncQueueDaoProvider),
    newId: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    onEnqueued: () => ref.read(syncProvider.notifier).request(),
  ),
);
