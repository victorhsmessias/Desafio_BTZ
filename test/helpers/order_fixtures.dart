import 'package:pedidos_em_campo/core/network/api_envelope.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_item.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

/// Horário base dos pedidos de teste: o pedido `n` foi criado `n` minutos
/// antes (números maiores são mais antigos, como na ordem da API).
final fixtureBase = DateTime.utc(2026, 12, 11, 15);

OrderDto orderDto(
  int n, {
  OrderStatus status = OrderStatus.draft,
  int version = 1,
  int totalCents = 5085,
  String? customerName,
  String? document,
  DateTime? createdAt,
  List<OrderItem>? items,
}) {
  final created = createdAt ?? fixtureBase.subtract(Duration(minutes: n));
  return OrderDto(
    uuid: 'srv-$n',
    status: status,
    customer: OrderCustomer(
      uuid: 'cust-${n % 3}',
      name: customerName ?? 'Cliente $n Ltda',
      document: document ?? '11.222.333/0001-${'$n'.padLeft(2, '0')}',
    ),
    seller: const OrderSeller(uuid: 'seller-1', name: 'Bia Vendedora'),
    notes: 'Pedido $n',
    totalCents: totalCents,
    version: version,
    createdAt: created,
    updatedAt: created,
    items: items,
  );
}

/// Pedidos `from..to` (inclusive), do mais novo para o mais antigo.
List<OrderDto> orderDtos(int from, int to) => [
  for (var n = from; n <= to; n++) orderDto(n),
];

Paged<OrderDto> pageOf(
  List<OrderDto> items, {
  int current = 1,
  int last = 1,
  int perPage = 20,
  int? total,
}) => Paged(
  items: items,
  meta: PageMeta(
    currentPage: current,
    perPage: perPage,
    total: total ?? items.length,
    lastPage: last,
  ),
);

const coffee = OrderItem(
  productUuid: 'prod-1',
  productName: 'Café Torrado 500g',
  quantity: 12,
  unitPriceCents: 1890,
  totalCents: 22680,
  position: 1,
);

const sugar = OrderItem(
  productUuid: 'prod-2',
  productName: 'Açúcar Refinado 1kg',
  quantity: 8,
  unitPriceCents: 549,
  totalCents: 4392,
  position: 2,
);

/// Gera ids `local-1`, `local-2`... (substitui o uuid v4 nos testes).
String Function() sequentialIds() {
  var next = 0;
  return () => 'local-${++next}';
}
