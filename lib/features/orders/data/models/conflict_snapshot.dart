import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;

import 'order_dto.dart';

@immutable
class ConflictSnapshot {
  const ConflictSnapshot({this.order, this.fieldErrors = const {}});

  factory ConflictSnapshot.decode(String? source) {
    if (source == null) return const ConflictSnapshot();
    final json = jsonDecode(source) as Map<String, dynamic>;
    final order = json['order'] as Map<String, dynamic>?;
    final errors = json['errors'] as Map<String, dynamic>? ?? const {};
    return ConflictSnapshot(
      order: order == null ? null : OrderDto.fromJson(order),
      fieldErrors: {
        for (final MapEntry(:key, :value) in errors.entries)
          key: (value as List<dynamic>).cast<String>(),
      },
    );
  }

  final OrderDto? order;
  final Map<String, List<String>> fieldErrors;

  String encode() => jsonEncode({
    'order': ?order?.toJson(),
    if (fieldErrors.isNotEmpty) 'errors': fieldErrors,
  });
}
