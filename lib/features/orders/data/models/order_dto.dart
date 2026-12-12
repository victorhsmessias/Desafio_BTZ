import 'package:flutter/foundation.dart' show immutable;

import '../../../../core/utils/money.dart';
import '../../domain/order.dart';
import '../../domain/order_item.dart';
import '../../domain/order_status.dart';

@immutable
class OrderDto {
  const OrderDto({
    required this.uuid,
    required this.status,
    required this.customer,
    required this.totalCents,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    this.seller,
    this.notes,
    this.items,
  });

  factory OrderDto.fromJson(Map<String, dynamic> json) {
    final customer = json['customer'] as Map<String, dynamic>;
    final seller = json['seller'] as Map<String, dynamic>?;
    final items = json['items'] as List<dynamic>?;
    return OrderDto(
      uuid: json['uuid'] as String,
      status: OrderStatus.fromApi(json['status'] as String),
      customer: OrderCustomer(
        uuid: customer['uuid'] as String,
        name: customer['name'] as String,
        document: customer['document'] as String?,
      ),
      seller: seller == null
          ? null
          : OrderSeller(
              uuid: seller['uuid'] as String,
              name: seller['name'] as String,
            ),
      notes: json['notes'] as String?,
      totalCents: Money.parseCents(json['total']),
      version: json['version'] as int,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      items: items
          ?.cast<Map<String, dynamic>>()
          .map(_itemFromJson)
          .toList(growable: false),
    );
  }

  final String uuid;
  final OrderStatus status;
  final OrderCustomer customer;
  final OrderSeller? seller;
  final String? notes;
  final int totalCents;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<OrderItem>? items;

  Order toDomain({required String localId, required String ownerUserUuid}) {
    return Order(
      localId: localId,
      serverUuid: uuid,
      ownerUserUuid: ownerUserUuid,
      status: status,
      customer: customer,
      seller: seller,
      notes: notes,
      totalCents: totalCents,
      version: version,
      createdAt: createdAt,
      updatedAt: updatedAt,
      itemsLoaded: items != null,
      items: items ?? const [],
    );
  }

  Map<String, Object?> toJson() => {
    'uuid': uuid,
    'status': status.apiValue,
    'customer': {
      'uuid': customer.uuid,
      'name': customer.name,
      'document': customer.document,
    },
    if (seller case final seller?)
      'seller': {'uuid': seller.uuid, 'name': seller.name},
    'notes': notes,
    'total': Money.toApi(totalCents),
    'version': version,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
    if (items case final items?)
      'items': [
        for (final item in items)
          {
            'product_uuid': item.productUuid,
            'product_name': item.productName,
            'quantity': item.quantity,
            'unit_price': Money.toApi(item.unitPriceCents),
            'total': Money.toApi(item.totalCents),
            'position': item.position,
          },
      ],
  };

  static OrderItem _itemFromJson(Map<String, dynamic> json) => OrderItem(
    productUuid: json['product_uuid'] as String,
    productName: json['product_name'] as String,
    quantity: json['quantity'] as int,
    unitPriceCents: Money.parseCents(json['unit_price']),
    totalCents: Money.parseCents(json['total']),
    position: json['position'] as int,
  );
}
