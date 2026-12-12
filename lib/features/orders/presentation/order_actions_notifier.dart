import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/domain/auth_user.dart';
import '../../auth/presentation/session_notifier.dart';
import '../data/orders_repository.dart';
import '../domain/order.dart';
import '../domain/order_status.dart';

enum OrderAction { send, invoice, delete }

class OrderPermissions {
  const OrderPermissions._({
    required this.canEdit,
    required this.canSend,
    required this.canInvoice,
    required this.canDelete,
  });

  factory OrderPermissions.of(Order order, AuthUser user) {
    final seller = order.seller;
    final isOwner =
        user.isAdmin ||
        order.ownerUserUuid == user.uuid &&
            (seller == null || seller.uuid == user.uuid);
    final draft = order.status == OrderStatus.draft && !order.hasConflict;
    return OrderPermissions._(
      canEdit: draft && isOwner,
      canSend: draft && isOwner,
      canInvoice:
          order.status == OrderStatus.sent &&
          user.isAdmin &&
          !order.hasConflict,
      canDelete: draft && isOwner,
    );
  }

  final bool canEdit;
  final bool canSend;
  final bool canInvoice;
  final bool canDelete;

  bool get hasActions => canEdit || canSend || canInvoice || canDelete;
}

class OrderActionsNotifier extends AsyncNotifier<OrderAction?> {
  OrderActionsNotifier(this.localId);

  final String localId;

  @override
  Future<OrderAction?> build() async => null;

  Future<bool> send() => _run(
    OrderAction.send,
    (repository, owner) => repository.changeStatus(
      ownerUuid: owner,
      localId: localId,
      target: OrderStatus.sent,
    ),
  );

  Future<bool> invoice() => _run(
    OrderAction.invoice,
    (repository, owner) => repository.changeStatus(
      ownerUuid: owner,
      localId: localId,
      target: OrderStatus.invoiced,
    ),
  );

  Future<bool> delete() => _run(
    OrderAction.delete,
    (repository, owner) =>
        repository.deleteOrder(ownerUuid: owner, localId: localId),
  );

  Future<bool> _run(
    OrderAction action,
    Future<void> Function(OrdersRepository repository, String owner) call,
  ) async {
    if (state.isLoading) return false;
    final owner = ref.read(currentUserProvider)?.uuid;
    if (owner == null) return false;
    state = const AsyncLoading<OrderAction?>();
    try {
      await call(ref.read(ordersRepositoryProvider), owner);
      if (ref.mounted) state = AsyncData(action);
      return true;
    } catch (error, stack) {
      if (ref.mounted) state = AsyncError(error, stack);
      return false;
    }
  }
}

final orderActionsProvider = AsyncNotifierProvider.autoDispose
    .family<OrderActionsNotifier, OrderAction?, String>(
      OrderActionsNotifier.new,
      retry: (_, _) => null,
    );
