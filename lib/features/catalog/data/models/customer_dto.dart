import '../../domain/customer.dart';

abstract final class CustomerDto {
  static Customer fromJson(Map<String, dynamic> json) => Customer(
    uuid: json['uuid'] as String,
    name: json['name'] as String,
    document: json['document'] as String,
    city: json['city'] as String,
    state: json['state'] as String,
    phone: json['phone'] as String?,
  );
}
