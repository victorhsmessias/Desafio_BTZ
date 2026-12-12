import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/sync/sync_status.dart';
import 'package:pedidos_em_campo/features/orders/domain/conflict_reason.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_conflict.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_item.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

import '../../../helpers/order_fixtures.dart';

OrderItem _item(String product, int quantity) => OrderItem(
  productUuid: product,
  productName: product,
  quantity: quantity,
  unitPriceCents: 100,
  totalCents: 100 * quantity,
  position: 1,
);

void main() {
  Order order({
    OrderStatus status = OrderStatus.draft,
    String customer = 'cust-1',
    String? notes = 'Cedo',
    List<OrderItem> items = const [coffee],
    int totalCents = 100,
    bool itemsLoaded = true,
  }) => Order(
    localId: 'local-1',
    ownerUserUuid: 'user-1',
    status: status,
    customer: OrderCustomer(uuid: customer, name: 'Cliente'),
    notes: notes,
    items: items,
    itemsLoaded: itemsLoaded,
    totalCents: totalCents,
    createdAt: fixtureBase,
    updatedAt: fixtureBase,
  );

  ConflictReason? classify(Order mine, Order server, {bool isDelete = false}) =>
      classifyConflict(mine: mine, server: server, isDelete: isDelete);

  group('classifyConflict', () {
    test('conteúdo diferente: depende de o servidor ainda aceitar edição', () {
      final mine = order(notes: 'Tarde');

      expect(classify(mine, order()), ConflictReason.stale);
      for (final status in [OrderStatus.sent, OrderStatus.invoiced]) {
        expect(
          classify(mine, order(status: status)),
          ConflictReason.statusBlocked,
        );
      }
    });

    for (final (name, mine) in [
      ('cliente', order(customer: 'cust-2')),
      ('observação', order(notes: null)),
      ('quantidade', order(items: [_item('prod-1', 1)])),
      ('item a mais', order(items: const [coffee, sugar])),
      ('item a menos', order(items: const [])),
    ]) {
      test('$name diferente é conflito', () {
        expect(classify(mine, order()), ConflictReason.stale);
      });
    }

    test('mesmo conteúdo e status do servidor igual ou à frente: não há '
        'conflito', () {
      expect(classify(order(), order()), isNull);
      expect(classify(order(), order(status: OrderStatus.sent)), isNull);
      expect(
        classify(
          order(status: OrderStatus.sent),
          order(status: OrderStatus.sent),
        ),
        isNull,
      );
    });

    test('mesmo conteúdo, mas falta o meu envio ou faturamento lá', () {
      expect(
        classify(order(status: OrderStatus.sent), order()),
        ConflictReason.stale,
      );
      expect(
        classify(
          order(status: OrderStatus.invoiced),
          order(status: OrderStatus.sent),
        ),
        ConflictReason.stale,
      );
    });

    test('exclusão é sempre conflito, mesmo com o conteúdo igual', () {
      expect(classify(order(), order(), isDelete: true), ConflictReason.stale);
      expect(
        classify(order(), order(status: OrderStatus.sent), isDelete: true),
        ConflictReason.statusBlocked,
      );
    });

    test('total, ordem dos itens, linhas repetidas e espaços na observação '
        'não contam', () {
      final mine = order(
        notes: ' Cedo ',
        totalCents: 1,
        items: [_item('a', 2), _item('b', 1), _item('a', 3)],
      );
      final server = order(
        totalCents: 999,
        items: [_item('b', 1), _item('a', 5)],
      );

      expect(classify(mine, server), isNull);
      expect(classify(order(notes: '  '), order(notes: null)), isNull);
    });

    test('sem os itens no aparelho, só o status conta', () {
      final mine = order(
        items: const [],
        itemsLoaded: false,
        status: OrderStatus.sent,
      );

      expect(classify(mine, order()), ConflictReason.stale);
      expect(classify(mine, order(status: OrderStatus.sent)), isNull);
    });
  });

  test('statusSteps lista os passos que faltam, em ordem', () {
    const draft = OrderStatus.draft;
    expect(statusSteps(draft, OrderStatus.invoiced), [
      OrderStatus.sent,
      OrderStatus.invoiced,
    ]);
    expect(statusSteps(draft, OrderStatus.sent), [OrderStatus.sent]);
    expect(statusSteps(draft, draft), isEmpty);
    expect(statusSteps(OrderStatus.sent, draft), isEmpty);
  });

  group('ações de cada motivo', () {
    OrderConflict conflict(
      ConflictReason reason, {
      bool isDelete = false,
      List<OrderItem> items = const [coffee],
    }) => OrderConflict(
      mine: order(items: items),
      reason: reason,
      isDelete: isDelete,
    );

    for (final (reason, keep, draft, fix) in [
      (ConflictReason.stale, true, false, false),
      (ConflictReason.statusBlocked, false, true, false),
      (ConflictReason.deleted, false, true, false),
      (ConflictReason.invalid, false, false, true),
    ]) {
      test(reason.value, () {
        final c = conflict(reason);
        expect((c.canKeepMine, c.canSaveAsDraft, c.canFix), (keep, draft, fix));
      });
    }

    test('exclusão ou pedido sem itens não vira novo rascunho', () {
      for (final reason in [
        ConflictReason.statusBlocked,
        ConflictReason.deleted,
      ]) {
        expect(conflict(reason, isDelete: true).canSaveAsDraft, isFalse);
        expect(conflict(reason, items: const []).canSaveAsDraft, isFalse);
      }
    });
  });

  test('motivo: valor gravado no banco ida e volta, e desconhecido falha', () {
    for (final reason in ConflictReason.values) {
      expect(ConflictReason.fromValue(reason.value), reason);
    }
    expect(ConflictReason.values.map((r) => r.value), [
      'stale',
      'status_blocked',
      'deleted',
      'invalid',
    ]);
    expect(() => ConflictReason.fromValue('outro'), throwsFormatException);
  });

  test('isEditable: em conflito, só o pedido recusado na validação', () {
    final base = orderDto(1).toDomain(localId: 'x', ownerUserUuid: 'u');
    expect(base.isEditable, isTrue);
    expect(base.copyWith(status: OrderStatus.sent).isEditable, isFalse);
    for (final reason in ConflictReason.values) {
      for (final status in [OrderStatus.draft, OrderStatus.sent]) {
        expect(
          base
              .copyWith(
                status: status,
                syncStatus: SyncStatus.conflict,
                conflictReason: reason,
              )
              .isEditable,
          reason == ConflictReason.invalid,
        );
      }
    }
  });
}
