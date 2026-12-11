import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/database/database_provider.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

void main() {
  test(
    'appDatabaseProvider sobrescrito com banco em memória fica utilizável',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final fromProvider = container.read(appDatabaseProvider);
      expect(identical(fromProvider, db), isTrue);

      final now = DateTime.utc(2026, 12, 3, 17, 30);
      await fromProvider
          .into(fromProvider.orders)
          .insert(
            OrdersCompanion.insert(
              localId: 'local-1',
              ownerUserUuid: 'user-1',
              status: OrderStatus.draft,
              customerUuid: 'cust-1',
              customerName: 'Mercado Bom Preço Ltda',
              totalCents: 5085,
              createdAt: now,
              updatedAt: now,
            ),
          );

      final orders = await fromProvider.select(fromProvider.orders).get();
      expect(orders.single.localId, 'local-1');
    },
  );

  test('override com overrideWith: a stream do banco emite de novo quando a tabela muda', () async {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWith((ref) {
          final db = AppDatabase(NativeDatabase.memory());
          ref.onDispose(db.close);
          return db;
        }),
      ],
    );
    addTearDown(container.dispose);

    final database = container.read(appDatabaseProvider);
    final counts = database
        .select(database.customers)
        .watch()
        .map((rows) => rows.length);

    expect(await counts.first, 0);

    final expectation = expectLater(counts, emitsThrough(1));
    await database
        .into(database.customers)
        .insert(
          CustomersCompanion.insert(
            uuid: 'cust-1',
            name: 'Mercado Bom Preço Ltda',
            document: '11.222.333/0001-81',
            city: 'São Paulo',
            state: 'SP',
            cachedAt: DateTime.utc(2026, 12, 3),
          ),
        );
    await expectation;
  });
}
