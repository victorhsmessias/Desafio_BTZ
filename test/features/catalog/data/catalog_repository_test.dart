import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_envelope.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/features/catalog/data/catalog_api.dart';
import 'package:pedidos_em_campo/features/catalog/data/catalog_repository.dart';
import 'package:pedidos_em_campo/features/catalog/domain/customer.dart';
import 'package:pedidos_em_campo/features/catalog/domain/product.dart';

class _MockCatalogApi extends Mock implements CatalogApi {}

Customer _customer(int n) => Customer(
  uuid: 'cust-$n',
  name: 'Cliente $n Ltda',
  document: '11.222.333/0001-${'$n'.padLeft(2, '0')}',
  city: 'Londrina',
  state: 'PR',
);

Product _product(int n, {bool active = true, int priceCents = 1890}) => Product(
  uuid: 'prod-$n',
  sku: 'SKU-$n',
  name: 'Produto $n',
  unit: ProductUnit.un,
  priceCents: priceCents,
  active: active,
);

Paged<T> _page<T>(List<T> items, {int current = 1, int last = 1}) => Paged(
  items: items,
  meta: PageMeta(
    currentPage: current,
    perPage: 100,
    total: items.length,
    lastPage: last,
  ),
);

void main() {
  var now = DateTime.utc(2026, 12, 11, 12);
  late AppDatabase db;
  late _MockCatalogApi api;
  late CatalogRepository repository;

  setUp(() {
    now = DateTime.utc(2026, 12, 11, 12);
    db = AppDatabase(NativeDatabase.memory());
    api = _MockCatalogApi();
    repository = CatalogRepository(api: api, db: db, clock: () => now);
  });
  tearDown(() => db.close());

  void answerCustomers(Map<int, Paged<Customer>> pages) {
    for (final entry in pages.entries) {
      when(() => api.customers(page: entry.key))
          .thenAnswer((_) async => entry.value);
    }
  }

  void answerProducts(Map<int, Paged<Product>> pages) {
    for (final entry in pages.entries) {
      when(() => api.products(page: entry.key))
          .thenAnswer((_) async => entry.value);
    }
  }

  test('percorre todas as páginas e grava no SQLite', () async {
    answerCustomers({
      1: _page([_customer(1), _customer(2)], last: 2),
      2: _page([_customer(3)], current: 2, last: 2),
    });
    answerProducts({
      1: _page([_product(1, priceCents: 549), _product(2, active: false)]),
    });

    await repository.refresh();

    final customers = await (db.select(
      db.customers,
    )..orderBy([(c) => OrderingTerm.asc(c.uuid)])).get();
    expect(customers.map((c) => c.uuid), ['cust-1', 'cust-2', 'cust-3']);
    expect(customers.first.city, 'Londrina');
    expect(customers.first.cachedAt.isAtSameMomentAs(now), isTrue);
    final products = await (db.select(
      db.products,
    )..orderBy([(p) => OrderingTerm.asc(p.uuid)])).get();
    expect(products.map((p) => p.priceCents), [549, 1890]);
    expect(products.map((p) => p.active), [true, false]);
    verify(() => api.customers(page: 2)).called(1);
    verifyNever(() => api.products(page: 2));
  });

  test('atualiza o que mudou e remove o que sumiu do servidor', () async {
    answerCustomers({
      1: _page([_customer(1), _customer(2)]),
    });
    answerProducts({
      1: _page([_product(1), _product(2)]),
    });
    await repository.refresh();

    answerCustomers({
      1: _page([_customer(2)]),
    });
    answerProducts({
      1: _page([_product(1, priceCents: 2090)]),
    });
    await repository.refresh();

    expect((await db.select(db.customers).get()).map((c) => c.uuid), [
      'cust-2',
    ]);
    final products = await db.select(db.products).get();
    expect(products.single.uuid, 'prod-1');
    expect(products.single.priceCents, 2090);
  });

  test('falha da API mantém o cache anterior', () async {
    answerCustomers({
      1: _page([_customer(1)]),
    });
    answerProducts({
      1: _page([_product(1)]),
    });
    await repository.refresh();
    when(() => api.customers(page: any(named: 'page')))
        .thenThrow(const ApiException(kind: ApiErrorKind.network));

    await expectLater(repository.refresh(), throwsA(isA<ApiException>()));

    expect(await db.select(db.customers).get(), hasLength(1));
    expect(await db.select(db.products).get(), hasLength(1));
  });

  test('refreshIfStale só baixa com cache vazio ou velho', () async {
    answerCustomers({
      1: _page([_customer(1)]),
    });
    answerProducts({
      1: _page([_product(1)]),
    });

    expect(await repository.isStale(), isTrue);
    await repository.refreshIfStale();
    verify(() => api.customers(page: 1)).called(1);

    now = now.add(const Duration(hours: 1));
    await repository.refreshIfStale();
    verifyNever(() => api.customers(page: 1));

    now = now.add(CatalogRepository.maxAge);
    expect(await repository.isStale(), isTrue);
    await repository.refreshIfStale();
    verify(() => api.customers(page: 1)).called(1);
  });

  test('chamadas simultâneas reaproveitam a mesma atualização', () async {
    answerCustomers({
      1: _page([_customer(1)]),
    });
    answerProducts({
      1: _page([_product(1)]),
    });

    await Future.wait([repository.refresh(), repository.refresh()]);

    verify(() => api.customers(page: 1)).called(1);
  });
}
