import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/utils/clock.dart';
import '../../../core/utils/text_search.dart';
import '../domain/customer.dart';
import '../domain/product.dart';
import 'catalog_api.dart';

/// Cache do catálogo (clientes e produtos) no SQLite, para o formulário de
/// pedido funcionar offline.
///
/// O catálogo é do candidato (da API key), não do usuário logado: as tabelas
/// não têm dono. Cada atualização baixa a lista inteira e troca o cache por
/// ela, então o que foi excluído no servidor some daqui também.
class CatalogRepository {
  CatalogRepository({
    required this._api,
    required this._db,
    required this._clock,
  });

  final CatalogApi _api;
  final AppDatabase _db;
  final Clock _clock;

  /// Idade máxima do cache antes de [refreshIfStale] baixar de novo.
  static const maxAge = Duration(hours: 6);

  Future<void>? _running;

  // ---------------------------------------------------------------------------
  // Leitura (SQLite)

  /// Clientes em cache por nome, filtrados por [query] (nome sem acentos nem
  /// maiúsculas, ou CNPJ com ou sem máscara).
  Stream<List<Customer>> watchCustomers({String query = ''}) {
    final matches = TextSearch.nameOrDocument(query);
    return _db
        .select(_db.customers)
        .watch()
        .map(
          (rows) => _byName([
            for (final row in rows)
              if (matches(row.name, row.document)) _toCustomer(row),
          ], (c) => c.name),
        );
  }

  /// Produtos em cache por nome, filtrados por [query] (nome ou SKU). Com
  /// [activeOnly], só os que podem entrar em pedidos.
  Stream<List<Product>> watchProducts({
    String query = '',
    bool activeOnly = false,
  }) {
    final matches = TextSearch.anyField(query);
    final select = _db.select(_db.products);
    if (activeOnly) select.where((p) => p.active.equals(true));
    return select.watch().map(
      (rows) => _byName([
        for (final row in rows)
          if (matches([row.name, row.sku])) _toProduct(row),
      ], (p) => p.name),
    );
  }

  /// Ordena por nome como em pt-BR, sem diferenciar acentos nem maiúsculas.
  /// O `ORDER BY` do SQLite é binário ("Arroz" antes de "Açúcar").
  static List<T> _byName<T>(List<T> items, String Function(T) name) {
    final keyed = [
      for (final item in items) (TextSearch.fold(name(item)), item),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, item) in keyed) item];
  }

  /// Cliente em cache, ou `null`.
  Future<Customer?> getCustomer(String uuid) async {
    final row = await (_db.select(
      _db.customers,
    )..where((c) => c.uuid.equals(uuid))).getSingleOrNull();
    return row == null ? null : _toCustomer(row);
  }

  /// Produtos em cache por uuid (os que não estão no cache ficam de fora).
  Future<Map<String, Product>> productsByUuid(Iterable<String> uuids) async {
    final set = uuids.toSet();
    if (set.isEmpty) return const {};
    final rows = await (_db.select(
      _db.products,
    )..where((p) => p.uuid.isIn(set))).get();
    return {for (final row in rows) row.uuid: _toProduct(row)};
  }

  /// `true` se o catálogo de produtos já foi baixado (há algum em cache).
  Future<bool> hasProducts() async {
    final count = _db.products.uuid.count();
    final query = _db.selectOnly(_db.products)..addColumns([count]);
    return (await query.map((row) => row.read(count)).getSingle() ?? 0) > 0;
  }

  static Customer _toCustomer(CustomerRow r) => Customer(
    uuid: r.uuid,
    name: r.name,
    document: r.document,
    city: r.city,
    state: r.state,
    phone: r.phone,
  );

  static Product _toProduct(ProductRow r) => Product(
    uuid: r.uuid,
    sku: r.sku,
    name: r.name,
    unit: ProductUnit.fromApi(r.unit),
    priceCents: r.priceCents,
    active: r.active,
  );

  // ---------------------------------------------------------------------------
  // Atualização (API → SQLite)

  /// Baixa clientes e produtos. Chamadas simultâneas reaproveitam a mesma.
  ///
  /// Lança `ApiException`; o cache anterior fica intacto se falhar.
  Future<void> refresh() => _running ??= _refreshBoth().whenComplete(() {
    _running = null;
  });

  /// Baixa só se o cache estiver vazio ou mais velho que [maxAge].
  Future<void> refreshIfStale() async {
    if (await isStale()) await refresh();
  }

  /// `true` se faltar clientes ou produtos, ou se algum estiver velho.
  Future<bool> isStale() async {
    final oldestCustomer = await _oldest(_db.customers, _db.customers.cachedAt);
    final oldestProduct = await _oldest(_db.products, _db.products.cachedAt);
    if (oldestCustomer == null || oldestProduct == null) return true;
    final limit = _clock().subtract(maxAge);
    return oldestCustomer.isBefore(limit) || oldestProduct.isBefore(limit);
  }

  Future<void> refreshCustomers() async {
    final customers = await _fetchAll(_api.customers);
    final now = _clock().toUtc();
    await _db.transaction(() async {
      await _db.batch((batch) {
        batch.insertAllOnConflictUpdate(_db.customers, [
          for (final c in customers) _customerRow(c, now),
        ]);
      });
      await (_db.delete(
        _db.customers,
      )..where((t) => t.uuid.isNotIn(customers.map((c) => c.uuid)))).go();
    });
  }

  Future<void> refreshProducts() async {
    final products = await _fetchAll(_api.products);
    final now = _clock().toUtc();
    await _db.transaction(() async {
      await _db.batch((batch) {
        batch.insertAllOnConflictUpdate(_db.products, [
          for (final p in products) _productRow(p, now),
        ]);
      });
      await (_db.delete(
        _db.products,
      )..where((t) => t.uuid.isNotIn(products.map((p) => p.uuid)))).go();
    });
  }

  Future<void> _refreshBoth() async {
    // Em sequência: a API tem limite por chave e o catálogo é pequeno.
    await refreshCustomers();
    await refreshProducts();
  }

  /// Percorre todas as páginas até `meta.last_page`.
  static Future<List<T>> _fetchAll<T>(
    Future<Paged<T>> Function({required int page}) fetch,
  ) async {
    final items = <T>[];
    var page = 1;
    while (true) {
      final result = await fetch(page: page);
      items.addAll(result.items);
      if (!result.meta.hasMore || result.items.isEmpty) return items;
      page = result.meta.currentPage + 1;
    }
  }

  Future<DateTime?> _oldest(
    TableInfo<Table, Object?> table,
    GeneratedColumn<DateTime> column,
  ) {
    final oldest = column.min();
    final query = _db.selectOnly(table)..addColumns([oldest]);
    return query.map((row) => row.read(oldest)).getSingle();
  }

  static CustomersCompanion _customerRow(Customer c, DateTime cachedAt) =>
      CustomersCompanion.insert(
        uuid: c.uuid,
        name: c.name,
        document: c.document,
        city: c.city,
        state: c.state,
        phone: Value(c.phone),
        cachedAt: cachedAt,
      );

  static ProductsCompanion _productRow(Product p, DateTime cachedAt) =>
      ProductsCompanion.insert(
        uuid: p.uuid,
        sku: p.sku,
        name: p.name,
        unit: p.unit.apiValue,
        priceCents: p.priceCents,
        active: Value(p.active),
        cachedAt: cachedAt,
      );
}

final catalogRepositoryProvider = Provider<CatalogRepository>(
  (ref) => CatalogRepository(
    api: ref.watch(catalogApiProvider),
    db: ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  ),
);
