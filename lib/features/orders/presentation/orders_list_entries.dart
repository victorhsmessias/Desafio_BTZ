import 'package:flutter/foundation.dart' show immutable;

import '../../../core/utils/formatters.dart';
import '../domain/order.dart';

@immutable
sealed class OrderListEntry {
  const OrderListEntry();
}

final class DayHeaderEntry extends OrderListEntry {
  const DayHeaderEntry(this.label, {required this.isFirst});

  final String label;
  final bool isFirst;
}

final class OrderEntry extends OrderListEntry {
  const OrderEntry(this.order);

  final Order order;
}

List<OrderListEntry> groupOrdersByDay(List<Order> orders, DateTime now) {
  final entries = <OrderListEntry>[];
  String? current;
  for (final order in orders) {
    final label = Formatters.dayHeader(order.createdAt, now);
    if (label != current) {
      entries.add(DayHeaderEntry(label, isFirst: current == null));
      current = label;
    }
    entries.add(OrderEntry(order));
  }
  return entries;
}
