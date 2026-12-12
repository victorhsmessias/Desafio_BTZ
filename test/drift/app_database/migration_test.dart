// dart format width=80
// ignore_for_file: unused_local_variable, unused_import
import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import 'generated/schema.dart';

import 'generated/schema_v1.dart' as v1;
import 'generated/schema_v2.dart' as v2;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  group('esquema', () {
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('da v$fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('para a v$toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = AppDatabase(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  test('v1 → v2 preserva pedidos, itens e catálogo, com tudo sincronizado e a '
      'fila vazia', () async {
    const created = '2026-12-03T17:30:00.000Z';
    const updated = '2026-12-03T18:00:00.000Z';

    const draft = v1.OrdersData(
      localId: 'local-1',
      serverUuid: 'srv-1',
      ownerUserUuid: 'user-1',
      status: 'draft',
      customerUuid: 'cust-1',
      customerName: 'Mercado Bom Preço Ltda',
      customerDocument: '11.222.333/0001-81',
      sellerUuid: 'user-1',
      sellerName: 'Bia Vendedora',
      notes: 'Entregar pela manhã',
      totalCents: 5085,
      version: 3,
      createdAt: created,
      updatedAt: updated,
      itemsLoaded: 1,
    );
    const invoiced = v1.OrdersData(
      localId: 'local-2',
      serverUuid: 'srv-2',
      ownerUserUuid: 'admin-1',
      status: 'invoiced',
      customerUuid: 'cust-1',
      customerName: 'Mercado Bom Preço Ltda',
      totalCents: 0,
      version: 1,
      createdAt: created,
      updatedAt: created,
      itemsLoaded: 0,
    );

    v2.OrdersData migrated(v1.OrdersData o) => v2.OrdersData(
      localId: o.localId,
      serverUuid: o.serverUuid,
      ownerUserUuid: o.ownerUserUuid,
      status: o.status,
      customerUuid: o.customerUuid,
      customerName: o.customerName,
      customerDocument: o.customerDocument,
      sellerUuid: o.sellerUuid,
      sellerName: o.sellerName,
      notes: o.notes,
      totalCents: o.totalCents,
      version: o.version,
      createdAt: o.createdAt,
      updatedAt: o.updatedAt,
      itemsLoaded: o.itemsLoaded,
      syncStatus: 'synced',
    );

    await verifier.testWithDataIntegrity(
      oldVersion: 1,
      newVersion: 2,
      createOld: v1.DatabaseAtV1.new,
      createNew: v2.DatabaseAtV2.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch.insertAll(oldDb.orders, [draft, invoiced]);
        batch.insertAll(oldDb.orderItems, const [
          v1.OrderItemsData(
            id: 1,
            orderLocalId: 'local-1',
            productUuid: 'prod-1',
            productName: 'Café Torrado 500g',
            quantity: 2,
            unitPriceCents: 1890,
            totalCents: 3780,
            position: 1,
          ),
        ]);
        batch.insertAll(oldDb.customers, const [
          v1.CustomersData(
            uuid: 'cust-1',
            name: 'Mercado Bom Preço Ltda',
            document: '11.222.333/0001-81',
            city: 'Londrina',
            state: 'PR',
            cachedAt: created,
          ),
        ]);
        batch.insertAll(oldDb.products, const [
          v1.ProductsData(
            uuid: 'prod-1',
            sku: 'CAFE-500',
            name: 'Café Torrado 500g',
            unit: 'UN',
            priceCents: 1890,
            active: 1,
            cachedAt: created,
          ),
        ]);
      },
      validateItems: (newDb) async {
        expect(await newDb.select(newDb.orders).get(), [
          migrated(draft),
          migrated(invoiced),
        ]);
        expect(await newDb.select(newDb.orderItems).get(), const [
          v2.OrderItemsData(
            id: 1,
            orderLocalId: 'local-1',
            productUuid: 'prod-1',
            productName: 'Café Torrado 500g',
            quantity: 2,
            unitPriceCents: 1890,
            totalCents: 3780,
            position: 1,
          ),
        ]);
        expect(await newDb.select(newDb.customers).get(), const [
          v2.CustomersData(
            uuid: 'cust-1',
            name: 'Mercado Bom Preço Ltda',
            document: '11.222.333/0001-81',
            city: 'Londrina',
            state: 'PR',
            cachedAt: created,
          ),
        ]);
        expect(await newDb.select(newDb.products).get(), const [
          v2.ProductsData(
            uuid: 'prod-1',
            sku: 'CAFE-500',
            name: 'Café Torrado 500g',
            unit: 'UN',
            priceCents: 1890,
            active: 1,
            cachedAt: created,
          ),
        ]);
        expect(await newDb.select(newDb.syncQueue).get(), isEmpty);
      },
    );
  });
}
