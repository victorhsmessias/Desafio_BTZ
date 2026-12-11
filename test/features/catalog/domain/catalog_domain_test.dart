import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/features/catalog/domain/customer.dart';
import 'package:pedidos_em_campo/features/catalog/domain/product.dart';

void main() {
  group('ProductUnit.fromApi', () {
    test('converte os valores da API', () {
      expect(ProductUnit.fromApi('UN'), ProductUnit.un);
      expect(ProductUnit.fromApi('BOX'), ProductUnit.box);
      expect(ProductUnit.fromApi('KG'), ProductUnit.kg);
    });

    test('aceita minúsculas e caixa mista', () {
      expect(ProductUnit.fromApi('un'), ProductUnit.un);
      expect(ProductUnit.fromApi('Box'), ProductUnit.box);
      expect(ProductUnit.fromApi('kg'), ProductUnit.kg);
    });

    test('lança FormatException para unidade desconhecida', () {
      for (final value in ['', 'LT', 'caixa']) {
        expect(
          () => ProductUnit.fromApi(value),
          throwsFormatException,
          reason: value,
        );
      }
    });

    test('apiValue faz ida e volta com fromApi', () {
      for (final unit in ProductUnit.values) {
        expect(ProductUnit.fromApi(unit.apiValue), unit);
      }
    });
  });

  test('Product: igualdade e hashCode por valor', () {
    const a = Product(
      uuid: 'prod-1',
      sku: 'CAFE-500',
      name: 'Café Torrado 500g',
      unit: ProductUnit.un,
      priceCents: 1890,
      active: true,
    );
    const b = Product(
      uuid: 'prod-1',
      sku: 'CAFE-500',
      name: 'Café Torrado 500g',
      unit: ProductUnit.un,
      priceCents: 1890,
      active: true,
    );
    const inactive = Product(
      uuid: 'prod-1',
      sku: 'CAFE-500',
      name: 'Café Torrado 500g',
      unit: ProductUnit.un,
      priceCents: 1890,
      active: false,
    );

    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(inactive));
  });

  test('Customer: igualdade considera o telefone opcional', () {
    const a = Customer(
      uuid: 'cust-1',
      name: 'Mercado Bom Preço Ltda',
      document: '11.222.333/0001-81',
      city: 'São Paulo',
      state: 'SP',
    );
    const b = Customer(
      uuid: 'cust-1',
      name: 'Mercado Bom Preço Ltda',
      document: '11.222.333/0001-81',
      city: 'São Paulo',
      state: 'SP',
    );
    const withPhone = Customer(
      uuid: 'cust-1',
      name: 'Mercado Bom Preço Ltda',
      document: '11.222.333/0001-81',
      city: 'São Paulo',
      state: 'SP',
      phone: '(11) 99999-0000',
    );

    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(withPhone));
  });
}
