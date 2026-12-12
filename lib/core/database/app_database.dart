import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../features/orders/domain/order_status.dart';
import '../sync/sync_status.dart';
import 'app_database.steps.dart';
import 'tables/customers_table.dart';
import 'tables/order_items_table.dart';
import 'tables/orders_table.dart';
import 'tables/products_table.dart';
import 'tables/sync_queue_table.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [Orders, OrderItems, Customers, Products, SyncQueue])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: databaseName));

  static const databaseName = 'pedidos_em_campo';

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: stepByStep(
      from1To2: (m, schema) async {
        await m.addColumn(schema.orders, schema.orders.syncStatus);
        await m.addColumn(schema.orders, schema.orders.conflictReason);
        await m.addColumn(schema.orders, schema.orders.conflictServerJson);
        await m.addColumn(schema.orders, schema.orders.lastError);
        await m.createTable(schema.syncQueue);
        await m.createIndex(schema.syncQueueUserCreatedIdx);
      },
    ),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
