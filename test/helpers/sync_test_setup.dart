import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/sync/sync_engine.dart';
import 'package:pedidos_em_campo/core/sync/sync_queue_dao.dart';
import 'package:pedidos_em_campo/features/orders/data/order_sync_handler.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_local_store.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';

import 'order_fixtures.dart';

OrdersRepository ordersRepository({
  required OrdersApi api,
  required AppDatabase db,
  DateTime Function()? clock,
  void Function()? onEnqueued,
  String idPrefix = 'local',
}) {
  final newId = sequentialIds(idPrefix);
  return OrdersRepository(
    api: api,
    db: db,
    store: OrdersLocalStore(db: db, newId: newId),
    queue: SyncQueueDao(db),
    newId: newId,
    clock: clock ?? () => fixtureBase,
    onEnqueued: onEnqueued,
  );
}

SyncEngine ordersSyncEngine({
  required OrdersApi api,
  required AppDatabase db,
  required String? Function() currentUser,
  required DateTime Function() clock,
  void Function()? pause,
  void Function(String message)? notify,
}) {
  final queue = SyncQueueDao(db);
  return SyncEngine(
    queue: queue,
    currentUser: currentUser,
    pause: pause ?? () {},
    clock: clock,
    handler: OrderSyncHandler(
      api: api,
      db: db,
      queue: queue,
      clock: clock,
      notify: notify ?? (_) {},
      store: OrdersLocalStore(db: db, newId: () => 'engine-local'),
    ),
  );
}
