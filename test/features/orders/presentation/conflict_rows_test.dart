import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';
import 'package:pedidos_em_campo/features/catalog/domain/product.dart';
import 'package:pedidos_em_campo/features/orders/domain/conflict_reason.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_conflict.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_item.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/conflict_rows.dart';

import '../../../helpers/order_fixtures.dart';

const _twoCoffees = OrderItem(
  productUuid: 'prod-1',
  productName: 'Café (nome antigo)',
  quantity: 2,
  unitPriceCents: 1890,
  totalCents: 3780,
  position: 1,
);

void main() {
  setUpAll(() => initializeDateFormatting(Formatters.locale));

  Order order({
    OrderStatus status = OrderStatus.draft,
    String customer = 'cust-1',
    String? notes = 'Cedo',
    List<OrderItem> items = const [coffee],
    int totalCents = 22680,
  }) => Order(
    localId: 'local-1',
    ownerUserUuid: 'user-1',
    status: status,
    customer: OrderCustomer(uuid: customer, name: 'Nome $customer'),
    notes: notes,
    items: items,
    itemsLoaded: true,
    totalCents: totalCents,
    createdAt: fixtureBase,
    updatedAt: fixtureBase,
  );

  (String, String, String?, bool) cells(ConflictRow r) =>
      (r.label, r.mine, r.server, r.differs);

  OrderConflict conflict({
    required Order mine,
    Order? server,
    bool isDelete = false,
  }) => OrderConflict(
    mine: mine,
    server: server,
    reason: ConflictReason.stale,
    isDelete: isDelete,
    unitByProduct: const {'prod-1': ProductUnit.box},
  );

  test('versões iguais: nenhuma linha marcada', () {
    final rows = conflictRows(conflict(mine: order(), server: order()));

    expect(rows.map(cells), [
      ('Cliente', 'Nome cust-1', 'Nome cust-1', false),
      ('Status', 'Rascunho', 'Rascunho', false),
      ('Café Torrado 500g', '12 cx', '12 cx', false),
      ('Observação', 'Cedo', 'Cedo', false),
    ]);
  });

  test('marca só os campos diferentes e diz onde falta cada item', () {
    final rows = conflictRows(
      conflict(
        mine: order(
          status: OrderStatus.sent,
          items: const [_twoCoffees, sugar],
          notes: '  ',
        ),
        server: order(
          customer: 'cust-2',
          items: const [
            coffee,
            OrderItem(
              productUuid: 'prod-3',
              productName: 'Feijão',
              quantity: 1,
              unitPriceCents: 1,
              totalCents: 1,
              position: 2,
            ),
          ],
        ),
      ),
    );

    expect(rows.map(cells), [
      ('Cliente', 'Nome cust-1', 'Nome cust-2', true),
      ('Status', 'Enviado', 'Rascunho', true),
      ('Café (nome antigo)', '2 cx', '12 cx', true),
      ('Açúcar Refinado 1kg', '8', 'Removido', true),
      ('Feijão', 'Fora do pedido', '1', true),
      ('Observação', 'Sem observação', 'Cedo', true),
    ]);
    expect(
      [for (final r in rows) (r.mineMissing, r.serverMissing)],
      [
        (false, false),
        (false, false),
        (false, false),
        (false, true),
        (true, false),
        (false, false),
      ],
    );
  });

  test('mesmo cliente com outro nome no cadastro não é diferença', () {
    final mine = order();
    final server = mine.copyWith(
      customer: const OrderCustomer(uuid: 'cust-1', name: 'Nome novo'),
    );

    final row = conflictRows(conflict(mine: mine, server: server)).first;

    expect(cells(row), ('Cliente', 'Nome cust-1', 'Nome novo', false));
  });

  test('exclusão: o meu status aparece como "Excluído"', () {
    final row = conflictRows(
      conflict(mine: order(), server: order(), isDelete: true),
    )[1];

    expect(cells(row), ('Status', 'Excluído', 'Rascunho', true));
    expect(row.mineMissing, isTrue);
  });

  test('sem pedido no servidor: só a minha coluna, sem diferenças', () {
    final value = conflict(mine: order(items: const [coffee, sugar]));
    final rows = [...conflictRows(value), conflictTotalRow(value)];

    expect(rows, hasLength(6));
    for (final row in rows) {
      expect(row.server, isNull);
      expect(row.differs, isFalse);
      expect(row.serverMissing, isFalse);
    }
  });

  test('linha do total', () {
    expect(
      cells(
        conflictTotalRow(
          conflict(mine: order(totalCents: 3780), server: order()),
        ),
      ),
      ('Total', Formatters.cents(3780), Formatters.cents(22680), true),
    );
    expect(
      conflictTotalRow(conflict(mine: order(), server: order())).differs,
      isFalse,
    );
  });
}
