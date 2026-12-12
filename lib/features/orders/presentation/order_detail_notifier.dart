import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/session_notifier.dart';
import '../data/orders_repository.dart';
import '../domain/order_detail.dart';
import '../domain/order_failures.dart';

final orderDetailProvider = StreamProvider.autoDispose
    .family<OrderDetail?, String>((ref, localId) {
      final owner = ref.watch(currentUserProvider.select((u) => u?.uuid));
      if (owner == null) return Stream.value(null);
      return ref
          .watch(ordersRepositoryProvider)
          .watchOrder(ownerUuid: owner, localId: localId);
    }, retry: _noRetry);

class OrderDetailFetchNotifier extends AsyncNotifier<void> {
  OrderDetailFetchNotifier(this.localId);

  final String localId;

  @override
  Future<void> build() async {
    final owner = ref.watch(currentUserProvider.select((u) => u?.uuid));
    if (owner == null) return;
    await ref
        .read(ordersRepositoryProvider)
        .fetchDetail(ownerUuid: owner, localId: localId);
  }

  void retry() => ref.invalidateSelf();
}

final orderDetailFetchProvider = AsyncNotifierProvider.autoDispose
    .family<OrderDetailFetchNotifier, void, String>(
      OrderDetailFetchNotifier.new,
      retry: _noRetry,
    );

final detailRefreshFailedProvider = Provider.autoDispose.family<bool, String>((
  ref,
  localId,
) {
  final fetch = ref.watch(orderDetailFetchProvider(localId));
  final cached = ref.watch(orderDetailProvider(localId)).value;
  return fetch.hasError &&
      !fetch.isLoading &&
      fetch.error is! OrderNotFoundException &&
      cached != null &&
      cached.order.itemsLoaded;
});

Duration? _noRetry(int retryCount, Object error) => null;
