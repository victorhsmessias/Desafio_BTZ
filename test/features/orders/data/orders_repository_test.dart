import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_envelope.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_failures.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

import '../../../helpers/order_fixtures.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

const _owner = 'user-1';

void main() {
  late AppDatabase db;
  late _MockOrdersApi api;
  late OrdersRepository repository;

  setUpAll(() => registerFallbackValue(OrderStatus.draft));

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    api = _MockOrdersApi();
    repository = OrdersRepository(api: api, db: db, newId: sequentialIds());
  });
  tearDown(() => db.close());

  void answerList(Paged<OrderDto> page, {OrderStatus? status}) {
    when(
      () => api.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: status == null
            ? any(named: 'status')
            : any(named: 'status', that: equals(status)),
      ),
    ).thenAnswer((_) async => page);
  }

  Future<List<OrderRow>> rows() => (db.select(
    db.orders,
  )..orderBy([(o) => OrderingTerm.desc(o.createdAt)])).get();

  Future<PageMeta> fetch({int page = 1, OrderStatus? status, String? owner}) =>
      repository.fetchPage(
        ownerUuid: owner ?? _owner,
        page: page,
        status: status,
      );

  group('fetchPage', () {
    test('grava a página no SQLite (centavos) e devolve o meta', () async {
      answerList(pageOf(orderDtos(1, 20), last: 2, total: 25));

      final meta = await fetch();

      expect(meta.hasMore, isTrue);
      expect(meta.total, 25);
      final saved = await rows();
      expect(saved, hasLength(20));
      expect(saved.first.serverUuid, 'srv-1');
      expect(saved.first.totalCents, 5085);
      expect(saved.first.ownerUserUuid, _owner);
      expect(saved.first.itemsLoaded, isFalse);
      verify(() => api.list(page: 1, perPage: 20, status: null)).called(1);
    });

    test('rebuscar o mesmo pedido mantém o local_id', () async {
      answerList(pageOf([orderDto(1)]));
      await fetch();
      final first = (await rows()).single.localId;

      answerList(pageOf([orderDto(1, version: 2, totalCents: 9900)]));
      await fetch();

      final saved = (await rows()).single;
      expect(saved.localId, first);
      expect(saved.version, 2);
      expect(saved.totalCents, 9900);
    });

    test(
      'versão nova descarta os itens em cache; mesma versão mantém',
      () async {
        when(() => api.get('srv-1'))
            .thenAnswer((_) async => orderDto(1, items: const [coffee, sugar]));
        answerList(pageOf([orderDto(1)]));
        await fetch();
        final localId = (await rows()).single.localId;
        await repository.fetchDetail(ownerUuid: _owner, localId: localId);

        await fetch(); // mesma versão
        expect((await rows()).single.itemsLoaded, isTrue);
        expect(await db.select(db.orderItems).get(), hasLength(2));

        answerList(pageOf([orderDto(1, version: 2)]));
        await fetch();
        expect((await rows()).single.itemsLoaded, isFalse);
        expect(await db.select(db.orderItems).get(), isEmpty);
      },
    );

    test('resposta atrasada com versão mais velha não sobrescreve', () async {
      when(
        () => api.get('srv-1'),
      ).thenAnswer((_) async => orderDto(1, version: 3, items: const [coffee]));
      answerList(pageOf([orderDto(1, version: 3)]));
      await fetch();
      final localId = (await rows()).single.localId;
      await repository.fetchDetail(ownerUuid: _owner, localId: localId);

      // A lista foi pedida antes da mudança e chegou depois do detalhe.
      answerList(pageOf([orderDto(1, version: 2, totalCents: 100)]));
      await fetch();

      final saved = (await rows()).single;
      expect(saved.version, 3);
      expect(saved.totalCents, 5085);
      expect(saved.itemsLoaded, isTrue);
      expect(await db.select(db.orderItems).get(), hasLength(1));
    });

    test('o cache é separado por usuário logado', () async {
      answerList(pageOf([orderDto(1)]));

      await fetch(owner: 'seller');
      await fetch(owner: 'admin');

      final saved = await rows();
      expect(saved.map((r) => r.serverUuid), ['srv-1', 'srv-1']);
      expect(saved.map((r) => r.ownerUserUuid).toSet(), {'seller', 'admin'});
      final sellerOrders = await repository
          .watchOrders(ownerUuid: 'seller')
          .first;
      expect(sellerOrders, hasLength(1));
    });

    test('erro da API não altera o banco', () async {
      answerList(pageOf(orderDtos(1, 3)));
      await fetch();
      when(
        () => api.list(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).thenThrow(const ApiException(kind: ApiErrorKind.network));

      await expectLater(fetch(), throwsA(isA<ApiException>()));
      expect(await rows(), hasLength(3));
    });
  });

  group('reconciliação', () {
    test('primeira e única página remove o que sumiu do servidor', () async {
      answerList(pageOf(orderDtos(1, 3)));
      await fetch();

      answerList(pageOf([orderDto(1), orderDto(3)]));
      await fetch();

      expect((await rows()).map((r) => r.serverUuid), ['srv-1', 'srv-3']);
    });

    test('página do meio só limpa o próprio trecho', () async {
      // Cache: pedidos 1..9 (1 é o mais novo).
      answerList(pageOf(orderDtos(1, 9)));
      await fetch();

      // Página 2 de 3 cobre os pedidos 4..6; o 5 foi excluído no servidor.
      answerList(pageOf([orderDto(4), orderDto(6)], current: 2, last: 3));
      await fetch(page: 2);

      expect((await rows()).map((r) => r.serverUuid), [
        'srv-1',
        'srv-2',
        'srv-3',
        'srv-4',
        'srv-6',
        'srv-7',
        'srv-8',
        'srv-9',
      ]);
    });

    test('última página limpa também os mais antigos', () async {
      answerList(pageOf(orderDtos(1, 5)));
      await fetch();

      answerList(pageOf([orderDto(3)], current: 2, last: 2));
      await fetch(page: 2);

      // 1 e 2 são mais novos que a página: ficam; 4 e 5 somem.
      expect((await rows()).map((r) => r.serverUuid), [
        'srv-1',
        'srv-2',
        'srv-3',
      ]);
    });

    test('primeira página vazia esvazia o cache do filtro', () async {
      answerList(pageOf([orderDto(1, status: OrderStatus.sent), orderDto(2)]));
      await fetch();

      answerList(pageOf(const []), status: OrderStatus.sent);
      await fetch(status: OrderStatus.sent);

      // Só o enviado sai; o rascunho está fora do filtro.
      expect((await rows()).map((r) => r.serverUuid), ['srv-2']);
    });

    test('não toca no cache de outro usuário', () async {
      answerList(pageOf(orderDtos(1, 2)));
      await fetch(owner: 'admin');

      answerList(pageOf(const []));
      await fetch(owner: 'seller');

      expect(await rows(), hasLength(2));
    });
  });

  group('fetchDetail', () {
    test('grava os itens e marca items_loaded', () async {
      answerList(pageOf([orderDto(1)]));
      await fetch();
      final localId = (await rows()).single.localId;
      when(() => api.get('srv-1'))
          .thenAnswer((_) async => orderDto(1, items: const [sugar, coffee]));

      await repository.fetchDetail(ownerUuid: _owner, localId: localId);

      final detail = await repository
          .watchOrder(ownerUuid: _owner, localId: localId)
          .first;
      expect(detail!.order.itemsLoaded, isTrue);
      expect(detail.order.items.map((i) => i.position), [1, 2]);
      expect(detail.order.items.first.unitPriceCents, 1890);
    });

    test('o detalhe junta o SKU e a cidade do catálogo em cache', () async {
      final now = DateTime.utc(2026, 12, 11);
      await db
          .into(db.customers)
          .insert(
            CustomersCompanion.insert(
              uuid: 'cust-1',
              name: 'Cliente 1 Ltda',
              document: '11.222.333/0001-01',
              city: 'Londrina',
              state: 'PR',
              cachedAt: now,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              uuid: 'prod-1',
              sku: 'CAFE-500',
              name: 'Café Torrado 500g',
              unit: 'UN',
              priceCents: 1890,
              cachedAt: now,
            ),
          );
      answerList(pageOf([orderDto(1)]));
      await fetch();
      final localId = (await rows()).single.localId;
      when(() => api.get('srv-1'))
          .thenAnswer((_) async => orderDto(1, items: const [coffee, sugar]));
      await repository.fetchDetail(ownerUuid: _owner, localId: localId);

      final detail = await repository
          .watchOrder(ownerUuid: _owner, localId: localId)
          .first;

      expect(detail!.customerLocation, 'Londrina, PR');
      expect(detail.skuByProduct, {'prod-1': 'CAFE-500'});
    });

    test('404 remove o pedido do cache e avisa', () async {
      answerList(pageOf([orderDto(1)]));
      await fetch();
      final localId = (await rows()).single.localId;
      when(
        () => api.get('srv-1'),
      ).thenThrow(const ApiException(kind: ApiErrorKind.http, statusCode: 404));

      await expectLater(
        repository.fetchDetail(ownerUuid: _owner, localId: localId),
        throwsA(isA<OrderNotFoundException>()),
      );
      expect(await rows(), isEmpty);
    });

    test('falha de rede mantém o pedido e os itens em cache', () async {
      answerList(pageOf([orderDto(1)]));
      await fetch();
      final localId = (await rows()).single.localId;
      when(() => api.get('srv-1'))
          .thenAnswer((_) async => orderDto(1, items: const [coffee]));
      await repository.fetchDetail(ownerUuid: _owner, localId: localId);
      when(() => api.get('srv-1'))
          .thenThrow(const ApiException(kind: ApiErrorKind.network));

      await expectLater(
        repository.fetchDetail(ownerUuid: _owner, localId: localId),
        throwsA(isA<ApiException>()),
      );
      expect((await rows()).single.itemsLoaded, isTrue);
      expect(await db.select(db.orderItems).get(), hasLength(1));
    });

    test('pedido que não está no aparelho', () async {
      await expectLater(
        repository.fetchDetail(ownerUuid: _owner, localId: 'nada'),
        throwsA(isA<OrderNotFoundException>()),
      );
      verifyNever(() => api.get(any()));
    });
  });

  group('watchOrders', () {
    setUp(() async {
      answerList(
        pageOf([
          orderDto(
            1,
            status: OrderStatus.sent,
            customerName: 'Mercado Bom Preço Ltda',
            document: '11.222.333/0001-81',
          ),
          orderDto(
            2,
            customerName: 'Padaria Pão Dourado Ltda',
            document: '23.456.789/0001-10',
          ),
          orderDto(
            3,
            status: OrderStatus.invoiced,
            customerName: 'Mercado Central Ltda',
            document: '34.567.890/0001-22',
          ),
        ]),
      );
      await fetch();
    });

    Future<List<String>> names({OrderStatus? status, String query = ''}) async {
      final orders = await repository
          .watchOrders(ownerUuid: _owner, status: status, query: query)
          .first;
      return orders.map((o) => o.customer.name).toList();
    }

    test('ordena do mais novo para o mais antigo', () async {
      expect(await names(), [
        'Mercado Bom Preço Ltda',
        'Padaria Pão Dourado Ltda',
        'Mercado Central Ltda',
      ]);
    });

    test('filtra por status', () async {
      expect(await names(status: OrderStatus.invoiced), [
        'Mercado Central Ltda',
      ]);
    });

    test('busca pelo nome sem diferenciar maiúsculas', () async {
      expect(await names(query: 'mercado'), [
        'Mercado Bom Preço Ltda',
        'Mercado Central Ltda',
      ]);
    });

    test('busca pelo CNPJ com ou sem máscara', () async {
      expect(await names(query: '23456789'), ['Padaria Pão Dourado Ltda']);
      expect(await names(query: '34.567.890/0001-22'), [
        'Mercado Central Ltda',
      ]);
    });

    test('busca sem diferenciar acentos nem maiúsculas acentuadas', () async {
      expect(await names(query: 'PÃO'), ['Padaria Pão Dourado Ltda']);
      expect(await names(query: 'preco'), ['Mercado Bom Preço Ltda']);
    });

    test('busca combinada com status', () async {
      expect(await names(status: OrderStatus.sent, query: 'mercado'), [
        'Mercado Bom Preço Ltda',
      ]);
    });
  });
}
