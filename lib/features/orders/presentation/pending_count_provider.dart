import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/session_notifier.dart';
import '../data/orders_repository.dart';

final pendingCountProvider = StreamProvider.autoDispose<int>((ref) {
  final owner = ref.watch(currentUserProvider.select((u) => u?.uuid));
  if (owner == null) return Stream.value(0);
  return ref.watch(ordersRepositoryProvider).watchPendingCount(owner);
});
