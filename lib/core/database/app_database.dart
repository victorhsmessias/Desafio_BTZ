import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../features/orders/domain/order_status.dart';
import 'tables/customers_table.dart';
import 'tables/order_items_table.dart';
import 'tables/orders_table.dart';
import 'tables/products_table.dart';

part 'app_database.g.dart';

/// Banco local: a única fonte de leitura da UI.
///
/// v1: cache de consulta (pedidos, itens, clientes e produtos).
/// A v2 (fase 5) adiciona `sync_status` e a `sync_queue`.
@DriftDatabase(tables: [Orders, OrderItems, Customers, Products])
class AppDatabase extends _$AppDatabase {
  /// Sem [executor], abre o arquivo `pedidos_em_campo` do app.
  /// Nos testes, passe `NativeDatabase.memory()`.
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: databaseName));

  static const databaseName = 'pedidos_em_campo';

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
