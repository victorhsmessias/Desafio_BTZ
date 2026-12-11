import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/orders_list_entries.dart';

void main() {
  setUpAll(() => initializeDateFormatting(Formatters.locale));

  // Horários locais: os cabeçalhos usam a data no fuso do aparelho.
  final now = DateTime(2026, 12, 11, 15, 30);

  Order order(String id, DateTime createdAt) => Order(
    localId: id,
    ownerUserUuid: 'seller-1',
    status: OrderStatus.draft,
    customer: OrderCustomer(uuid: 'cust-$id', name: 'Cliente $id'),
    totalCents: 1000,
    createdAt: createdAt,
    updatedAt: createdAt,
  );

  /// Resumo legível das entradas: `#Hoje*` (cabeçalho, `*` = primeiro) ou o id.
  List<String> describe(List<OrderListEntry> entries) => [
    for (final entry in entries)
      switch (entry) {
        DayHeaderEntry(:final label, :final isFirst) =>
          '#$label${isFirst ? '*' : ''}',
        OrderEntry(:final order) => order.localId,
      },
  ];

  test('lista vazia não gera entradas', () {
    expect(groupOrdersByDay(const [], now), isEmpty);
  });

  test('intercala Hoje, Ontem e datas, marcando só o primeiro cabeçalho', () {
    final orders = [
      order('a', DateTime(2026, 12, 11, 14)),
      order('b', DateTime(2026, 12, 11, 0, 5)),
      order('c', DateTime(2026, 12, 10, 23, 50)),
      order('d', DateTime(2026, 12, 2, 16, 45)),
      order('e', DateTime(2026, 12, 2, 9)),
      order('f', DateTime(2025, 11, 15, 10)),
    ];

    final entries = groupOrdersByDay(orders, now);

    expect(describe(entries), [
      '#Hoje*',
      'a',
      'b',
      '#Ontem',
      'c',
      '#02/12',
      'd',
      'e',
      '#15/11/2025',
      'f',
    ]);
  });

  test('sem pedidos de hoje, o primeiro cabeçalho é o do dia mais novo', () {
    final entries = groupOrdersByDay([
      order('a', DateTime(2026, 12, 10, 18)),
      order('b', DateTime(2026, 12, 9, 18)),
    ], now);

    expect(describe(entries), ['#Ontem*', 'a', '#09/12', 'b']);
  });

  test('mantém a ordem e os mesmos objetos de pedido recebidos', () {
    final orders = [
      order('a', DateTime(2026, 12, 11, 10)),
      order('b', DateTime(2026, 12, 11, 9)),
    ];

    final entries = groupOrdersByDay(orders, now);

    final listed = entries.whereType<OrderEntry>().map((e) => e.order);
    expect(listed, orderedEquals(orders));
    expect(identical(listed.first, orders.first), isTrue);
  });
}
