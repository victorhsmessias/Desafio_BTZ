import 'dart:async';

import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/clock.dart';
import '../../auth/presentation/session_notifier.dart';
import '../../catalog/data/catalog_repository.dart';
import '../data/orders_repository.dart';
import '../domain/order.dart';
import '../domain/order_status.dart';

/// Estado da lista de pedidos.
///
/// [orders] vem sempre do SQLite (stream); a paginação só decide quais
/// páginas buscar na API para alimentar o banco.
@immutable
class OrdersListState {
  const OrdersListState({
    this.orders = const [],
    this.cacheLoaded = false,
    this.filter,
    this.query = '',
    this.page = 0,
    this.hasMore = false,
    this.total,
    this.isRefreshing = false,
    this.isLoadingMore = false,
    this.refreshError,
    this.loadMoreError,
    this.lastUpdatedAt,
  });

  static const Object _unset = Object();

  final List<Order> orders;

  /// O banco já respondeu ao menos uma vez.
  final bool cacheLoaded;

  /// Filtro de status (`null` = todos).
  final OrderStatus? filter;

  /// Busca local por cliente ou CNPJ.
  final String query;

  /// Última página buscada nesta sessão (0 = nenhuma).
  final int page;

  /// A API tem mais páginas depois de [page] (`meta.last_page`).
  final bool hasMore;

  /// Total de pedidos no servidor para o [filter] (`meta.total`).
  final int? total;

  final bool isRefreshing;
  final bool isLoadingMore;
  final Object? refreshError;
  final Object? loadMoreError;

  /// Hora da última atualização bem-sucedida da primeira página.
  final DateTime? lastUpdatedAt;

  /// Busca ou filtro ativos: o vazio quer dizer "nada encontrado".
  bool get isFiltered => filter != null || query.trim().isNotEmpty;

  /// Skeleton: o banco ainda não respondeu, ou não há nada salvo e a
  /// primeira busca está em andamento.
  bool get showSkeleton =>
      !cacheLoaded || (orders.isEmpty && isRefreshing && refreshError == null);

  /// Erro em tela cheia: nada salvo no aparelho e a busca falhou.
  bool get showFullError =>
      cacheLoaded && orders.isEmpty && !isRefreshing && refreshError != null;

  bool get showEmpty =>
      cacheLoaded && orders.isEmpty && !isRefreshing && refreshError == null;

  /// Pode pedir a próxima página agora.
  bool get canLoadMore =>
      hasMore &&
      page > 0 &&
      !isRefreshing &&
      !isLoadingMore &&
      loadMoreError == null;

  OrdersListState copyWith({
    List<Order>? orders,
    bool? cacheLoaded,
    Object? filter = _unset,
    String? query,
    int? page,
    bool? hasMore,
    Object? total = _unset,
    bool? isRefreshing,
    bool? isLoadingMore,
    Object? refreshError = _unset,
    Object? loadMoreError = _unset,
    DateTime? lastUpdatedAt,
  }) {
    return OrdersListState(
      orders: orders ?? this.orders,
      cacheLoaded: cacheLoaded ?? this.cacheLoaded,
      filter: identical(filter, _unset) ? this.filter : filter as OrderStatus?,
      query: query ?? this.query,
      page: page ?? this.page,
      hasMore: hasMore ?? this.hasMore,
      total: identical(total, _unset) ? this.total : total as int?,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      refreshError: identical(refreshError, _unset)
          ? this.refreshError
          : refreshError,
      loadMoreError: identical(loadMoreError, _unset)
          ? this.loadMoreError
          : loadMoreError,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OrdersListState &&
      listEquals(other.orders, orders) &&
      other.cacheLoaded == cacheLoaded &&
      other.filter == filter &&
      other.query == query &&
      other.page == page &&
      other.hasMore == hasMore &&
      other.total == total &&
      other.isRefreshing == isRefreshing &&
      other.isLoadingMore == isLoadingMore &&
      other.refreshError == refreshError &&
      other.loadMoreError == loadMoreError &&
      other.lastUpdatedAt == lastUpdatedAt;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(orders),
    cacheLoaded,
    filter,
    query,
    page,
    hasMore,
    total,
    isRefreshing,
    isLoadingMore,
    refreshError,
    loadMoreError,
    lastUpdatedAt,
  );
}

/// Lista paginada de pedidos (R3).
///
/// Lê do SQLite por stream e busca as páginas de `GET /orders` para
/// alimentar o banco: a tela nunca espera a rede para mostrar o que já está
/// salvo. Refeita do zero quando o usuário logado muda.
class OrdersListNotifier extends Notifier<OrdersListState> {
  StreamSubscription<List<Order>>? _subscription;
  String? _ownerUuid;

  /// Muda a cada refresh, filtro ou troca de usuário: respostas de buscas
  /// antigas que chegam depois são ignoradas (o banco já foi alimentado).
  int _generation = 0;

  OrdersRepository get _repository => ref.read(ordersRepositoryProvider);

  @override
  OrdersListState build() {
    final ownerUuid = ref.watch(currentUserProvider.select((u) => u?.uuid));
    ref.onDispose(() {
      _subscription?.cancel();
      _subscription = null;
      _generation++;
    });
    _ownerUuid = ownerUuid;
    if (ownerUuid == null) return const OrdersListState(cacheLoaded: true);

    _watch(filter: null, query: '');
    Future.microtask(() {
      if (ref.mounted) unawaited(refresh());
    });
    return const OrdersListState(isRefreshing: true);
  }

  /// Busca a primeira página de novo (abertura, pull-to-refresh, "Tentar de
  /// novo"). Com [includeCatalog], também atualiza o catálogo em cache.
  Future<void> refresh({bool includeCatalog = false}) async {
    final owner = _ownerUuid;
    if (owner == null) return;
    final generation = ++_generation;
    final filter = state.filter;
    state = state.copyWith(
      isRefreshing: true,
      isLoadingMore: false,
      refreshError: null,
      loadMoreError: null,
    );
    unawaited(_refreshCatalog(force: includeCatalog));
    try {
      final meta = await _repository.fetchPage(
        ownerUuid: owner,
        page: 1,
        status: filter,
      );
      if (!_isCurrent(generation)) return;
      state = state.copyWith(
        isRefreshing: false,
        page: 1,
        hasMore: meta.hasMore,
        total: meta.total,
        lastUpdatedAt: ref.read(clockProvider)(),
      );
    } on Object catch (error) {
      if (!_isCurrent(generation)) return;
      state = state.copyWith(isRefreshing: false, refreshError: error);
    }
  }

  /// Busca a próxima página (scroll infinito). Não faz nada se não há mais
  /// páginas ou se já há uma busca em andamento.
  Future<void> loadMore() async {
    final owner = _ownerUuid;
    if (owner == null || !state.canLoadMore) return;
    final generation = _generation;
    final next = state.page + 1;
    state = state.copyWith(isLoadingMore: true, loadMoreError: null);
    try {
      final meta = await _repository.fetchPage(
        ownerUuid: owner,
        page: next,
        status: state.filter,
      );
      if (!_isCurrent(generation)) return;
      state = state.copyWith(
        isLoadingMore: false,
        page: next,
        hasMore: meta.hasMore,
        total: meta.total,
      );
    } on Object catch (error) {
      if (!_isCurrent(generation)) return;
      // Os pedidos já carregados continuam: eles vêm do banco.
      state = state.copyWith(isLoadingMore: false, loadMoreError: error);
    }
  }

  /// "Tentar de novo" do rodapé.
  Future<void> retryLoadMore() async {
    state = state.copyWith(loadMoreError: null);
    await loadMore();
  }

  /// Troca o filtro de status: relê o banco e busca a primeira página dele.
  Future<void> setFilter(OrderStatus? filter) async {
    if (filter == state.filter || _ownerUuid == null) return;
    state = state.copyWith(
      filter: filter,
      page: 0,
      hasMore: false,
      total: null,
    );
    _watch(filter: filter, query: state.query);
    await refresh();
  }

  /// Busca local por cliente ou CNPJ (a API não busca texto em `/orders`).
  void setQuery(String query) {
    if (query == state.query || _ownerUuid == null) return;
    state = state.copyWith(query: query);
    _watch(filter: state.filter, query: query);
  }

  void _watch({required OrderStatus? filter, required String query}) {
    final owner = _ownerUuid;
    if (owner == null) return;
    _subscription?.cancel();
    _subscription = _repository
        .watchOrders(ownerUuid: owner, status: filter, query: query)
        .listen(
          (orders) {
            if (!ref.mounted) return;
            state = state.copyWith(orders: orders, cacheLoaded: true);
          },
          onError: (Object error) {
            if (!ref.mounted) return;
            state = state.copyWith(cacheLoaded: true, refreshError: error);
          },
        );
  }

  Future<void> _refreshCatalog({required bool force}) async {
    final catalog = ref.read(catalogRepositoryProvider);
    try {
      await (force ? catalog.refresh() : catalog.refreshIfStale());
    } on Object {
      // Catálogo é cache de apoio: falha aqui não atrapalha a lista. O 401 da
      // chave já é avisado pelo interceptor.
    }
  }

  bool _isCurrent(int generation) => ref.mounted && generation == _generation;
}

final ordersListProvider =
    NotifierProvider<OrdersListNotifier, OrdersListState>(
      OrdersListNotifier.new,
    );
