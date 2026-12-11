import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/order.dart';
import '../domain/order_detail.dart';
import '../domain/order_failures.dart';
import '../domain/order_item.dart';
import '../domain/order_status.dart';
import 'models/order_dto.dart';
import 'orders_api.dart';

/// Pedidos: o SQLite é a fonte de leitura; a API só alimenta o banco.
///
/// O cache é separado por usuário (`ownerUuid` é quem está logado). O que a
/// API devolve já respeita a visibilidade: o vendedor recebe só os próprios
/// pedidos e o admin recebe todos.
class OrdersRepository {
  OrdersRepository({
    required this._api,
    required this._db,
    required this._newId,
  });

  /// Tamanho da página da lista.
  static const defaultPerPage = 20;

  final OrdersApi _api;
  final AppDatabase _db;
  final IdGenerator _newId;

  /// Pedidos do usuário em cache, mais novos primeiro.
  ///
  /// [query] busca no nome do cliente (sem diferenciar maiúsculas nem
  /// acentos) e no CNPJ (com ou sem máscara).
  ///
  /// A busca roda em Dart sobre o resultado: o `lower()` do SQLite só trata
  /// ASCII ("ÓTICA" não acharia "ótica"), e o cache de um usuário é pequeno.
  Stream<List<Order>> watchOrders({
    required String ownerUuid,
    OrderStatus? status,
    String query = '',
  }) {
    final select = _db.select(_db.orders)
      ..where((o) => o.ownerUserUuid.equals(ownerUuid));
    if (status != null) {
      select.where((o) => o.status.equalsValue(status));
    }
    select.orderBy([
      (o) => OrderingTerm.desc(o.createdAt),
      (o) => OrderingTerm.asc(o.localId),
    ]);
    final matches = searchMatcher(query);
    return select.watch().map(
      (rows) => [
        for (final row in rows)
          if (matches(row.customerName, row.customerDocument)) _toOrder(row),
      ],
    );
  }

  /// Filtro da busca por cliente: nome sem diferenciar maiúsculas nem
  /// acentos, ou CNPJ comparando só os dígitos.
  static bool Function(String name, String? document) searchMatcher(
    String query,
  ) {
    final term = foldText(query.trim());
    if (term.isEmpty) return (_, _) => true;
    final digits = query.replaceAll(RegExp(r'\D'), '');
    return (name, document) {
      if (foldText(name).contains(term)) return true;
      if (digits.isEmpty || document == null) return false;
      return document.replaceAll(RegExp(r'\D'), '').contains(digits);
    };
  }

  static const _accents = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  static const _plain = 'aaaaaeeeeiiiiooooouuuucn';

  /// Minúsculas e sem acentos: `"Ótica São João"` → `"otica sao joao"`.
  static String foldText(String value) {
    final lower = value.toLowerCase();
    final buffer = StringBuffer();
    for (final char in lower.split('')) {
      final index = _accents.indexOf(char);
      buffer.write(index < 0 ? char : _plain[index]);
    }
    return buffer.toString();
  }

  /// Detalhe do pedido em cache, com itens, SKU e cidade do cliente.
  ///
  /// Emite `null` se o pedido não existe (ou foi removido) no aparelho.
  Stream<OrderDetail?> watchOrder({
    required String ownerUuid,
    required String localId,
  }) {
    // Reemite a cada mudança nas tabelas que compõem o detalhe.
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {_db.orders, _db.orderItems, _db.customers, _db.products},
        )
        .watch()
        .asyncMap((_) => _loadDetail(ownerUuid, localId))
        .distinct();
  }

  /// Busca a página [page] de `GET /orders` e grava no banco.
  ///
  /// Também remove do cache os pedidos que sumiram do servidor no trecho
  /// coberto pela página (ver [_reconcile]). Lança `ApiException` sem tocar
  /// no banco.
  Future<PageMeta> fetchPage({
    required String ownerUuid,
    required int page,
    int perPage = defaultPerPage,
    OrderStatus? status,
  }) async {
    final result = await _api.list(
      page: page,
      perPage: perPage,
      status: status,
    );
    await _db.transaction(() async {
      for (final dto in result.items) {
        await _upsert(ownerUuid, dto);
      }
      await _reconcile(ownerUuid, result, status);
    });
    return result.meta;
  }

  /// Baixa o pedido com os itens (`GET /orders/{uuid}`) e grava no banco,
  /// marcando `items_loaded` para ele abrir offline depois.
  ///
  /// Lança [OrderNotFoundException] se o pedido não está no aparelho ou se a
  /// API responde 404 (nesse caso ele sai do cache). Outros erros saem como
  /// `ApiException`, sem tocar no banco.
  Future<void> fetchDetail({
    required String ownerUuid,
    required String localId,
  }) async {
    final row = await _findByLocalId(ownerUuid, localId);
    if (row == null) throw OrderNotFoundException(localId);
    final serverUuid = row.serverUuid;
    // Pedido só local (fase 5): os itens já estão no aparelho.
    if (serverUuid == null) return;

    final OrderDto dto;
    try {
      dto = await _api.get(serverUuid);
    } on ApiException catch (error) {
      if (error.isNotFound) {
        // Fase 3: só há pedidos sincronizados no cache, então o 404 quer dizer
        // excluído no servidor. Na fase 5, pedido com pendência vira conflito.
        await (_db.delete(
          _db.orders,
        )..where((o) => o.localId.equals(row.localId))).go();
        throw OrderNotFoundException(localId);
      }
      rethrow;
    }
    await _db.transaction(() => _upsert(ownerUuid, dto));
  }

  // ---------------------------------------------------------------------------
  // Gravação

  /// Grava o pedido do servidor, reaproveitando o `local_id` se ele já está
  /// no cache do dono.
  ///
  /// Com itens (detalhe), troca os itens e marca `items_loaded`. Sem itens
  /// (lista), mantém os itens em cache só se a `version` não mudou; se mudou,
  /// eles estão velhos e saem.
  Future<void> _upsert(String ownerUuid, OrderDto dto) async {
    final existing =
        await (_db.select(_db.orders)..where(
              (o) =>
                  o.ownerUserUuid.equals(ownerUuid) &
                  o.serverUuid.equals(dto.uuid),
            ))
            .getSingleOrNull();
    // Resposta atrasada (ex.: a lista saiu antes do detalhe e chegou depois):
    // não troca uma versão mais nova por uma mais velha.
    final cachedVersion = existing?.version;
    if (cachedVersion != null && dto.version < cachedVersion) return;

    final localId = existing?.localId ?? _newId();
    final items = dto.items;
    final versionChanged = existing != null && existing.version != dto.version;
    final itemsLoaded =
        items != null ||
        (existing != null && !versionChanged && existing.itemsLoaded);

    await _db
        .into(_db.orders)
        .insertOnConflictUpdate(
          OrdersCompanion.insert(
            localId: localId,
            serverUuid: Value(dto.uuid),
            ownerUserUuid: ownerUuid,
            status: dto.status,
            customerUuid: dto.customer.uuid,
            customerName: dto.customer.name,
            customerDocument: Value(dto.customer.document),
            sellerUuid: Value(dto.seller?.uuid),
            sellerName: Value(dto.seller?.name),
            notes: Value(dto.notes),
            totalCents: dto.totalCents,
            version: Value(dto.version),
            createdAt: dto.createdAt.toUtc(),
            updatedAt: dto.updatedAt.toUtc(),
            itemsLoaded: Value(itemsLoaded),
          ),
        );

    if (items != null || versionChanged) {
      await (_db.delete(
        _db.orderItems,
      )..where((i) => i.orderLocalId.equals(localId))).go();
    }
    if (items != null) {
      await _db.batch((batch) {
        batch.insertAll(_db.orderItems, [
          for (final item in items)
            OrderItemsCompanion.insert(
              orderLocalId: localId,
              productUuid: item.productUuid,
              productName: item.productName,
              quantity: item.quantity,
              unitPriceCents: item.unitPriceCents,
              totalCents: item.totalCents,
              position: item.position,
            ),
        ]);
      });
    }
  }

  /// Remove do cache os pedidos sincronizados que deveriam ter vindo na
  /// página e não vieram (excluídos no servidor, ou fora do filtro agora).
  ///
  /// A página cobre o trecho entre o pedido mais novo e o mais antigo dela
  /// (a API ordena do mais novo para o mais antigo). A primeira página cobre
  /// também tudo o que for mais novo; a última, tudo o que for mais antigo.
  /// As pontas das páginas do meio ficam de fora (limite estrito), para não
  /// apagar um pedido com o mesmo horário que veio na página vizinha.
  ///
  /// Fase 5: só pedidos sem pendência (`sync_status = synced`) podem sair.
  Future<void> _reconcile(
    String ownerUuid,
    Paged<OrderDto> result,
    OrderStatus? status,
  ) async {
    final isFirst = result.meta.currentPage <= 1;
    final isLast = !result.meta.hasMore;
    if (result.items.isEmpty && !isFirst) return;

    final delete = _db.delete(_db.orders)
      ..where(
        (o) => o.ownerUserUuid.equals(ownerUuid) & o.serverUuid.isNotNull(),
      );
    if (status != null) delete.where((o) => o.status.equalsValue(status));

    if (result.items.isNotEmpty) {
      final dates = result.items.map((o) => o.createdAt.toUtc()).toList()
        ..sort();
      final oldest = dates.first;
      final newest = dates.last;
      delete.where(
        (o) => o.serverUuid.isNotIn(result.items.map((dto) => dto.uuid)),
      );
      if (!isFirst) {
        delete.where((o) => o.createdAt.isSmallerThanValue(newest));
      }
      if (!isLast) {
        delete.where((o) => o.createdAt.isBiggerThanValue(oldest));
      }
    }
    // Primeira página vazia: o servidor não tem nenhum pedido (no filtro).
    await delete.go();
  }

  // ---------------------------------------------------------------------------
  // Leitura

  Future<OrderRow?> _findByLocalId(String ownerUuid, String localId) =>
      (_db.select(_db.orders)..where(
            (o) =>
                o.ownerUserUuid.equals(ownerUuid) & o.localId.equals(localId),
          ))
          .getSingleOrNull();

  Future<OrderDetail?> _loadDetail(String ownerUuid, String localId) async {
    final row = await _findByLocalId(ownerUuid, localId);
    if (row == null) return null;
    final items =
        await (_db.select(_db.orderItems)
              ..where((i) => i.orderLocalId.equals(localId))
              ..orderBy([(i) => OrderingTerm.asc(i.position)]))
            .get();
    final customer = await (_db.select(
      _db.customers,
    )..where((c) => c.uuid.equals(row.customerUuid))).getSingleOrNull();
    final productUuids = items.map((i) => i.productUuid).toSet();
    final products = productUuids.isEmpty
        ? const <ProductRow>[]
        : await (_db.select(
            _db.products,
          )..where((p) => p.uuid.isIn(productUuids))).get();

    return OrderDetail(
      order: _toOrder(row, items),
      customerCity: customer?.city,
      customerState: customer?.state,
      skuByProduct: {for (final p in products) p.uuid: p.sku},
    );
  }

  static Order _toOrder(OrderRow r, [List<OrderItemRow>? items]) => Order(
    localId: r.localId,
    serverUuid: r.serverUuid,
    ownerUserUuid: r.ownerUserUuid,
    status: r.status,
    customer: OrderCustomer(
      uuid: r.customerUuid,
      name: r.customerName,
      document: r.customerDocument,
    ),
    seller: r.sellerUuid == null
        ? null
        : OrderSeller(uuid: r.sellerUuid!, name: r.sellerName ?? ''),
    notes: r.notes,
    totalCents: r.totalCents,
    version: r.version,
    createdAt: r.createdAt,
    updatedAt: r.updatedAt,
    itemsLoaded: r.itemsLoaded,
    items: [
      for (final i in items ?? const <OrderItemRow>[])
        OrderItem(
          productUuid: i.productUuid,
          productName: i.productName,
          quantity: i.quantity,
          unitPriceCents: i.unitPriceCents,
          totalCents: i.totalCents,
          position: i.position,
        ),
    ],
  );
}

final ordersRepositoryProvider = Provider<OrdersRepository>(
  (ref) => OrdersRepository(
    api: ref.watch(ordersApiProvider),
    db: ref.watch(appDatabaseProvider),
    newId: ref.watch(idGeneratorProvider),
  ),
);
