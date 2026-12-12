import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/domain/auth_user.dart';
import '../../auth/presentation/session_notifier.dart';
import '../data/orders_repository.dart';
import '../domain/order.dart';
import '../domain/order_status.dart';

/// Ação do detalhe do pedido.
enum OrderAction { send, invoice, delete }

/// O que o usuário logado pode fazer com o pedido.
///
/// O vendedor só recebe os próprios pedidos, mas a regra fica explícita: o
/// dono (ou o admin) edita, envia e exclui rascunhos; só o admin fatura.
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
    final draft = order.status == OrderStatus.draft;
    return OrderPermissions._(
      canEdit: draft && isOwner,
      canSend: draft && isOwner,
      canInvoice: order.status == OrderStatus.sent && user.isAdmin,
      canDelete: draft && isOwner,
    );
  }

  final bool canEdit;
  final bool canSend;
  final bool canInvoice;
  final bool canDelete;

  bool get hasActions => canEdit || canSend || canInvoice || canDelete;
}

/// Envia, fatura e exclui o pedido [localId] pelo `OrdersRepository`.
///
/// O estado é a última ação concluída (`null` antes da primeira): carregando
/// durante a chamada, erro com a falha (para a tela avisar). A tela lê o
/// pedido do banco; o repositório já grava o resultado lá.
class OrderActionsNotifier extends AsyncNotifier<OrderAction?> {
  OrderActionsNotifier(this.localId);

  final String localId;

  @override
  Future<OrderAction?> build() async => null;

  /// Rascunho → enviado.
  Future<bool> send() => _run(
    OrderAction.send,
    (repository, owner) => repository.changeStatus(
      ownerUuid: owner,
      localId: localId,
      target: OrderStatus.sent,
    ),
  );

  /// Enviado → faturado (só admin).
  Future<bool> invoice() => _run(
    OrderAction.invoice,
    (repository, owner) => repository.changeStatus(
      ownerUuid: owner,
      localId: localId,
      target: OrderStatus.invoiced,
    ),
  );

  /// Exclui o rascunho.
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
