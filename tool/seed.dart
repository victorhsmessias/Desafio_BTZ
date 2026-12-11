// Cria os dados de teste pela API /candidate: 1 admin, 1 vendedor,
// 10 clientes e 20 produtos. Com --pedidos, entra como o vendedor e cria
// 25 pedidos (alguns enviados por ele e alguns faturados pelo admin), para
// testar a paginação. Idempotente: só cria o que ainda não existe e só
// avança o status que ainda não chegou ao alvo.
//
// Uso (dentro de pedidos_em_campo/):
//   dart run tool/seed.dart                     # lê ./.env
//   dart run tool/seed.dart outro.env
//   dart run tool/seed.dart --pedidos [outro.env]
//
// Chaves lidas do .env: API_BASE_URL, API_KEY, SEED_ADMIN_EMAIL,
// SEED_ADMIN_PASSWORD, SEED_SELLER_EMAIL, SEED_SELLER_PASSWORD.
// Nenhum segredo (chave, senha ou token) é impresso.

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

Future<void> main(List<String> args) async {
  final SeedArgs options;
  try {
    options = parseSeedArgs(args);
  } on FormatException catch (error) {
    _fail('${error.message}. Uso: dart run tool/seed.dart [--pedidos] [.env]');
  }
  final envPath = options.envPath;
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
    if (options.withOrders) {
      await seeder.seedOrders(seller: users[1], admin: users[0]);
    }
  } on DioException catch (error) {
    final status = error.response?.statusCode;
    if (status == 401) {
      // A resposta não traz o código (E16/E29): pelo caminho dá para saber.
      final path = error.requestOptions.path;
      _fail(
        path.startsWith('/orders')
            ? 'A API recusou o token do login (401) ou a API_KEY. Rode o '
                  'seed de novo; se persistir, confira a API_KEY.'
            : 'A API recusou a API_KEY (401): chave inválida ou vencida.',
      );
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

/// Argumentos do seed: `[--pedidos] [arquivo.env]`.
typedef SeedArgs = ({String envPath, bool withOrders});

/// Lê os argumentos. Lança [FormatException] para opção desconhecida ou
/// mais de um arquivo.
SeedArgs parseSeedArgs(List<String> args) {
  var withOrders = false;
  String? envPath;
  for (final arg in args) {
    if (arg == '--pedidos') {
      withOrders = true;
    } else if (arg.startsWith('-')) {
      throw FormatException('Opção desconhecida: $arg');
    } else if (envPath != null) {
      throw const FormatException('Informe só um arquivo .env');
    } else {
      envPath = arg;
    }
  }
  return (envPath: envPath ?? '.env', withOrders: withOrders);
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

  /// Entra como [seller], cria os pedidos de [seedOrderPlans] que faltam e
  /// avança o status até o alvo de cada um: `draft → sent` pelo vendedor e
  /// `sent → invoiced` pelo [admin].
  ///
  /// Cada pedido é reconhecido pela observação, que é única no plano: rodar
  /// de novo não cria nada e retoma uma execução interrompida.
  Future<void> seedOrders({
    required SeedUser seller,
    required SeedUser admin,
  }) async {
    _withOrders = true;
    final plans = seedOrderPlans(
      await _listAll('/candidate/customers'),
      await _listAll('/candidate/products'),
    );
    if (plans.isEmpty) {
      failures++;
      stderr.writeln(
        '! pedidos: faltam clientes ou produtos ativos para montar os pedidos.',
      );
      return;
    }

    final sellerToken = await _login(seller);
    final adminToken = await _login(admin);
    final existing = <String, Map<String, dynamic>>{
      for (final order in await _listAll('/orders', token: sellerToken))
        if (order['notes'] is String) order['notes'] as String: order,
    };

    for (final plan in plans) {
      var order = existing[plan.notes];
      final label = plan.notes.split(' · ').first;
      if (order != null) {
        _existing.update('pedidos', (n) => n + 1, ifAbsent: () => 1);
        stdout.writeln('= pedidos: $label já existe');
      } else {
        order = await _createOrder(plan, label, sellerToken);
        if (order == null) continue;
      }
      await _advanceStatus(
        order,
        plan,
        label,
        sellerToken: sellerToken,
        adminToken: adminToken,
      );
    }
  }

  String summary() {
    final lines = <String>['Resumo do seed:'];
    for (final group in [
      'usuários',
      'clientes',
      'produtos',
      if (_withOrders) 'pedidos',
    ]) {
      lines.add(
        '  $group: ${_created[group] ?? 0} criados, '
        '${_existing[group] ?? 0} já existiam',
      );
    }
    if (_withOrders) lines.add('  status avançados: $_advanced');
    if (failures > 0) lines.add('  $failures falharam (veja acima).');
    return lines.join('\n');
  }

  bool _withOrders = false;
  int _advanced = 0;

  Future<String> _login(SeedUser user) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/auth/login',
        data: {'email': user.email, 'password': user.password},
      );
      return (response.data!['data'] as Map)['access_token'] as String;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        _fail(
          'Login do ${user.type} recusado (401): confira o e-mail e a senha '
          'no .env (ou a API_KEY).',
        );
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> _createOrder(
    OrderPlan plan,
    String label,
    String token,
  ) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/orders',
        data: plan.toJson(),
        options: _bearer(token),
      );
      _created.update('pedidos', (n) => n + 1, ifAbsent: () => 1);
      stdout.writeln('+ pedidos: $label criado');
      return (response.data!['data'] as Map).cast<String, dynamic>();
    } on DioException catch (error) {
      if (error.response?.statusCode != 422) rethrow;
      failures++;
      stderr.writeln(
        '! pedidos: $label recusado (422): '
        '${_apiMessage(error.response?.data)} ${_apiErrors(error.response?.data)}',
      );
      return null;
    }
  }

  /// Avança `draft → sent → invoiced` até o status do plano. No 409 (versão
  /// desatualizada), relê o pedido e tenta de novo.
  Future<void> _advanceStatus(
    Map<String, dynamic> order,
    OrderPlan plan,
    String label, {
    required String sellerToken,
    required String adminToken,
  }) async {
    var current = order;
    var conflicts = 0;
    while (true) {
      final status = '${current['status']}';
      final next = nextSeedStatus(status, plan.status);
      if (next == null) return;
      final uuid = '${current['uuid']}';
      try {
        final response = await _dio.patch<Map<String, dynamic>>(
          '/orders/$uuid/status',
          data: {'status': next, 'version': current['version']},
          options: _bearer(next == 'invoiced' ? adminToken : sellerToken),
        );
        current = (response.data!['data'] as Map).cast<String, dynamic>();
        _advanced++;
        stdout.writeln('> pedidos: $label $status → $next');
      } on DioException catch (error) {
        final code = error.response?.statusCode;
        if (code == 409 && conflicts++ < 2) {
          final fresh = await _dio.get<Map<String, dynamic>>(
            '/orders/$uuid',
            options: _bearer(sellerToken),
          );
          current = (fresh.data!['data'] as Map).cast<String, dynamic>();
          continue;
        }
        if (code == 403 || code == 409 || code == 422) {
          failures++;
          stderr.writeln(
            '! pedidos: $label não passou para "$next" ($code): '
            '${_apiMessage(error.response?.data)}',
          );
          return;
        }
        rethrow;
      }
    }
  }

  static Options _bearer(String token) =>
      Options(headers: {'Authorization': 'Bearer $token'});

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

  Future<List<Map<String, dynamic>>> _listAll(
    String path, {
    String? token,
  }) async {
    final items = <Map<String, dynamic>>[];
    var page = 1;
    var lastPage = 1;
    do {
      final response = await _dio.get<Map<String, dynamic>>(
        path,
        queryParameters: {'page': page, 'per_page': 100},
        options: token == null ? null : _bearer(token),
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

/// Pedido de teste a criar com `--pedidos`.
class OrderPlan {
  const OrderPlan({
    required this.notes,
    required this.customerUuid,
    required this.items,
    required this.status,
  });

  /// Única no plano: é por ela que o seed reconhece o pedido já criado.
  final String notes;
  final String customerUuid;
  final List<({String productUuid, int quantity})> items;

  /// Status alvo: `draft`, `sent` ou `invoiced`.
  final String status;

  Map<String, Object?> toJson() => {
    'customer_uuid': customerUuid,
    'notes': notes,
    'items': [
      for (final item in items)
        {'product_uuid': item.productUuid, 'quantity': item.quantity},
    ],
  };
}

/// Quantidade de pedidos criados com `--pedidos` (mais de uma página de 20).
const seedOrderCount = 25;

const _orderNotes = [
  'Entregar pela manhã.',
  'Receber até as 11h.',
  'Cliente pediu nota com CNPJ atualizado.',
  'Descarregar pela doca lateral.',
  'Confirmar o pedido por telefone antes de entregar.',
];

/// Status alvo, em ciclo: 10 rascunhos, 10 enviados e 5 faturados.
const _orderStatuses = ['draft', 'sent', 'draft', 'sent', 'invoiced'];

/// Monta os [seedOrderCount] pedidos de teste a partir do catálogo da API.
///
/// Determinística: ordena clientes por CNPJ e produtos por SKU, para cada
/// execução gerar os mesmos pedidos. Usa só produtos ativos, de 1 a 5 itens
/// distintos por pedido e quantidades de 1 a 24. Sem clientes ou sem
/// produtos ativos, devolve lista vazia.
List<OrderPlan> seedOrderPlans(
  List<Map<String, dynamic>> customers,
  List<Map<String, dynamic>> products,
) {
  final clients = [...customers]
    ..sort((a, b) => '${a['document']}'.compareTo('${b['document']}'));
  final active = products.where((p) => p['active'] != false).toList()
    ..sort((a, b) => '${a['sku']}'.compareTo('${b['sku']}'));
  if (clients.isEmpty || active.isEmpty) return const [];

  return [
    for (var i = 0; i < seedOrderCount; i++)
      OrderPlan(
        notes:
            'Pedido de teste ${'${i + 1}'.padLeft(2, '0')} · '
            '${_orderNotes[i % _orderNotes.length]}',
        customerUuid: '${clients[i % clients.length]['uuid']}',
        status: _orderStatuses[i % _orderStatuses.length],
        items: [
          for (final (k, index) in _productIndexes(i, active.length).indexed)
            (
              productUuid: '${active[index]['uuid']}',
              quantity: 1 + (i * 13 + k * 7) % 24,
            ),
        ],
      ),
  ];
}

/// De 1 a 5 índices de produto distintos para o pedido [order].
List<int> _productIndexes(int order, int productCount) {
  final wanted = 1 + (order * 7) % 5;
  final count = wanted < productCount ? wanted : productCount;
  final indexes = <int>[];
  var index = (order * 3) % productCount;
  while (indexes.length < count) {
    if (!indexes.contains(index)) indexes.add(index);
    index = (index + 5) % productCount;
    if (indexes.contains(index)) index = (index + 1) % productCount;
  }
  return indexes;
}

/// Próximo status para levar [current] até [target], ou `null` se já
/// chegou (ou passou). Ordem: `draft → sent → invoiced`.
String? nextSeedStatus(String current, String target) {
  const order = ['draft', 'sent', 'invoiced'];
  final from = order.indexOf(current);
  final to = order.indexOf(target);
  if (from < 0 || to < 0 || from >= to) return null;
  return order[from + 1];
}
