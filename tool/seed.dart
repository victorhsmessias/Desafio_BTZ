// Cria os dados de teste pela API /candidate: 1 admin, 1 vendedor,
// 10 clientes e 20 produtos. Idempotente: só cria o que ainda não existe.
//
// Uso (dentro de pedidos_em_campo/):
//   dart run tool/seed.dart            # lê ./.env
//   dart run tool/seed.dart outro.env
//
// Chaves lidas do .env: API_BASE_URL, API_KEY, SEED_ADMIN_EMAIL,
// SEED_ADMIN_PASSWORD, SEED_SELLER_EMAIL, SEED_SELLER_PASSWORD.
// Nenhum segredo é impresso.

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

Future<void> main(List<String> args) async {
  final envPath = args.isNotEmpty ? args.first : '.env';
  final Map<String, String> env;
  try {
    env = readEnvFile(envPath);
  } on FileSystemException {
    _fail('Arquivo $envPath não encontrado. Copie o .env.example para .env.');
  }

  String required(String key) {
    final value = env[key]?.trim() ?? '';
    if (value.isEmpty) _fail('Preencha $key no $envPath.');
    return value;
  }

  final baseUrl = required('API_BASE_URL');
  final apiKey = required('API_KEY');
  final users = [
    SeedUser(
      name: 'Ana Administradora',
      email: required('SEED_ADMIN_EMAIL'),
      password: required('SEED_ADMIN_PASSWORD'),
      type: 'admin',
    ),
    SeedUser(
      name: 'Bia Vendedora',
      email: required('SEED_SELLER_EMAIL'),
      password: required('SEED_SELLER_PASSWORD'),
      type: 'seller',
    ),
  ];
  for (final user in users) {
    final problem = passwordProblem(user.password);
    if (problem != null) _fail('Senha do usuário ${user.type}: $problem');
  }

  final dio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'Accept': 'application/json', 'X-Api-Key': apiKey},
      contentType: Headers.jsonContentType,
    ),
  );

  final seeder = Seeder(dio);
  try {
    await seeder.seedUsers(users);
    await seeder.seedCustomers(seedCustomers());
    await seeder.seedProducts(seedProducts);
  } on DioException catch (error) {
    final status = error.response?.statusCode;
    if (status == 401) {
      _fail('A API recusou a API_KEY (401): chave inválida ou vencida.');
    }
    _fail(
      'Falha ao falar com a API (${status ?? error.type.name}): '
      '${_apiMessage(error.response?.data) ?? error.message}',
    );
  } finally {
    dio.close();
  }

  stdout.writeln('');
  stdout.writeln(seeder.summary());
  if (seeder.failures > 0) exitCode = 1;
}

/// Lê `CHAVE=valor` (ignora linhas vazias, comentários e aspas em volta).
Map<String, String> readEnvFile(String path) {
  final result = <String, String>{};
  for (final raw in File(path).readAsLinesSync()) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    final key = line.substring(0, eq).trim();
    var value = line.substring(eq + 1).trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1);
    }
    result[key] = value;
  }
  return result;
}

/// Regras do `StoreCandidateUserRequest`: 8 a 72 caracteres (e bytes), com
/// ao menos uma letra e um número.
String? passwordProblem(String password) {
  if (password.length < 8) return 'precisa ter ao menos 8 caracteres.';
  if (password.length > 72 || utf8.encode(password).length > 72) {
    return 'pode ter no máximo 72 caracteres.';
  }
  if (!RegExp(r'[A-Za-z]').hasMatch(password)) {
    return 'precisa ter ao menos uma letra.';
  }
  if (!RegExp(r'\d').hasMatch(password)) {
    return 'precisa ter ao menos um número.';
  }
  return null;
}

class SeedUser {
  const SeedUser({
    required this.name,
    required this.email,
    required this.password,
    required this.type,
  });

  final String name;
  final String email;
  final String password;
  final String type;
}

class Seeder {
  Seeder(this._dio);

  final Dio _dio;
  final _created = <String, int>{};
  final _existing = <String, int>{};
  int failures = 0;

  Future<void> seedUsers(List<SeedUser> users) async {
    final known = {
      for (final u in await _listAll('/candidate/users'))
        '${u['email']}'.toLowerCase(): '${u['type']}',
    };
    for (final user in users) {
      final existingType = known[user.email.toLowerCase()];
      if (existingType != null && existingType != user.type) {
        failures++;
        stderr.writeln(
          '! usuários: ${user.email} já existe como "$existingType", não como '
          '"${user.type}". Use outro e-mail no .env.',
        );
        continue;
      }
      await _create(
        group: 'usuários',
        label: '${user.type} ${user.email}',
        exists: existingType != null,
        path: '/candidate/users',
        body: {
          'name': user.name,
          'email': user.email,
          'password': user.password,
          'type': user.type,
        },
      );
    }
  }

  Future<void> seedCustomers(List<Map<String, Object?>> customers) async {
    final known = (await _listAll('/candidate/customers'))
        .map((c) => _normalizeDocument('${c['document']}'))
        .toSet();
    for (final customer in customers) {
      await _create(
        group: 'clientes',
        label: '${customer['name']}',
        exists: known.contains(_normalizeDocument('${customer['document']}')),
        path: '/candidate/customers',
        body: customer,
      );
    }
  }

  Future<void> seedProducts(List<Map<String, Object?>> products) async {
    final known = (await _listAll('/candidate/products'))
        .map((p) => '${p['sku']}'.toUpperCase())
        .toSet();
    for (final product in products) {
      await _create(
        group: 'produtos',
        label: '${product['sku']}',
        exists: known.contains('${product['sku']}'.toUpperCase()),
        path: '/candidate/products',
        body: product,
      );
    }
  }

  String summary() {
    final lines = <String>['Resumo do seed:'];
    for (final group in ['usuários', 'clientes', 'produtos']) {
      lines.add(
        '  $group: ${_created[group] ?? 0} criados, '
        '${_existing[group] ?? 0} já existiam',
      );
    }
    if (failures > 0) lines.add('  $failures falharam (veja acima).');
    return lines.join('\n');
  }

  Future<void> _create({
    required String group,
    required String label,
    required bool exists,
    required String path,
    required Map<String, Object?> body,
  }) async {
    if (exists) {
      _existing.update(group, (n) => n + 1, ifAbsent: () => 1);
      stdout.writeln('= $group: $label já existe');
      return;
    }
    try {
      await _dio.post<Object?>(path, data: body);
      _created.update(group, (n) => n + 1, ifAbsent: () => 1);
      stdout.writeln('+ $group: $label criado');
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 409) {
        // Criado por outra execução entre a listagem e o POST.
        _existing.update(group, (n) => n + 1, ifAbsent: () => 1);
        stdout.writeln('= $group: $label já existe');
      } else if (status == 422) {
        failures++;
        stderr.writeln(
          '! $group: $label recusado (422): '
          '${_apiMessage(error.response?.data)} ${_apiErrors(error.response?.data)}',
        );
      } else {
        rethrow;
      }
    }
  }

  Future<List<Map<String, dynamic>>> _listAll(String path) async {
    final items = <Map<String, dynamic>>[];
    var page = 1;
    var lastPage = 1;
    do {
      final response = await _dio.get<Map<String, dynamic>>(
        path,
        queryParameters: {'page': page, 'per_page': 100},
      );
      final body = response.data ?? const {};
      items.addAll(
        ((body['data'] as List?) ?? const []).cast<Map<String, dynamic>>(),
      );
      final meta = body['meta'];
      lastPage = meta is Map ? (meta['last_page'] as int? ?? 1) : 1;
      page++;
    } while (page <= lastPage);
    return items;
  }

  static String _normalizeDocument(String value) =>
      value.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').toUpperCase();
}

String? _apiMessage(Object? data) =>
    data is Map && data['message'] is String ? data['message'] as String : null;

String _apiErrors(Object? data) =>
    data is Map && data['errors'] is Map ? '${data['errors']}' : '';

Never _fail(String message) {
  stderr.writeln('Erro: $message');
  exit(1);
}

/// CNPJ válido (com dígitos verificadores) a partir de 12 dígitos base.
String cnpjFromBase(String base12) {
  assert(base12.length == 12);
  int digit(String digits) {
    final weights = digits.length == 12
        ? const [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]
        : const [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
    var sum = 0;
    for (var i = 0; i < digits.length; i++) {
      sum += int.parse(digits[i]) * weights[i];
    }
    final rest = sum % 11;
    return rest < 2 ? 0 : 11 - rest;
  }

  final first = digit(base12);
  final second = digit('$base12$first');
  final d = '$base12$first$second';
  return '${d.substring(0, 2)}.${d.substring(2, 5)}.${d.substring(5, 8)}/'
      '${d.substring(8, 12)}-${d.substring(12)}';
}

List<Map<String, Object?>> seedCustomers() {
  const customers = [
    ('Mercado Bom Preço Ltda', 'São Paulo', 'SP', '(11) 98765-4321'),
    ('Supermercado Vale Verde Ltda', 'Campinas', 'SP', '(19) 3232-4455'),
    ('Empório Santa Luzia Ltda', 'Belo Horizonte', 'MG', '(31) 99876-1122'),
    ('Padaria Pão Dourado Ltda', 'Curitiba', 'PR', '(41) 3344-5566'),
    ('Atacadão do Sul Comércio Ltda', 'Porto Alegre', 'RS', '(51) 98111-2233'),
    ('Mercearia Dona Maria Ltda', 'Salvador', 'BA', '(71) 3456-7788'),
    ('Distribuidora Nordeste Ltda', 'Recife', 'PE', '(81) 99222-3344'),
    ('Rede Econômica de Mercados Ltda', 'Goiânia', 'GO', '(62) 3211-0099'),
    ('Comercial Litoral Ltda', 'Florianópolis', 'SC', '(48) 98877-6655'),
    ('Minimercado Central Ltda', 'Rio de Janeiro', 'RJ', null),
  ];
  return [
    for (var i = 0; i < customers.length; i++)
      {
        'name': customers[i].$1,
        'document': cnpjFromBase(
          '${'${(12345678 + i * 1111111) % 100000000}'.padLeft(8, '0')}0001',
        ),
        'city': customers[i].$2,
        'state': customers[i].$3,
        'phone': customers[i].$4,
      },
  ];
}

const seedProducts = <Map<String, Object?>>[
  {
    'sku': 'CAFE-500',
    'name': 'Café Torrado 500g',
    'unit': 'UN',
    'price': 18.90,
  },
  {
    'sku': 'CAFE-250',
    'name': 'Café Torrado 250g',
    'unit': 'UN',
    'price': 10.50,
  },
  {
    'sku': 'ACUCAR-1KG',
    'name': 'Açúcar Refinado 1kg',
    'unit': 'UN',
    'price': 5.49,
  },
  {
    'sku': 'ARROZ-5KG',
    'name': 'Arroz Agulhinha 5kg',
    'unit': 'UN',
    'price': 27.90,
  },
  {
    'sku': 'FEIJAO-1KG',
    'name': 'Feijão Carioca 1kg',
    'unit': 'UN',
    'price': 8.79,
  },
  {
    'sku': 'OLEO-900',
    'name': 'Óleo de Soja 900ml',
    'unit': 'UN',
    'price': 7.25,
  },
  {
    'sku': 'LEITE-CX12',
    'name': 'Leite Integral 1L (caixa com 12)',
    'unit': 'BOX',
    'price': 59.90,
  },
  {
    'sku': 'AGUA-CX12',
    'name': 'Água Mineral 500ml (caixa com 12)',
    'unit': 'BOX',
    'price': 18.00,
  },
  {
    'sku': 'REFRI-CX6',
    'name': 'Refrigerante 2L (caixa com 6)',
    'unit': 'BOX',
    'price': 47.40,
  },
  {
    'sku': 'SUCO-CX12',
    'name': 'Suco de Uva 1L (caixa com 12)',
    'unit': 'BOX',
    'price': 98.80,
  },
  {
    'sku': 'BISC-CX20',
    'name': 'Biscoito Recheado (caixa com 20)',
    'unit': 'BOX',
    'price': 42.00,
  },
  {'sku': 'QUEIJO-KG', 'name': 'Queijo Muçarela', 'unit': 'KG', 'price': 39.90},
  {
    'sku': 'PRESUNTO-KG',
    'name': 'Presunto Cozido',
    'unit': 'KG',
    'price': 32.50,
  },
  {'sku': 'BANANA-KG', 'name': 'Banana Prata', 'unit': 'KG', 'price': 6.99},
  {'sku': 'TOMATE-KG', 'name': 'Tomate Italiano', 'unit': 'KG', 'price': 8.49},
  {'sku': 'CARNE-KG', 'name': 'Patinho Bovino', 'unit': 'KG', 'price': 44.90},
  {
    'sku': 'MACARRAO-500',
    'name': 'Macarrão Espaguete 500g',
    'unit': 'UN',
    'price': 4.59,
  },
  {
    'sku': 'MOLHO-340',
    'name': 'Molho de Tomate 340g',
    'unit': 'UN',
    'price': 3.29,
  },
  {'sku': 'SABAO-1KG', 'name': 'Sabão em Pó 1kg', 'unit': 'UN', 'price': 14.90},
  {
    'sku': 'DETERG-500',
    'name': 'Detergente Líquido 500ml',
    'unit': 'UN',
    'price': 2.79,
  },
];
