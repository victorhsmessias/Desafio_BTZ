import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/seed.dart';

void main() {
  test('cnpjFromBase calcula os dígitos verificadores', () {
    expect(cnpjFromBase('112223330001'), '11.222.333/0001-81');
  });

  test('os 10 clientes do seed têm CNPJs distintos', () {
    final documents = seedCustomers().map((c) => c['document']).toSet();
    expect(documents, hasLength(10));
  });

  test('os 20 produtos do seed têm SKUs distintos', () {
    expect(seedProducts.map((p) => p['sku']).toSet(), hasLength(20));
  });

  test('passwordProblem segue as regras da API', () {
    expect(passwordProblem('abc12345'), isNull);
    expect(passwordProblem('abc123'), isNotNull);
    expect(passwordProblem('somenteletras'), isNotNull);
    expect(passwordProblem('12345678'), isNotNull);
    expect(passwordProblem('a1${'x' * 71}'), isNotNull);
  });

  test('readEnvFile ignora comentários e tira aspas', () {
    final dir = Directory.systemTemp.createTempSync('seed_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/test.env')
      ..writeAsStringSync(
        '# comentário\n'
        'API_BASE_URL=https://api.test/api/v1\n'
        '\n'
        'SEED_ADMIN_EMAIL="ana@teste.com"\n'
        "SEED_SELLER_EMAIL='bia@teste.com'\n"
        'VAZIA=\n',
      );

    expect(readEnvFile(file.path), {
      'API_BASE_URL': 'https://api.test/api/v1',
      'SEED_ADMIN_EMAIL': 'ana@teste.com',
      'SEED_SELLER_EMAIL': 'bia@teste.com',
      'VAZIA': '',
    });
  });

  group('parseSeedArgs', () {
    test('sem argumentos lê ./.env sem pedidos', () {
      expect(parseSeedArgs([]), (envPath: '.env', withOrders: false));
    });

    test('--pedidos em qualquer posição', () {
      expect(parseSeedArgs(['--pedidos']), (envPath: '.env', withOrders: true));
      expect(parseSeedArgs(['outro.env', '--pedidos']), (
        envPath: 'outro.env',
        withOrders: true,
      ));
    });

    test('recusa opção desconhecida e dois arquivos', () {
      expect(() => parseSeedArgs(['--x']), throwsFormatException);
      expect(() => parseSeedArgs(['a.env', 'b.env']), throwsFormatException);
    });
  });

  group('seedOrderPlans', () {
    final customers = [
      for (var i = 0; i < 10; i++)
        {'uuid': 'cust-$i', 'document': seedCustomers()[i]['document']},
    ];
    final products = [
      for (var i = 0; i < seedProducts.length; i++)
        {'uuid': 'prod-$i', 'sku': seedProducts[i]['sku'], 'active': true},
    ];

    test('25 pedidos com observações únicas', () {
      final plans = seedOrderPlans(customers, products);

      expect(plans, hasLength(seedOrderCount));
      expect(plans.map((p) => p.notes).toSet(), hasLength(seedOrderCount));
      expect(plans.first.notes, startsWith('Pedido de teste 01 · '));
    });

    test('mistura rascunhos, enviados e faturados', () {
      final byStatus = <String, int>{};
      for (final plan in seedOrderPlans(customers, products)) {
        byStatus.update(plan.status, (n) => n + 1, ifAbsent: () => 1);
      }
      expect(byStatus, {'draft': 10, 'sent': 10, 'invoiced': 5});
    });

    test('itens dentro dos limites da API, sem produto repetido', () {
      for (final plan in seedOrderPlans(customers, products)) {
        expect(plan.items.length, inInclusiveRange(1, 5));
        expect(
          plan.items.map((i) => i.productUuid).toSet(),
          hasLength(plan.items.length),
        );
        for (final item in plan.items) {
          expect(item.quantity, inInclusiveRange(1, 9999));
        }
        expect(plan.notes.length, lessThanOrEqualTo(1000));
      }
    });

    test('usa só produtos ativos', () {
      final mixed = [
        ...products.take(3),
        {'uuid': 'inativo', 'sku': 'AAA-0', 'active': false},
      ];
      final used = {
        for (final plan in seedOrderPlans(customers, mixed))
          for (final item in plan.items) item.productUuid,
      };
      expect(used, isNot(contains('inativo')));
      expect(used, isNotEmpty);
    });

    test('determinística, mesmo com o catálogo em outra ordem', () {
      final a = seedOrderPlans(customers, products);
      final b = seedOrderPlans(
        customers.reversed.toList(),
        products.reversed.toList(),
      );
      expect([for (final p in b) p.toJson()], [for (final p in a) p.toJson()]);
    });

    test('funciona com catálogo pequeno', () {
      for (var n = 1; n <= 7; n++) {
        final plans = seedOrderPlans(customers.take(1).toList(), [
          ...products.take(n),
        ]);
        expect(plans, hasLength(seedOrderCount));
        for (final plan in plans) {
          expect(plan.items.length, inInclusiveRange(1, n < 5 ? n : 5));
        }
      }
    });

    test('sem clientes ou sem produtos ativos não monta nada', () {
      expect(seedOrderPlans(const [], products), isEmpty);
      expect(
        seedOrderPlans(customers, [
          {'uuid': 'p', 'sku': 'P', 'active': false},
        ]),
        isEmpty,
      );
    });

    test('corpo do POST /orders', () {
      final json = seedOrderPlans(customers, products).first.toJson();
      expect(json.keys, containsAll(['customer_uuid', 'notes', 'items']));
      expect((json['items'] as List).first, contains('product_uuid'));
    });
  });

  test('nextSeedStatus avança uma etapa por vez até o alvo', () {
    expect(nextSeedStatus('draft', 'invoiced'), 'sent');
    expect(nextSeedStatus('sent', 'invoiced'), 'invoiced');
    expect(nextSeedStatus('draft', 'sent'), 'sent');
    expect(nextSeedStatus('draft', 'draft'), isNull);
    expect(nextSeedStatus('invoiced', 'sent'), isNull);
    expect(nextSeedStatus('?', 'sent'), isNull);
  });
}
