import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';

void main() {
  test('UserRole.fromApi lança FormatException para perfil desconhecido', () {
    for (final value in ['', 'manager', 'Admin']) {
      expect(
        () => UserRole.fromApi(value),
        throwsFormatException,
        reason: value,
      );
    }
  });

  test('AuthUser: igualdade por valor e só admin é admin', () {
    const seller = AuthUser(
      uuid: 'user-1',
      name: 'Bia Vendedora',
      email: 'bia@example.com',
      role: UserRole.seller,
    );
    const same = AuthUser(
      uuid: 'user-1',
      name: 'Bia Vendedora',
      email: 'bia@example.com',
      role: UserRole.seller,
    );
    const admin = AuthUser(
      uuid: 'user-1',
      name: 'Bia Vendedora',
      email: 'bia@example.com',
      role: UserRole.admin,
    );

    expect(seller, same);
    expect(seller.hashCode, same.hashCode);
    expect(seller, isNot(admin));
    expect(seller.isAdmin, isFalse);
    expect(admin.isAdmin, isTrue);
  });

  test('toString não expõe nome nem e-mail', () {
    const user = AuthUser(
      uuid: 'user-1',
      name: 'Bia Vendedora',
      email: 'bia@example.com',
      role: UserRole.seller,
    );

    expect(user.toString(), isNot(contains('bia@example.com')));
    expect(user.toString(), isNot(contains('Bia Vendedora')));
  });
}
