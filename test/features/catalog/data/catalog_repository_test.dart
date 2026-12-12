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

  group('leitura do cache', () {
    Future<void> insertCustomer(String uuid, String name, String document) => db
        .into(db.customers)
        .insert(
          CustomersCompanion.insert(
            uuid: uuid,
            name: name,
            document: document,
            city: 'Londrina',
            state: 'PR',
            cachedAt: now,
          ),
        );

    Future<void> insertProduct(
      String uuid,
      String sku,
      String name, {
      bool active = true,
    }) => db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            uuid: uuid,
            sku: sku,
            name: name,
            unit: 'UN',
            priceCents: 1000,
            active: Value(active),
            cachedAt: now,
          ),
        );

    Future<void> seedCustomers() async {
      await insertCustomer('c-otica', 'Ótica São João', '11.222.333/0001-81');
      await insertCustomer('c-acougue', 'Açougue Boi Bom', '44555666000172');
      await insertCustomer(
        'c-mercado',
        'Mercado Central',
        '77.888.999/0001-10',
      );
    }

    Future<void> seedProducts() async {
      await insertProduct('p-cafe', 'CAF-500', 'Café Torrado 500g');
      await insertProduct('p-acucar', 'ACU-1KG', 'Açúcar Refinado 1kg');
      await insertProduct(
        'p-feijao',
        'FEI-1KG',
        'Feijão Carioca 1kg',
        active: false,
      );
      await insertProduct('p-arroz', 'ARR-5KG', 'Arroz Tipo 1 5kg');
    }

    Future<List<String>> customerUuids(String query) async =>
        (await repository.watchCustomers(query: query).first)
            .map((c) => c.uuid)
            .toList();

    Future<List<String>> productUuids(
      String query, {
      bool activeOnly = false,
    }) async =>
        (await repository
                .watchProducts(query: query, activeOnly: activeOnly)
                .first)
            .map((p) => p.uuid)
            .toList();

    test('clientes sem busca vêm todos, ordenados por nome', () async {
      await seedCustomers();

      expect(await customerUuids(''), ['c-acougue', 'c-mercado', 'c-otica']);
    });

    test('busca de cliente ignora acentos e maiúsculas', () async {
      await seedCustomers();

      expect(await customerUuids('otica sao'), ['c-otica']);
      expect(await customerUuids('ÓTICA'), ['c-otica']);
      expect(await customerUuids('acougue'), ['c-acougue']);
      expect(await customerUuids('mercado'), ['c-mercado']);
      expect(await customerUuids('padaria'), isEmpty);
    });

    test('busca de cliente pelo CNPJ com e sem máscara', () async {
      await seedCustomers();

      // Cadastro com máscara, busca sem.
      expect(await customerUuids('11222333000181'), ['c-otica']);
      // Cadastro sem máscara, busca com.
      expect(await customerUuids('44.555.666/0001-72'), ['c-acougue']);
      // Trecho do CNPJ.
      expect(await customerUuids('77.888'), ['c-mercado']);
    });

    test('a lista de clientes reemite quando o cache muda', () async {
      await seedCustomers();
      final emissions = repository
          .watchCustomers(query: 'padaria')
          .map((list) => [for (final c in list) c.uuid]);
      final expectation = expectLater(
        emissions,
        emitsInOrder(<Object>[
          isEmpty,
          ['c-padaria'],
        ]),
      );
      await Future<void>.delayed(Duration.zero);

      await insertCustomer('c-padaria', 'Padaria Pão Quente', '1');

      await expectation;
    });

    test('produtos sem busca vêm todos, ordenados por nome', () async {
      await insertProduct('p-c', 'SKU-C', 'Café Torrado 500g');
      await insertProduct('p-a', 'SKU-A', 'Arroz Tipo 1 5kg');
      await insertProduct('p-b', 'SKU-B', 'Biscoito Maria 400g');

      expect(await productUuids(''), ['p-a', 'p-b', 'p-c']);
    });

    test('ordenação por nome ignora acentos e maiúsculas (pt-BR)', () async {
      await seedProducts();
      await insertProduct('p-banana', 'BAN-1', 'banana nanica');

      expect(await productUuids(''), [
        'p-acucar',
        'p-arroz',
        'p-banana',
        'p-cafe',
        'p-feijao',
      ]);
    });

    test('busca de produto pelo nome sem acentos nem maiúsculas', () async {
      await seedProducts();

      expect(await productUuids('acucar'), ['p-acucar']);
      expect(await productUuids('CAFÉ'), ['p-cafe']);
      expect(await productUuids('1kg'), ['p-acucar', 'p-feijao']);
    });

    test('busca de produto pelo SKU', () async {
      await seedProducts();

      expect(await productUuids('CAF-500'), ['p-cafe']);
      expect(await productUuids('arr-5'), ['p-arroz']);
    });

    test('activeOnly deixa os produtos inativos de fora', () async {
      await seedProducts();

      expect(
        await productUuids('', activeOnly: true),
        unorderedEquals(['p-acucar', 'p-arroz', 'p-cafe']),
      );
      expect(await productUuids('feijao', activeOnly: true), isEmpty);
      expect(await productUuids('feijao'), ['p-feijao']);
    });

    test('produto em cache traz SKU, preço, unidade e situação', () async {
      await seedProducts();

      final products = await repository.watchProducts(query: 'feijão').first;

      expect(products.single.sku, 'FEI-1KG');
      expect(products.single.priceCents, 1000);
      expect(products.single.unit, ProductUnit.un);
      expect(products.single.active, isFalse);
    });

    test('getCustomer devolve o cliente em cache ou null', () async {
      await seedCustomers();

      final customer = await repository.getCustomer('c-otica');

      expect(customer?.name, 'Ótica São João');
      expect(customer?.document, '11.222.333/0001-81');
      expect(customer?.city, 'Londrina');
      expect(customer?.state, 'PR');
      expect(await repository.getCustomer('nao-existe'), isNull);
    });

    test('productsByUuid devolve só os que estão em cache, por uuid', () async {
      await seedProducts();

      final products = await repository.productsByUuid([
        'p-cafe',
        'p-feijao',
        'p-cafe',
        'nao-existe',
      ]);

      expect(products.keys, unorderedEquals(['p-cafe', 'p-feijao']));
      expect(products['p-cafe']?.name, 'Café Torrado 500g');
      expect(products['p-feijao']?.active, isFalse);
    });

    test('productsByUuid sem uuids devolve vazio', () async {
      await seedProducts();

      expect(await repository.productsByUuid(const []), isEmpty);
    });

    test('hasProducts diz se o catálogo de produtos já foi baixado', () async {
      expect(await repository.hasProducts(), isFalse);

      await seedCustomers();
      expect(await repository.hasProducts(), isFalse);

      await insertProduct('p-1', 'SKU-1', 'Produto 1', active: false);
      expect(await repository.hasProducts(), isTrue);
    });
  });
}
