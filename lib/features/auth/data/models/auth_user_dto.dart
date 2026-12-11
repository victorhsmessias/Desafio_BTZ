import '../../domain/auth_user.dart';

/// Conversão do `CandidateUserResource` da API.
abstract final class AuthUserDto {
  static AuthUser fromJson(Map<String, dynamic> json) => AuthUser(
    uuid: json['uuid'] as String,
    name: json['name'] as String,
    email: json['email'] as String,
    role: UserRole.fromApi(json['type'] as String),
  );

  static Map<String, dynamic> toJson(AuthUser user) => {
    'uuid': user.uuid,
    'name': user.name,
    'email': user.email,
    'type': user.role.name,
  };
}
