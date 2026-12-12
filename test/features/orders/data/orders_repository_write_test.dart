import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_failures.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_input.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

import '../../../helpers/order_fixtures.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

const _owner = 'user-1';

const _input = OrderInput(
  customer: OrderCustomer(
    uuid: 'cust-1',
    name: 'Cliente 1 Ltda',
    document: '11.222.333/0001-01',
  ),
  notes: 'Entregar pela manhã',
  items: [
    OrderLineInput(
      productUuid: 'prod-1',
      productName: 'Café Torrado 500g',
      quantity: 12,
      unitPriceCents: 1890,
    ),
  ],
);

ApiException _http(int status, {Map<String, List<String>>? fields}) =>
    ApiException(
      kind: ApiErrorKind.http,
      statusCode: status,
      message: 'Erro $status',
      fieldErrors: fields ?? const {},
    );

const _network = ApiException(kind: ApiErrorKind.network);

void main() {
  late AppDatabase db;
  late _MockOrdersApi api;
  late OrdersRepository repository;

  setUpAll(() {
    registerFallbackValue(OrderStatus.draft);
    registerFallbackValue(_input);
  });

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    api = _MockOrdersApi();
    repository = OrdersRepository(api: api, db: db, newId: sequentialIds());
  });
  tearDown(() => db.close());

  /// Grava [dto] no banco como se tivesse vindo da lista e do detalhe.
  Future<String> seed(OrderDto dto) async {
    when(
      () => api.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    ).thenAnswer((_) async => pageOf([dto]));
    await repository.fetchPage(ownerUuid: _owner, page: 1);
    final localId = (await db.select(db.orders).getSingle()).localId;
    if (dto.items != null) {
      when(() => api.get(dto.uuid)).thenAnswer((_) async => dto);
      await repository.fetchDetail(ownerUuid: _owner, localId: localId);
    }
    return localId;
  }

  Future<OrderRow?> row(String localId) => (db.select(
    db.orders,
  )..where((o) => o.localId.equals(localId))).getSingleOrNull();

  Future<List<OrderItemRow>> items(String localId) => (db.select(
    db.orderItems,
  )..where((i) => i.orderLocalId.equals(localId))).get();

  group('createOrder', () {
    test(
      'cria na API, grava com server_uuid e itens e devolve o local_id',
      () async {
        when(() => api.create(any())).thenAnswer(
          (_) async => orderDto(1, items: [coffee], totalCents: 22680),
        );

        final localId = await repository.createOrder(
          ownerUuid: _owner,
          input: _input,
        );

        expect(localId, 'local-1');
        final saved = (await row(localId))!;
        expect(saved.serverUuid, 'srv-1');
        expect(saved.ownerUserUuid, _owner);
        expect(saved.status, OrderStatus.draft);
        expect(saved.totalCents, 22680);
        expect(saved.version, 1);
        expect(saved.itemsLoaded, isTrue);
        expect(await items(localId), hasLength(1));
        verify(() => api.create(_input)).called(1);
      },
    );

    test(
      '422 vira erro por campo, com o índice do item, e não grava',
      () async {
        when(() => api.create(any())).thenThrow(
          _http(
            422,
            fields: {
              'customer_uuid': ['Cliente inválido.'],
              'items.0.product_uuid': ['Produto inativo.'],
              'notes': ['Observação longa demais.'],
            },
          ),
        );

        final error = await repository
            .createOrder(ownerUuid: _owner, input: _input)
            .then<Object?>((_) => null, onError: (Object e) => e);

        expect(error, isA<OrderValidationException>());
        final validation = error! as OrderValidationException;
        expect(validation.customer, ['Cliente inválido.']);
        expect(validation.items, {
          0: ['Produto inativo.'],
        });
        expect(validation.notes, ['Observação longa demais.']);
        expect(await db.select(db.orders).get(), isEmpty);
      },
    );

    test('429 sai como ApiException de limite, sem gravar', () async {
      when(() => api.create(any())).thenThrow(_http(429));

      await expectLater(
        repository.createOrder(ownerUuid: _owner, input: _input),
        throwsA(
          isA<ApiException>().having((e) => e.isRateLimited, 'limite', true),
        ),
      );
      expect(await db.select(db.orders).get(), isEmpty);
    });
  });

  group('updateOrder', () {
    test('envia a version em cache e grava a resposta', () async {
      final localId = await seed(orderDto(1, version: 3, items: [coffee]));
      when(() => api.update(any(), any(), version: any(named: 'version')))
          .thenAnswer(
            (_) async => orderDto(1, version: 4, items: [coffee, sugar]),
          );

      await repository.updateOrder(
        ownerUuid: _owner,
        localId: localId,
        input: _input,
      );

      verify(() => api.update('srv-1', _input, version: 3)).called(1);
      final saved = (await row(localId))!;
      expect(saved.version, 4);
      expect(await items(localId), hasLength(2));
    });

    test('com baseVersion, envia a versão da edição e não a do cache '
        '(o 409 não vira "manter a minha" silencioso)', () async {
      final localId = await seed(orderDto(1, version: 3, items: [coffee]));
      when(() => api.update(any(), any(), version: any(named: 'version')))
          .thenThrow(_http(409));
      when(() => api.get('srv-1'))
          .thenAnswer((_) async => orderDto(1, version: 4, items: [coffee]));

      // Primeira tentativa: 409 e o cache passa para a versão 4.
      await expectLater(
        repository.updateOrder(
          ownerUuid: _owner,
          localId: localId,
          input: _input,
          baseVersion: 3,
        ),
        throwsA(isA<OrderConflictException>()),
      );
      expect((await row(localId))!.version, 4);

      // Salvar de novo a mesma edição continua mandando a versão 3.
      await expectLater(
        repository.updateOrder(
          ownerUuid: _owner,
          localId: localId,
          input: _input,
          baseVersion: 3,
        ),
        throwsA(isA<OrderConflictException>()),
      );
      verify(() => api.update('srv-1', _input, version: 3)).called(2);
    });

    test('pedido que não é rascunho não chama a API', () async {
      final localId = await seed(
        orderDto(1, status: OrderStatus.sent, items: [coffee]),
      );

      await expectLater(
        repository.updateOrder(
          ownerUuid: _owner,
          localId: localId,
          input: _input,
        ),
        throwsA(
          isA<OrderNotEditableException>().having(
            (e) => e.itemsMissing,
            'itemsMissing',
            false,
          ),
        ),
      );
      verifyNever(
        () => api.update(any(), any(), version: any(named: 'version')),
      );
    });

    test('rascunho sem os itens em cache não chama a API', () async {
      final localId = await seed(orderDto(1));

      await expectLater(
        repository.updateOrder(
          ownerUuid: _owner,
          localId: localId,
          input: _input,
        ),
        throwsA(
          isA<OrderNotEditableException>().having(
            (e) => e.itemsMissing,
            'itemsMissing',
            true,
          ),
        ),
      );
      verifyNever(
        () => api.update(any(), any(), version: any(named: 'version')),
      );
    });

    test('409 com o pedido ainda em rascunho: versão desatualizada (E35), '
        'grava a versão do servidor', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      when(() => api.update(any(), any(), version: any(named: 'version')))
          .thenThrow(_http(409));
      when(() => api.get('srv-1')).thenAnswer(
        (_) async => orderDto(1, version: 2, items: [sugar], totalCents: 4392),
      );

      await expectLater(
        repository.updateOrder(
          ownerUuid: _owner,
          localId: localId,
          input: _input,
        ),
        throwsA(
          isA<OrderConflictException>().having(
            (e) => e.kind,
            'kind',
            OrderConflictKind.staleVersion,
          ),
        ),
      );
      final saved = (await row(localId))!;
      expect(saved.version, 2);
      expect(saved.totalCents, 4392);
      expect((await items(localId)).single.productUuid, sugar.productUuid);
    });

    test('409 com o pedido já enviado: status não permite (E34)', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      when(() => api.update(any(), any(), version: any(named: 'version')))
          .thenThrow(_http(409));
      when(() => api.get('srv-1')).thenAnswer(
        (_) async =>
            orderDto(1, status: OrderStatus.sent, version: 2, items: [coffee]),
      );

      await expectLater(
        repository.updateOrder(
          ownerUuid: _owner,
          localId: localId,
          input: _input,
        ),
        throwsA(
          isA<OrderConflictException>().having(
            (e) => e.kind,
            'kind',
            OrderConflictKind.statusNotAllowed,
          ),
        ),
      );
      expect((await row(localId))!.status, OrderStatus.sent);
    });

    test(
      '409 sem conseguir reler o pedido fica como versão desatualizada',
      () async {
        final localId = await seed(orderDto(1, items: [coffee]));
        when(() => api.update(any(), any(), version: any(named: 'version')))
            .thenThrow(_http(409));
        when(() => api.get('srv-1')).thenThrow(_network);

        await expectLater(
          repository.updateOrder(
            ownerUuid: _owner,
            localId: localId,
            input: _input,
          ),
          throwsA(
            isA<OrderConflictException>()
                .having((e) => e.kind, 'kind', OrderConflictKind.staleVersion)
                .having((e) => e.reloaded, 'reloaded', isFalse),
          ),
        );
        expect((await row(localId))!.version, 1);
      },
    );

    test('422 vira OrderValidationException e não altera o banco', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      when(() => api.update(any(), any(), version: any(named: 'version')))
          .thenThrow(
            _http(
              422,
              fields: {
                'items.0.product_uuid': ['O produto foi excluído.'],
              },
            ),
          );

      await expectLater(
        repository.updateOrder(
          ownerUuid: _owner,
          localId: localId,
          input: _input,
        ),
        throwsA(
          isA<OrderValidationException>().having((e) => e.items, 'items', {
            0: ['O produto foi excluído.'],
          }),
        ),
      );
      expect((await row(localId))!.version, 1);
      expect(await items(localId), hasLength(1));
    });

    test('404 tira o pedido do aparelho', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      when(() => api.update(any(), any(), version: any(named: 'version')))
          .thenThrow(_http(404));

      await expectLater(
        repository.updateOrder(
          ownerUuid: _owner,
          localId: localId,
          input: _input,
        ),
        throwsA(isA<OrderNotFoundException>()),
      );
      expect(await row(localId), isNull);
      expect(await items(localId), isEmpty);
    });
  });

  group('changeStatus', () {
    test('enviar manda a version e grava o novo status', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      when(
        () => api.changeStatus(any(), any(), version: any(named: 'version')),
      ).thenAnswer(
        (_) async =>
            orderDto(1, status: OrderStatus.sent, version: 2, items: [coffee]),
      );

      await repository.changeStatus(
        ownerUuid: _owner,
        localId: localId,
        target: OrderStatus.sent,
      );

      verify(() => api.changeStatus('srv-1', OrderStatus.sent, version: 1))
          .called(1);
      final saved = (await row(localId))!;
      expect(saved.status, OrderStatus.sent);
      expect(saved.version, 2);
    });

    test('faturar manda invoiced com a version do pedido enviado', () async {
      final localId = await seed(
        orderDto(1, status: OrderStatus.sent, version: 2),
      );
      when(() => api.changeStatus(any(), any(), version: any(named: 'version')))
          .thenAnswer(
            (_) async => orderDto(1, status: OrderStatus.invoiced, version: 3),
          );

      await repository.changeStatus(
        ownerUuid: _owner,
        localId: localId,
        target: OrderStatus.invoiced,
      );

      verify(() => api.changeStatus('srv-1', OrderStatus.invoiced, version: 2))
          .called(1);
      expect((await row(localId))!.status, OrderStatus.invoiced);
    });

    test('403 (só admin fatura) relê o pedido e avisa', () async {
      final localId = await seed(
        orderDto(1, status: OrderStatus.sent, version: 2),
      );
      when(() => api.changeStatus(any(), any(), version: any(named: 'version')))
          .thenThrow(_http(403));
      when(() => api.get('srv-1')).thenAnswer(
        (_) async => orderDto(1, status: OrderStatus.sent, version: 2),
      );

      await expectLater(
        repository.changeStatus(
          ownerUuid: _owner,
          localId: localId,
          target: OrderStatus.invoiced,
        ),
        throwsA(isA<OrderForbiddenException>()),
      );
      verify(() => api.get('srv-1')).called(1);
      expect((await row(localId))!.status, OrderStatus.sent);
    });

    test(
      '409 ao enviar um pedido que já foi enviado: transição (E34)',
      () async {
        final localId = await seed(orderDto(1));
        when(
          () => api.changeStatus(any(), any(), version: any(named: 'version')),
        ).thenThrow(_http(409));
        when(() => api.get('srv-1')).thenAnswer(
          (_) async => orderDto(1, status: OrderStatus.sent, version: 2),
        );

        await expectLater(
          repository.changeStatus(
            ownerUuid: _owner,
            localId: localId,
            target: OrderStatus.sent,
          ),
          throwsA(
            isA<OrderConflictException>().having(
              (e) => e.kind,
              'kind',
              OrderConflictKind.statusNotAllowed,
            ),
          ),
        );
        expect((await row(localId))!.status, OrderStatus.sent);
      },
    );
  });

  group('deleteOrder', () {
    test('envia a version e tira o pedido e os itens do aparelho', () async {
      final localId = await seed(orderDto(1, version: 2, items: [coffee]));
      when(() => api.delete(any(), version: any(named: 'version')))
          .thenAnswer((_) async {});

      await repository.deleteOrder(ownerUuid: _owner, localId: localId);

      verify(() => api.delete('srv-1', version: 2)).called(1);
      expect(await row(localId), isNull);
      expect(await items(localId), isEmpty);
    });

    test(
      'pedido enviado não pode ser excluído e a API não é chamada',
      () async {
        final localId = await seed(orderDto(1, status: OrderStatus.sent));

        await expectLater(
          repository.deleteOrder(ownerUuid: _owner, localId: localId),
          throwsA(isA<OrderNotEditableException>()),
        );
        verifyNever(() => api.delete(any(), version: any(named: 'version')));
        expect(await row(localId), isNotNull);
      },
    );

    test('409 de versão mantém o pedido com a versão do servidor', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      when(() => api.delete(any(), version: any(named: 'version')))
          .thenThrow(_http(409));
      when(() => api.get('srv-1'))
          .thenAnswer((_) async => orderDto(1, version: 5, items: [coffee]));

      await expectLater(
        repository.deleteOrder(ownerUuid: _owner, localId: localId),
        throwsA(
          isA<OrderConflictException>().having(
            (e) => e.kind,
            'kind',
            OrderConflictKind.staleVersion,
          ),
        ),
      );
      expect((await row(localId))!.version, 5);
    });

    test('falha de rede mantém o pedido no aparelho', () async {
      final localId = await seed(orderDto(1, items: [coffee]));
      when(() => api.delete(any(), version: any(named: 'version')))
          .thenThrow(_network);

      await expectLater(
        repository.deleteOrder(ownerUuid: _owner, localId: localId),
        throwsA(isA<ApiException>()),
      );
      expect(await row(localId), isNotNull);
    });
  });

  test('pedido que não está no aparelho', () async {
    await expectLater(
      repository.changeStatus(
        ownerUuid: _owner,
        localId: 'nao-existe',
        target: OrderStatus.sent,
      ),
      throwsA(isA<OrderNotFoundException>()),
    );
  });
}
