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
}
