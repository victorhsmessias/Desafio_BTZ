import 'package:drift/drift.dart';

import '../../sync/sync_status.dart';
import 'orders_table.dart';

/// Situação de um item:
/// - pronto: `next_attempt_at` e `last_error` nulos;
/// - em backoff: `next_attempt_at` preenchido;
/// - parado até o pedido ser editado: só `last_error` preenchido.
@DataClassName('SyncQueueRow')
@TableIndex(
  name: 'sync_queue_user_created_idx',
  columns: {#userUuid, #createdAt},
)
class SyncQueue extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get orderLocalId =>
      text().references(Orders, #localId, onDelete: KeyAction.cascade)();
  TextColumn get userUuid => text()();
  TextColumn get operation => text().map(const SyncOperationConverter())();
  TextColumn get payloadJson => text()();

  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
}

class SyncOperationConverter extends TypeConverter<SyncOperation, String> {
  const SyncOperationConverter();

  @override
  SyncOperation fromSql(String fromDb) => SyncOperation.fromValue(fromDb);

  @override
  String toSql(SyncOperation value) => value.value;
}
