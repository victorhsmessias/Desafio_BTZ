import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_input.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

/// Adapter sem rede: grava as requisições e devolve [body] com [status].
class _Adapter implements HttpClientAdapter {
  _Adapter({this.status = 200, this.body, this.throwConnectionError = false});

  final int status;
  final Object? body;
  final bool throwConnectionError;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (throwConnectionError) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'sem rede',
      );
    }
    return ResponseBody.fromString(
      body is String ? body! as String : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// `OrderResource` como a API devolve (valores em texto).
Map<String, Object?> _orderJson({
  String status = 'draft',
  int version = 1,
  String total = '271.12',
}) => {
  'uuid': 'srv-1',
  'status': status,
  'customer': {
    'uuid': 'cust-1',
    'name': 'Mercado Bom',
    'document': '11.222.333/0001-81',
  },
  'seller': {'uuid': 'seller-1', 'name': 'Bia Vendedora'},
  'notes': 'Entregar pela manhã',
  'total': total,
  'version': version,
  'created_at': '2026-12-11T12:00:00-03:00',
  'updated_at': '2026-12-11T12:00:00-03:00',
  'items': [
    {
      'product_uuid': 'prod-1',
      'product_name': 'Café Torrado 500g',
      'quantity': 12,
      'unit_price': '18.90',
      'total': '226.80',
      'position': 1,
    },
    {
      'product_uuid': 'prod-2',
      'product_name': 'Açúcar Refinado 1kg',
      'quantity': 8,
      'unit_price': '5.54',
      'total': '44.32',
      'position': 2,
    },
  ],
};

Map<String, Object?> _envelope(Object? data) => {
  'status': 200,
  'message': 'ok',
  'data': data,
};

const _input = OrderInput(
  customer: OrderCustomer(uuid: 'cust-1', name: 'Mercado Bom'),
  notes: 'Entregar pela manhã',
  items: [
    OrderLineInput(
      productUuid: 'prod-1',
      productName: 'Café Torrado 500g',
      quantity: 12,
      unitPriceCents: 1890,
    ),
    OrderLineInput(
      productUuid: 'prod-2',
      productName: 'Açúcar Refinado 1kg',
      quantity: 8,
      unitPriceCents: 554,
    ),
  ],
);

const _itemsBody = [
  {'product_uuid': 'prod-1', 'quantity': 12},
  {'product_uuid': 'prod-2', 'quantity': 8},
];

void main() {
  ({OrdersApi api, _Adapter adapter}) build(_Adapter adapter) {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = adapter;
    addTearDown(dio.close);
    return (api: OrdersApi(dio), adapter: adapter);
  }

  Future<ApiException> failureOf(Future<Object?> call) async {
    try {
      await call;
    } on ApiException catch (error) {
      return error;
    }
    fail('a chamada deveria falhar com ApiException');
  }

  group('create', () {
    test('faz POST /orders com customer_uuid, notes e items[{product_uuid, '
        'quantity}] (sem nome nem preço)', () async {
      final (:api, :adapter) = build(
        _Adapter(status: 201, body: _envelope(_orderJson())),
      );

      await api.create(_input);

      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/orders');
      expect(request.data, {
        'customer_uuid': 'cust-1',
        'notes': 'Entregar pela manhã',
        'items': _itemsBody,
      });
    });

    test('lê a resposta com total e preços em texto convertidos para '
        'centavos', () async {
      final (:api, adapter: _) = build(
        _Adapter(status: 201, body: _envelope(_orderJson())),
      );

      final dto = await api.create(_input);

      expect(dto.uuid, 'srv-1');
      expect(dto.status, OrderStatus.draft);
      expect(dto.version, 1);
      expect(dto.totalCents, 27112);
      expect(dto.items!.map((i) => i.unitPriceCents), [1890, 554]);
      expect(dto.items!.map((i) => i.totalCents), [22680, 4432]);
      expect(dto.notes, 'Entregar pela manhã');
    });

    test('observação vazia vai como null no corpo', () async {
      final (:api, :adapter) = build(
        _Adapter(status: 201, body: _envelope(_orderJson())),
      );

      await api.create(
        OrderInput(customer: _input.customer, items: _input.items),
      );

      final data = adapter.requests.single.data as Map<String, Object?>;
      expect(data.containsKey('notes'), isTrue);
      expect(data['notes'], isNull);
    });

    test('422 vira ApiException de validação com os erros por campo', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          status: 422,
          body: {
            'status': 422,
            'message': 'Dados inválidos.',
            'errors': {
              'customer_uuid': ['O cliente é obrigatório.'],
              'items.1.quantity': ['A quantidade deve ser no máximo 9999.'],
            },
          },
        ),
      );

      final error = await failureOf(api.create(_input));

      expect(error.kind, ApiErrorKind.http);
      expect(error.isValidation, isTrue);
      expect(error.message, 'Dados inválidos.');
      expect(error.fieldErrors, {
        'customer_uuid': ['O cliente é obrigatório.'],
        'items.1.quantity': ['A quantidade deve ser no máximo 9999.'],
      });
    });

    test('429 é temporário', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          status: 429,
          body: {'status': 429, 'message': 'Muitas requisições.'},
        ),
      );

      final error = await failureOf(api.create(_input));

      expect(error.isRateLimited, isTrue);
      expect(error.isRetryable, isTrue);
    });

    test('sem rede vira ApiException de conexão', () async {
      final (:api, adapter: _) = build(_Adapter(throwConnectionError: true));

      final error = await failureOf(api.create(_input));

      expect(error.kind, ApiErrorKind.network);
    });

    test('total inválido na resposta vira ApiException unknown', () async {
      final (:api, adapter: _) = build(
        _Adapter(status: 201, body: _envelope(_orderJson(total: 'abc'))),
      );

      final error = await failureOf(api.create(_input));

      expect(error.kind, ApiErrorKind.unknown);
    });
  });

  group('update', () {
    test('faz PUT /orders/{uuid} com os mesmos campos e a version', () async {
      final (:api, :adapter) = build(
        _Adapter(body: _envelope(_orderJson(version: 3))),
      );

      final dto = await api.update('srv-1', _input, version: 2);

      final request = adapter.requests.single;
      expect(request.method, 'PUT');
      expect(request.path, '/orders/srv-1');
      expect(request.data, {
        'customer_uuid': 'cust-1',
        'notes': 'Entregar pela manhã',
        'items': _itemsBody,
        'version': 2,
      });
      expect(dto.version, 3);
      expect(dto.totalCents, 27112);
    });

    test('409 vira ApiException de conflito', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          status: 409,
          body: {'status': 409, 'message': 'Versão desatualizada.'},
        ),
      );

      final error = await failureOf(api.update('srv-1', _input, version: 1));

      expect(error.isConflict, isTrue);
      expect(error.message, 'Versão desatualizada.');
    });

    test('401 vira ApiException não autorizada', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          status: 401,
          body: {'status': 401, 'message': 'Token inválido.'},
        ),
      );

      final error = await failureOf(api.update('srv-1', _input, version: 1));

      expect(error.isUnauthorized, isTrue);
    });
  });

  group('changeStatus', () {
    test('faz PATCH /orders/{uuid}/status com {status, version}', () async {
      final (:api, :adapter) = build(
        _Adapter(body: _envelope(_orderJson(status: 'sent', version: 2))),
      );

      final dto = await api.changeStatus('srv-1', OrderStatus.sent, version: 1);

      final request = adapter.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, '/orders/srv-1/status');
      expect(request.data, {'status': 'sent', 'version': 1});
      expect(dto.status, OrderStatus.sent);
      expect(dto.version, 2);
    });

    test('faturar envia status invoiced', () async {
      final (:api, :adapter) = build(
        _Adapter(body: _envelope(_orderJson(status: 'invoiced', version: 3))),
      );

      await api.changeStatus('srv-1', OrderStatus.invoiced, version: 2);

      expect(adapter.requests.single.data, {
        'status': 'invoiced',
        'version': 2,
      });
    });

    test('403 vira ApiException proibida', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          status: 403,
          body: {'status': 403, 'message': 'Só o admin fatura.'},
        ),
      );

      final error = await failureOf(
        api.changeStatus('srv-1', OrderStatus.invoiced, version: 2),
      );

      expect(error.isForbidden, isTrue);
    });
  });

  group('delete', () {
    test('faz DELETE /orders/{uuid} com {version} no corpo', () async {
      final (:api, :adapter) = build(_Adapter(body: _envelope(null)));

      await api.delete('srv-1', version: 4);

      final request = adapter.requests.single;
      expect(request.method, 'DELETE');
      expect(request.path, '/orders/srv-1');
      expect(request.data, {'version': 4});
    });

    test('404 vira ApiException não encontrada', () async {
      final (:api, adapter: _) = build(
        _Adapter(
          status: 404,
          body: {'status': 404, 'message': 'Pedido não encontrado.'},
        ),
      );

      final error = await failureOf(api.delete('srv-1', version: 1));

      expect(error.isNotFound, isTrue);
    });
  });

  test('uuid com caracteres especiais é codificado na rota', () async {
    final (:api, :adapter) = build(_Adapter(body: _envelope(null)));

    await api.delete('a/b', version: 1);

    expect(adapter.requests.single.path, '/orders/a%2Fb');
  });
}
