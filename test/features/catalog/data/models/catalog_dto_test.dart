import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/features/catalog/data/models/customer_dto.dart';
import 'package:pedidos_em_campo/features/catalog/data/models/product_dto.dart';
import 'package:pedidos_em_campo/features/catalog/domain/product.dart';

void main() {
  test('produto: preço em texto vira centavos', () {
    final product = ProductDto.fromJson({
      'uuid': 'prod-1',
      'sku': 'CAFE-500',
      'name': 'Café Torrado 500g',
      'unit': 'BOX',
      'price': '18.90',
      'active': false,
      'created_at': '2026-12-03T14:30:00-03:00',
    });

    expect(product.priceCents, 1890);
    expect(product.unit, ProductUnit.box);
    expect(product.active, isFalse);
  });

  test(
    'produto sem "active" é considerado ativo e unidade minúscula é aceita',
    () {
      final product = ProductDto.fromJson({
        'uuid': 'prod-2',
        'sku': 'ACUC-1',
        'name': 'Açúcar 1kg',
        'unit': 'kg',
        'price': '13.05',
      });

      expect(product.active, isTrue);
      expect(product.unit, ProductUnit.kg);
      expect(product.priceCents, 1305);
    },
  );

  test('produto com preço inválido falha na borda', () {
    expect(
      () => ProductDto.fromJson({
        'uuid': 'prod-3',
        'sku': 'X',
        'name': 'X',
        'unit': 'UN',
        'price': '18,90',
      }),
      throwsFormatException,
    );
  });

  test('cliente com telefone nulo', () {
    final customer = CustomerDto.fromJson({
      'uuid': 'cust-1',
      'name': 'Mercado Bom Preço Ltda',
      'document': '11.222.333/0001-81',
      'city': 'São Paulo',
      'state': 'SP',
      'phone': null,
      'created_at': '2026-12-03T14:30:00-03:00',
    });

    expect(customer.name, 'Mercado Bom Preço Ltda');
    expect(customer.phone, isNull);
  });
}
