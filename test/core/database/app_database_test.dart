import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  final now = DateTime.utc(2026, 12, 3, 17, 30);

  OrdersCompanion order(
    String localId, {
    String? serverUuid,
    String owner = 'user-1',
  }) => OrdersCompanion.insert(
    localId: localId,
    serverUuid: Value(serverUuid),
    ownerUserUuid: owner,
    status: OrderStatus.draft,
    customerUuid: 'cust-1',
    customerName: 'Mercado Bom Preço Ltda',
    customerDocument: const Value('11.222.333/0001-81'),
    totalCents: 5085,
    createdAt: now,
    updatedAt: now,
  );

  OrderItemsCompanion item(String orderLocalId, int position) =>
      OrderItemsCompanion.insert(
        orderLocalId: orderLocalId,
        productUuid: 'prod-$position',
        productName: 'Café Torrado 500g',
        quantity: 2,
        unitPriceCents: 1890,
        totalCents: 3780,
        position: position,
      );

  test('schema v1', () {
    expect(db.schemaVersion, 1);
  });

  test('grava e lê pedido com itens, dinheiro em centavos', () async {
    await db.into(db.orders).insert(order('local-1'));
    await db.into(db.orderItems).insert(item('local-1', 1));
    await db.into(db.orderItems).insert(item('local-1', 2));

    final saved = await (db.select(
      db.orders,
    )..where((o) => o.localId.equals('local-1'))).getSingle();
    expect(saved.status, OrderStatus.draft);
    expect(saved.totalCents, 5085);
    expect(saved.serverUuid, isNull);
    expect(saved.version, isNull);
    expect(saved.itemsLoaded, isFalse);
    expect(saved.createdAt.isAtSameMomentAs(now), isTrue);

    final items =
        await (db.select(db.orderItems)
              ..where((i) => i.orderLocalId.equals('local-1'))
              ..orderBy([(i) => OrderingTerm.asc(i.position)]))
            .get();
    expect(items.map((i) => i.unitPriceCents), [1890, 1890]);
  });

  test('excluir o pedido apaga os itens (foreign key em cascata)', () async {
    await db.into(db.orders).insert(order('local-1'));
    await db.into(db.orderItems).insert(item('local-1', 1));

    await (db.delete(
      db.orders,
    )..where((o) => o.localId.equals('local-1'))).go();

    expect(await db.select(db.orderItems).get(), isEmpty);
  });

  test('item sem pedido é rejeitado', () async {
    expect(
      () => db.into(db.orderItems).insert(item('inexistente', 1)),
      throwsA(isA<SqliteException>()),
    );
  });

  test(
    'server_uuid é único por dono, mas vários pedidos podem não ter',
    () async {
      await db.into(db.orders).insert(order('local-1'));
      await db.into(db.orders).insert(order('local-2'));
      await db.into(db.orders).insert(order('local-3', serverUuid: 'srv-1'));

      expect(
        () => db.into(db.orders).insert(order('local-4', serverUuid: 'srv-1')),
        throwsA(isA<SqliteException>()),
      );
    },
  );

  test('o mesmo server_uuid pode estar no cache de outro usuário', () async {
    await db.into(db.orders).insert(order('local-1', serverUuid: 'srv-1'));
    await db
        .into(db.orders)
        .insert(order('local-2', serverUuid: 'srv-1', owner: 'admin-1'));

    expect(await db.select(db.orders).get(), hasLength(2));
  });

  test('cache de clientes e produtos', () async {
    await db
        .into(db.customers)
        .insert(
          CustomersCompanion.insert(
            uuid: 'cust-1',
            name: 'Mercado Bom Preço Ltda',
            document: '11.222.333/0001-81',
            city: 'São Paulo',
            state: 'SP',
            cachedAt: now,
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            uuid: 'prod-1',
            sku: 'CAFE-500',
            name: 'Café Torrado 500g',
            unit: 'UN',
            priceCents: 1890,
            cachedAt: now,
          ),
        );

    final product = await db.select(db.products).getSingle();
    expect(product.priceCents, 1890);
    expect(product.active, isTrue);
    expect((await db.select(db.customers).getSingle()).phone, isNull);
  });
}
