import 'package:flutter/foundation.dart' show immutable;

@immutable
class Customer {
  const Customer({
    required this.uuid,
    required this.name,
    required this.document,
    required this.city,
    required this.state,
    this.phone,
  });

  final String uuid;
  final String name;
  final String document;
  final String city;
  final String state;
  final String? phone;

  @override
  bool operator ==(Object other) =>
      other is Customer &&
      other.uuid == uuid &&
      other.name == name &&
      other.document == document &&
      other.city == city &&
      other.state == state &&
      other.phone == phone;

  @override
  int get hashCode => Object.hash(uuid, name, document, city, state, phone);

  @override
  String toString() => 'Customer($uuid, $name)';
}
