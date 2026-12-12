import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../database/database_provider.dart';
import 'sync_status.dart';

class SyncQueueDao {
  SyncQueueDao(this._db);

  final AppDatabase _db;

  Future<List<SyncQueueRow>> forUser(String userUuid) =>
      (_db.select(_db.syncQueue)
            ..where((q) => q.userUuid.equals(userUuid))
            ..orderBy([(q) => OrderingTerm.asc(q.id)]))
          .get();

  Future<List<SyncQueueRow>> forOrder(String orderLocalId) =>
      (_db.select(_db.syncQueue)
            ..where((q) => q.orderLocalId.equals(orderLocalId))
            ..orderBy([(q) => OrderingTerm.asc(q.id)]))
          .get();

  Future<SyncQueueRow?> byId(int id) => (_db.select(
    _db.syncQueue,
  )..where((q) => q.id.equals(id))).getSingleOrNull();

  Stream<int> watchPendingOrders(String userUuid) {
    final count = _db.syncQueue.orderLocalId.count(distinct: true);
    final query =
        _db.selectOnly(_db.syncQueue).join([
            innerJoin(
              _db.orders,
              _db.orders.localId.equalsExp(_db.syncQueue.orderLocalId),
              useColumns: false,
            ),
          ])
          ..addColumns([count])
          ..where(
            _db.syncQueue.userUuid.equals(userUuid) &
                _db.orders.syncStatus.equalsValue(SyncStatus.conflict).not(),
          );
    return query.map((row) => row.read(count) ?? 0).watchSingle();
  }

  Future<void> enqueue({
    required String orderLocalId,
    required String userUuid,
    required SyncOperation operation,
    required String payloadJson,
    required DateTime createdAt,
  }) => _db
      .into(_db.syncQueue)
      .insert(
        SyncQueueCompanion.insert(
          orderLocalId: orderLocalId,
          userUuid: userUuid,
          operation: operation,
          payloadJson: payloadJson,
          createdAt: createdAt.toUtc(),
        ),
      );

  Future<void> replace(
    int id, {
    required String payloadJson,
    SyncOperation? operation,
  }) => _update(
    id,
    SyncQueueCompanion(
      payloadJson: Value(payloadJson),
      operation: Value.absentIfNull(operation),
      attempts: const Value(0),
      nextAttemptAt: const Value(null),
      lastError: const Value(null),
    ),
  );

  Future<void> remove(int id) =>
      (_db.delete(_db.syncQueue)..where((q) => q.id.equals(id))).go();

  Future<void> clearOrder(String orderLocalId) => (_db.delete(
    _db.syncQueue,
  )..where((q) => q.orderLocalId.equals(orderLocalId))).go();

  Future<void> markAttempt(SyncQueueRow item) =>
      _update(item.id, SyncQueueCompanion(attempts: Value(item.attempts + 1)));

  Future<void> recordFailure(
    int id, {
    required String error,
    DateTime? nextAttemptAt,
  }) => _update(
    id,
    SyncQueueCompanion(
      lastError: Value(error),
      nextAttemptAt: Value(nextAttemptAt?.toUtc()),
    ),
  );

  Future<void> releaseBackoff(String userUuid) =>
      (_db.update(_db.syncQueue)..where(
            (q) => q.userUuid.equals(userUuid) & q.nextAttemptAt.isNotNull(),
          ))
          .write(
            const SyncQueueCompanion(
              nextAttemptAt: Value(null),
              lastError: Value(null),
            ),
          );

  Future<void> _update(int id, SyncQueueCompanion changes) =>
      (_db.update(_db.syncQueue)..where((q) => q.id.equals(id))).write(changes);
}

extension SyncQueueRowState on SyncQueueRow {
  bool get isStopped => lastError != null && nextAttemptAt == null;

  bool isReadyAt(DateTime now) =>
      !isStopped && (nextAttemptAt == null || !nextAttemptAt!.isAfter(now));
}

final syncQueueDaoProvider = Provider<SyncQueueDao>(
  (ref) => SyncQueueDao(ref.watch(appDatabaseProvider)),
);
