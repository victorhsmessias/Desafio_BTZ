import 'dart:async';

import 'package:flutter/foundation.dart' show immutable, listEquals, mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/sync/connectivity.dart';
import '../../../core/utils/clock.dart';
import '../../auth/presentation/session_notifier.dart';
import '../../catalog/data/catalog_repository.dart';
import '../data/last_refresh_store.dart';
import '../data/orders_repository.dart';
import '../domain/order.dart';
import '../domain/order_status.dart';
import 'order_error_messages.dart';

@immutable
class OrdersListState {
  const OrdersListState({
    this.orders = const [],
    this.cacheLoaded = false,
    this.filter,
    this.query = '',
    this.page = 0,
    this.hasMore = false,
    this.counts,
    this.isRefreshing = false,
    this.isLoadingMore = false,
    this.refreshError,
    this.loadMoreError,
    this.lastUpdatedAt,
  });

  static const Object _unset = Object();

  final List<Order> orders;
  final bool cacheLoaded;
  final OrderStatus? filter;
  final String query;
  final int page;
  final bool hasMore;
  final Map<OrderStatus, int>? counts;

  final bool isRefreshing;
  final bool isLoadingMore;
  final Object? refreshError;
  final Object? loadMoreError;
  final DateTime? lastUpdatedAt;

  int? get selectedCount {
    final counts = this.counts;
    if (counts == null) return null;
    final filter = this.filter;
    return filter == null
        ? counts.values.fold<int>(0, (sum, n) => sum + n)
        : counts[filter] ?? 0;
  }

  bool get isFiltered => filter != null || query.trim().isNotEmpty;

  bool get showSkeleton =>
      !cacheLoaded || (orders.isEmpty && isRefreshing && refreshError == null);

  bool get _hasSavedOrders => counts?.values.any((n) => n > 0) ?? false;

  bool get showFullError =>
      cacheLoaded &&
      orders.isEmpty &&
      !isRefreshing &&
      refreshError != null &&
      !_hasSavedOrders;

  bool get showEmpty =>
      cacheLoaded &&
      orders.isEmpty &&
      !isRefreshing &&
      (refreshError == null || _hasSavedOrders);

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
    Map<OrderStatus, int>? counts,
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
      counts: counts ?? this.counts,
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
      mapEquals(other.counts, counts) &&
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
    Object.hashAllUnordered(
      counts?.entries.map((e) => (e.key, e.value)) ?? const [],
    ),
    isRefreshing,
    isLoadingMore,
    refreshError,
    loadMoreError,
    lastUpdatedAt,
  );
}

class OrdersListNotifier extends Notifier<OrdersListState> {
  StreamSubscription<List<Order>>? _subscription;
  StreamSubscription<Map<OrderStatus, int>>? _counts;
  String? _ownerUuid;

  /// Muda a cada busca nova, para ignorar respostas antigas que chegam depois.
  int _generation = 0;

  OrdersRepository get _repository => ref.read(ordersRepositoryProvider);

  @override
  OrdersListState build() {
    final ownerUuid = ref.watch(currentUserProvider.select((u) => u?.uuid));
    ref.onDispose(() {
      _subscription?.cancel();
      _subscription = null;
      _counts?.cancel();
      _counts = null;
      _generation++;
    });
    _ownerUuid = ownerUuid;
    if (ownerUuid == null) return const OrdersListState(cacheLoaded: true);

    _watch(filter: null, query: '');
    _watchCounts(ownerUuid);
    ref.listen(onlineProvider, (_, online) {
      if (online) unawaited(refresh());
    });
    Future.microtask(() {
      if (!ref.mounted) return;
      unawaited(refresh());
      unawaited(_restoreLastUpdate(ownerUuid));
    });
    return const OrdersListState(isRefreshing: true);
  }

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
      final now = ref.read(clockProvider)();
      state = state.copyWith(
        isRefreshing: false,
        page: 1,
        hasMore: meta.hasMore,
        lastUpdatedAt: now,
      );
      unawaited(_saveLastUpdate(owner, now));
    } on Object catch (error) {
      if (!_isCurrent(generation)) return;
      state = state.copyWith(isRefreshing: false, refreshError: error);
      _recheckConnection(error);
    }
  }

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
      );
    } on Object catch (error) {
      if (!_isCurrent(generation)) return;
      state = state.copyWith(isLoadingMore: false, loadMoreError: error);
      _recheckConnection(error);
    }
  }

  Future<void> retryLoadMore() async {
    state = state.copyWith(loadMoreError: null);
    await loadMore();
  }

  Future<void> setFilter(OrderStatus? filter) async {
    if (filter == state.filter || _ownerUuid == null) return;
    state = state.copyWith(filter: filter, page: 0, hasMore: false);
    _watch(filter: filter, query: state.query);
    await refresh();
  }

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

  void _watchCounts(String owner) {
    _counts = _repository.watchStatusCounts(owner).listen((counts) {
      if (ref.mounted) state = state.copyWith(counts: counts);
    }, onError: (Object _) {});
  }

  void _recheckConnection(Object error) {
    if (isOfflineError(error)) ref.read(onlineProvider.notifier).recheck();
  }

  Future<void> _restoreLastUpdate(String owner) async {
    try {
      final saved = await ref.read(lastRefreshStoreProvider).read(owner);
      if (!ref.mounted || saved == null || _ownerUuid != owner) return;
      if (state.lastUpdatedAt == null) {
        state = state.copyWith(lastUpdatedAt: saved);
      }
    } on Object {
      return;
    }
  }

  Future<void> _saveLastUpdate(String owner, DateTime value) async {
    try {
      await ref.read(lastRefreshStoreProvider).save(owner, value);
    } on Object {
      return;
    }
  }

  Future<void> _refreshCatalog({required bool force}) async {
    final catalog = ref.read(catalogRepositoryProvider);
    try {
      await (force ? catalog.refresh() : catalog.refreshIfStale());
    } on Object {
      // O catálogo é só apoio: a falha não atrapalha a lista.
    }
  }

  bool _isCurrent(int generation) => ref.mounted && generation == _generation;
}

final ordersListProvider =
    NotifierProvider<OrdersListNotifier, OrdersListState>(
      OrdersListNotifier.new,
    );
