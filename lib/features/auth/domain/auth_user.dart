import 'package:flutter/foundation.dart' show immutable;

enum UserRole {
  admin,
  seller;

  static UserRole fromApi(String value) => UserRole.values.firstWhere(
    (r) => r.name == value,
    orElse: () =>
        throw FormatException('Perfil de usuário desconhecido', value),
  );
}

@immutable
class AuthUser {
  const AuthUser({
    required this.uuid,
    required this.name,
    required this.email,
    required this.role,
  });

  final String uuid;
  final String name;
  final String email;
  final UserRole role;

  bool get isAdmin => role == UserRole.admin;

  @override
  bool operator ==(Object other) =>
      other is AuthUser &&
      other.uuid == uuid &&
      other.name == name &&
      other.email == email &&
      other.role == role;

  @override
  int get hashCode => Object.hash(uuid, name, email, role);

  @override
  String toString() => 'AuthUser($uuid, ${role.name})';
}
