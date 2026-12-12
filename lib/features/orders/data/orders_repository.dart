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
import '../domain/order.dart';
import '../domain/order_detail.dart';
import '../domain/order_failures.dart';
import '../domain/order_input.dart';
import '../domain/order_item.dart';
import '../domain/order_status.dart';
import 'models/order_dto.dart';
import 'models/order_sync_payload.dart';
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
          if (matches(row.customerName, row.customerDocument)) _toOrder(row),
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
    final localId = _newId();
    final now = _clock().toUtc();
    await _db.transaction(() async {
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
    });
    _onEnqueued?.call();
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
      if (!row.status.isEditable || !row.itemsLoaded) {
        throw OrderNotEditableException(
          localId,
          itemsMissing: row.status.isEditable && !row.itemsLoaded,
        );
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
          syncStatus: const Value(SyncStatus.pending),
          lastError: const Value(null),
        ),
      );
      await _store.replaceItems(localId, input.items);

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
    final items =
        await (_db.select(_db.orderItems)
              ..where((i) => i.orderLocalId.equals(localId))
              ..orderBy([(i) => OrderingTerm.asc(i.position)]))
            .get();
    final customer = await (_db.select(
      _db.customers,
    )..where((c) => c.uuid.equals(row.customerUuid))).getSingleOrNull();
    final productUuids = items.map((i) => i.productUuid).toSet();
    final products = productUuids.isEmpty
        ? const <ProductRow>[]
        : await (_db.select(
            _db.products,
          )..where((p) => p.uuid.isIn(productUuids))).get();

    return OrderDetail(
      order: _toOrder(row, items),
      customerCity: customer?.city,
      customerState: customer?.state,
      skuByProduct: {for (final p in products) p.uuid: p.sku},
    );
  }

  static Order _toOrder(OrderRow r, [List<OrderItemRow>? items]) => Order(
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
