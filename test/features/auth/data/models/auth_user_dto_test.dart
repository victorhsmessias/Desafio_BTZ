import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/features/auth/data/models/auth_user_dto.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';

void main() {
  test('converte o usuário da API e volta', () {
    final json = {
      'uuid': 'user-1',
      'name': 'Bia Vendedora',
      'email': 'bia@example.com',
      'type': 'admin',
    };
    final user = AuthUserDto.fromJson(json);

    expect(user.role, UserRole.admin);
    expect(user.isAdmin, isTrue);
    expect(AuthUserDto.toJson(user), json);
    expect(AuthUserDto.fromJson({...json, 'type': 'seller'}).isAdmin, isFalse);
  });
}
