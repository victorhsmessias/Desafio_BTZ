import 'package:flutter/foundation.dart' show immutable;

/// Cliente (pessoa jurídica) do catálogo.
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

  /// CNPJ como veio da API (com ou sem máscara).
  final String document;
  final String city;

  /// Sigla da UF.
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
