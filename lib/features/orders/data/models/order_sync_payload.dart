import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;

import '../../domain/order.dart';
import '../../domain/order_input.dart';
import '../../domain/order_status.dart';

@immutable
class OrderSyncPayload {
  const OrderSyncPayload({this.input, this.status, this.version});

  factory OrderSyncPayload.decode(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    final input = json['input'] as Map<String, dynamic>?;
    final status = json['status'] as String?;
    return OrderSyncPayload(
      input: input == null ? null : _inputFromJson(input),
      status: status == null ? null : OrderStatus.fromApi(status),
      version: json['version'] as int?,
    );
  }

  final OrderInput? input;
  final OrderStatus? status;
  final int? version;

  OrderSyncPayload withVersion(int version) =>
      OrderSyncPayload(input: input, status: status, version: version);

  String encode() => jsonEncode({
    if (input != null) 'input': _inputToJson(input!),
    if (status != null) 'status': status!.apiValue,
    'version': version,
  });

  static Map<String, Object?> _inputToJson(OrderInput input) => {
    'customer': {
      'uuid': input.customer.uuid,
      'name': input.customer.name,
      'document': input.customer.document,
    },
    'notes': input.notes,
    'items': [
      for (final item in input.items)
        {
          'product_uuid': item.productUuid,
          'product_name': item.productName,
          'quantity': item.quantity,
          'unit_price_cents': item.unitPriceCents,
        },
    ],
  };

  static OrderInput _inputFromJson(Map<String, dynamic> json) {
    final customer = json['customer'] as Map<String, dynamic>;
    return OrderInput(
      customer: OrderCustomer(
        uuid: customer['uuid'] as String,
        name: customer['name'] as String,
        document: customer['document'] as String?,
      ),
      notes: json['notes'] as String?,
      items: [
        for (final item
            in (json['items'] as List<dynamic>).cast<Map<String, dynamic>>())
          OrderLineInput(
            productUuid: item['product_uuid'] as String,
            productName: item['product_name'] as String,
            quantity: item['quantity'] as int,
            unitPriceCents: item['unit_price_cents'] as int,
          ),
      ],
    );
  }
}
