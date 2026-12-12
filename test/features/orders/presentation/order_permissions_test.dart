import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/sync/sync_status.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';
import 'package:pedidos_em_campo/features/orders/domain/conflict_reason.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_actions_notifier.dart';

const _seller = AuthUser(
  uuid: 'seller-1',
  name: 'Bia Vendedora',
  email: 'bia@teste.com',
  role: UserRole.seller,
);

const _otherSeller = AuthUser(
  uuid: 'seller-2',
  name: 'Caio Vendedor',
  email: 'caio@teste.com',
  role: UserRole.seller,
);

const _admin = AuthUser(
  uuid: 'admin-1',
  name: 'Ana Administradora',
  email: 'ana@teste.com',
  role: UserRole.admin,
);

Order _order({
  OrderStatus status = OrderStatus.draft,
  String owner = 'seller-1',
  OrderSeller? seller = const OrderSeller(
    uuid: 'seller-1',
    name: 'Bia Vendedora',
  ),
}) => Order(
  localId: 'local-1',
  serverUuid: 'srv-1',
  ownerUserUuid: owner,
  status: status,
  customer: const OrderCustomer(uuid: 'cust-1', name: 'Mercado Bom'),
  seller: seller,
  totalCents: 1000,
  version: 1,
  createdAt: DateTime.utc(2026, 12, 11),
  updatedAt: DateTime.utc(2026, 12, 11),
);

void main() {
  group('OrderPermissions.of', () {
    test('vendedor dono do rascunho pode editar, enviar e excluir, mas não '
        'faturar', () {
      final p = OrderPermissions.of(_order(), _seller);

      expect(p.canEdit, isTrue);
      expect(p.canSend, isTrue);
      expect(p.canDelete, isTrue);
      expect(p.canInvoice, isFalse);
      expect(p.hasActions, isTrue);
    });

    test('vendedor com pedido enviado não tem nenhuma ação', () {
      final p = OrderPermissions.of(_order(status: OrderStatus.sent), _seller);

      expect(p.canEdit, isFalse);
      expect(p.canSend, isFalse);
      expect(p.canDelete, isFalse);
      expect(p.canInvoice, isFalse);
      expect(p.hasActions, isFalse);
    });

    test('vendedor com pedido faturado não tem nenhuma ação', () {
      final p = OrderPermissions.of(
        _order(status: OrderStatus.invoiced),
        _seller,
      );

      expect(p.hasActions, isFalse);
    });

    test('vendedor que não é o vendedor do pedido não tem ações no '
        'rascunho', () {
      final p = OrderPermissions.of(_order(owner: 'seller-2'), _otherSeller);

      expect(p.canEdit, isFalse);
      expect(p.canSend, isFalse);
      expect(p.canDelete, isFalse);
      expect(p.hasActions, isFalse);
    });

    test('pedido sem vendedor vale pelo dono do cache', () {
      final p = OrderPermissions.of(_order(seller: null), _seller);

      expect(p.canEdit, isTrue);
      expect(p.canSend, isTrue);
    });

    test('admin pode editar, enviar e excluir o rascunho de outro vendedor, '
        'mas não faturar rascunho', () {
      final p = OrderPermissions.of(_order(owner: 'admin-1'), _admin);

      expect(p.canEdit, isTrue);
      expect(p.canSend, isTrue);
      expect(p.canDelete, isTrue);
      expect(p.canInvoice, isFalse);
    });

    test('admin com pedido enviado só pode faturar', () {
      final p = OrderPermissions.of(
        _order(owner: 'admin-1', status: OrderStatus.sent),
        _admin,
      );

      expect(p.canInvoice, isTrue);
      expect(p.canEdit, isFalse);
      expect(p.canSend, isFalse);
      expect(p.canDelete, isFalse);
      expect(p.hasActions, isTrue);
    });

    test('pedido em conflito não tem ações, nem para o admin', () {
      for (final status in OrderStatus.values) {
        for (final reason in ConflictReason.values) {
          final order = _order(
            owner: 'admin-1',
            status: status,
          ).copyWith(syncStatus: SyncStatus.conflict, conflictReason: reason);
          expect(OrderPermissions.of(order, _admin).hasActions, isFalse);
        }
      }
    });

    test('admin com pedido faturado não tem ações', () {
      final p = OrderPermissions.of(
        _order(owner: 'admin-1', status: OrderStatus.invoiced),
        _admin,
      );

      expect(p.hasActions, isFalse);
    });
  });
}
