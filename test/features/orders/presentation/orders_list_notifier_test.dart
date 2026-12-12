import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/database/database_provider.dart';
import 'package:pedidos_em_campo/core/network/api_envelope.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/storage/secure_storage.dart';
import 'package:pedidos_em_campo/core/sync/connectivity.dart';
import 'package:pedidos_em_campo/core/utils/clock.dart';
import 'package:pedidos_em_campo/core/utils/id_generator.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';
import 'package:pedidos_em_campo/features/catalog/data/catalog_api.dart';
import 'package:pedidos_em_campo/features/catalog/domain/customer.dart';
import 'package:pedidos_em_campo/features/catalog/domain/product.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/orders_list_notifier.dart';

import '../../../helpers/fake_network.dart';
import '../../../helpers/in_memory_store.dart';
import '../../../helpers/order_fixtures.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

class _MockCatalogApi extends Mock implements CatalogApi {}

class _TestUser extends Notifier<AuthUser?> {
  _TestUser([this._initial = _seller]);

  final AuthUser? _initial;

  @override
  AuthUser? build() => _initial;

  void set(AuthUser? user) => state = user;
}

final _testUserProvider = NotifierProvider<_TestUser, AuthUser?>(_TestUser.new);

const _seller = AuthUser(
  uuid: 'seller-1',
  name: 'Bia Vendedora',
  email: 'bia@teste.com',
  role: UserRole.seller,
);

const _admin = AuthUser(
  uuid: 'admin-1',
  name: 'Ana Administradora',
  email: 'ana@teste.com',
  role: UserRole.admin,
);

final _networkError = const ApiException(kind: ApiErrorKind.network);

void main() {
  final now = DateTime.utc(2026, 12, 11, 15, 30);
  late AppDatabase db;
  late _MockOrdersApi api;
  late _MockCatalogApi catalog;
  late FakeNetwork network;
  late InMemoryStore storage;

  setUpAll(() => registerFallbackValue(OrderStatus.draft));

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    api = _MockOrdersApi();
    catalog = _MockCatalogApi();
    network = FakeNetwork();
    storage = InMemoryStore();
    final emptyMeta = const PageMeta(
      currentPage: 1,
      perPage: 100,
      total: 0,
      lastPage: 1,
    );
    when(() => catalog.customers(page: any(named: 'page'))).thenAnswer(
      (_) async => Paged<Customer>(items: const [], meta: emptyMeta),
    );
    when(
      () => catalog.products(page: any(named: 'page')),
    ).thenAnswer((_) async => Paged<Product>(items: const [], meta: emptyMeta));
  });
  tearDown(() => db.close());

  void answerPage(
    int page,
    FutureOr<Paged<OrderDto>> Function() answer, {
    OrderStatus? status,
  }) {
    when(
      () => api.list(
        page: page,
        perPage: any(named: 'perPage'),
        status: status == null
            ? any(named: 'status')
            : any(named: 'status', that: equals(status)),
      ),
    ).thenAnswer((_) async => answer());
  }

  void serverWith25() {
    answerPage(1, () => pageOf(orderDtos(1, 20), last: 2, total: 25));
    answerPage(
      2,
      () => pageOf(orderDtos(21, 25), current: 2, last: 2, total: 25),
    );
  }

  ProviderContainer container({AuthUser? user = _seller}) {
    final c = ProviderContainer(
      overrides: [
        _testUserProvider.overrideWith(() => _TestUser(user)),
        appDatabaseProvider.overrideWithValue(db),
        ordersApiProvider.overrideWithValue(api),
        catalogApiProvider.overrideWithValue(catalog),
        clockProvider.overrideWithValue(() => now),
        idGeneratorProvider.overrideWithValue(sequentialIds()),
        currentUserProvider.overrideWith((ref) => ref.watch(_testUserProvider)),
        secureStorageProvider.overrideWithValue(storage),
        networkMonitorProvider.overrideWithValue(network),
        serverProbeProvider.overrideWithValue(() async => true),
      ],
    );
    addTearDown(c.dispose);
    c.listen(ordersListProvider, (_, _) {}, fireImmediately: true);
    return c;
  }

  Future<OrdersListState> until(
    ProviderContainer c,
    bool Function(OrdersListState state) test,
  ) async {
    for (var i = 0; i < 200; i++) {
      final state = c.read(ordersListProvider);
      if (test(state)) return state;
      await Future<void>.delayed(Duration.zero);
    }
    fail(
      'Estado esperado não chegou: ${c.read(ordersListProvider).orders.length} pedidos',
    );
  }

  bool idle(OrdersListState s) =>
      s.cacheLoaded && !s.isRefreshing && !s.isLoadingMore;

  OrdersListNotifier notifier(ProviderContainer c) =>
      c.read(ordersListProvider.notifier);

  test('começa no skeleton e mostra a primeira página', () async {
    serverWith25();
    final c = container();

    expect(c.read(ordersListProvider).showSkeleton, isTrue);
    final state = await until(
      c,
      (s) => idle(s) && s.orders.length == 20 && s.selectedCount == 20,
    );

    expect(state.page, 1);
    expect(state.hasMore, isTrue);
    expect(state.lastUpdatedAt, now);
    expect(state.showSkeleton, isFalse);
    expect(state.orders.first.serverUuid, 'srv-1');
    expect(state.canLoadMore, isTrue);
  });

  test('loadMore concatena a próxima página', () async {
    serverWith25();
    final c = container();
    await until(c, (s) => idle(s) && s.page == 1);

    await notifier(c).loadMore();
    final state = await until(c, (s) => s.orders.length == 25);

    expect(state.page, 2);
    expect(state.hasMore, isFalse);
    expect(state.orders.map((o) => o.serverUuid), [
      for (var n = 1; n <= 25; n++) 'srv-$n',
    ]);
  });

  test('para no last_page', () async {
    serverWith25();
    final c = container();
    await until(c, (s) => idle(s) && s.page == 1);
    await notifier(c).loadMore();
    await until(c, (s) => idle(s) && s.page == 2);

    await notifier(c).loadMore();

    expect(c.read(ordersListProvider).canLoadMore, isFalse);
    verifyNever(
      () => api.list(
        page: 3,
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    );
  });

  test('erro no loadMore mantém os itens e permite tentar de novo', () async {
    answerPage(1, () => pageOf(orderDtos(1, 20), last: 2, total: 25));
    answerPage(2, () => throw _networkError);
    final c = container();
    await until(c, (s) => idle(s) && s.page == 1);

    await notifier(c).loadMore();
    var state = c.read(ordersListProvider);

    expect(state.loadMoreError, _networkError);
    expect(state.orders, hasLength(20));
    expect(state.page, 1);
    expect(state.canLoadMore, isFalse);
    expect(state.showFullError, isFalse);

    answerPage(
      2,
      () => pageOf(orderDtos(21, 25), current: 2, last: 2, total: 25),
    );
    await notifier(c).retryLoadMore();
    state = await until(c, (s) => s.orders.length == 25);

    expect(state.loadMoreError, isNull);
    expect(state.page, 2);
  });

  test('lista vazia', () async {
    answerPage(1, () => pageOf(const []));
    final c = container();

    final state = await until(c, idle);

    expect(state.orders, isEmpty);
    expect(state.showEmpty, isTrue);
    expect(state.isFiltered, isFalse);
    expect(state.showFullError, isFalse);
    expect(state.canLoadMore, isFalse);
  });

  test(
    'erro na primeira carga sem nada salvo vira erro de tela cheia',
    () async {
      answerPage(1, () => throw _networkError);
      final c = container();

      var state = await until(c, idle);

      expect(state.showFullError, isTrue);
      expect(state.showEmpty, isFalse);
      expect(state.refreshError, _networkError);

      answerPage(1, () => pageOf(orderDtos(1, 3)));
      await notifier(c).refresh();
      state = await until(c, (s) => idle(s) && s.orders.length == 3);

      expect(state.refreshError, isNull);
      expect(state.showFullError, isFalse);
    },
  );

  test('sem rede, mostra os pedidos salvos no aparelho', () async {
    answerPage(1, () => pageOf(orderDtos(1, 5)));
    final first = container();
    await until(first, (s) => idle(s) && s.orders.length == 5);
    first.dispose();

    answerPage(1, () => throw _networkError);
    final c = container();
    final state = await until(c, (s) => idle(s) && s.refreshError != null);

    expect(state.orders, hasLength(5));
    expect(state.showFullError, isFalse);
    expect(state.showSkeleton, isFalse);
  });

  test('o filtro de status busca a primeira página daquele status', () async {
    answerPage(
      1,
      () => pageOf([
        orderDto(1, status: OrderStatus.sent),
        orderDto(2),
        orderDto(3, status: OrderStatus.sent),
      ]),
    );
    answerPage(
      1,
      () => pageOf([
        orderDto(1, status: OrderStatus.sent),
        orderDto(3, status: OrderStatus.sent),
        orderDto(4, status: OrderStatus.sent),
      ], total: 3),
      status: OrderStatus.sent,
    );
    final c = container();
    await until(c, (s) => idle(s) && s.orders.length == 3);

    await notifier(c).setFilter(OrderStatus.sent);
    final state = await until(
      c,
      (s) => idle(s) && s.orders.map((o) => o.serverUuid).contains('srv-4'),
    );

    expect(state.filter, OrderStatus.sent);
    expect(state.isFiltered, isTrue);
    expect(state.orders.every((o) => o.status == OrderStatus.sent), isTrue);
    expect(state.orders, hasLength(3));
    verify(
      () => api.list(
        page: 1,
        perPage: any(named: 'perPage'),
        status: OrderStatus.sent,
      ),
    ).called(1);
  });

  test('a busca filtra localmente, sem chamar a API', () async {
    answerPage(
      1,
      () => pageOf([
        orderDto(1, customerName: 'Mercado Bom Preço Ltda'),
        orderDto(2, customerName: 'Padaria Pão Dourado Ltda'),
      ]),
    );
    final c = container();
    await until(c, (s) => idle(s) && s.orders.length == 2);
    clearInteractions(api);

    notifier(c).setQuery('padaria');
    final state = await until(c, (s) => s.orders.length == 1);

    expect(state.orders.single.customer.name, 'Padaria Pão Dourado Ltda');
    verifyNever(
      () => api.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    );
  });

  test('trocar de usuário refaz a lista com o cache do novo usuário', () async {
    answerPage(1, () => pageOf(orderDtos(1, 3)));
    final c = container();
    await until(c, (s) => idle(s) && s.orders.length == 3);

    answerPage(1, () => pageOf([orderDto(9)]));
    c.read(_testUserProvider.notifier).set(_admin);
    final state = await until(
      c,
      (s) => idle(s) && s.orders.length == 1 && s.page == 1,
    );

    expect(state.orders.single.serverUuid, 'srv-9');
    expect(state.orders.single.ownerUserUuid, _admin.uuid);
  });

  test('o contador vem do banco (não do total da API) e segue o '
      'filtro', () async {
    answerPage(
      1,
      () => pageOf(
        [
          orderDto(1),
          orderDto(2, status: OrderStatus.sent),
          orderDto(3, status: OrderStatus.sent),
        ],
        last: 5,
        total: 90,
      ),
    );
    final c = container();
    final all = await until(c, (s) => idle(s) && s.selectedCount == 3);
    expect(all.counts, {OrderStatus.draft: 1, OrderStatus.sent: 2});

    answerPage(1, () => throw _networkError, status: OrderStatus.sent);
    await notifier(c).setFilter(OrderStatus.sent);
    expect(c.read(ordersListProvider).selectedCount, 2);

    notifier(c).setQuery('não existe');
    final searched = await until(c, (s) => s.orders.isEmpty);
    expect(searched.selectedCount, 2);
  });

  test('sem rede, busca ou filtro sem resultado não diz que falta pedido '
      'salvo', () async {
    answerPage(1, () => pageOf(orderDtos(1, 5)));
    final first = container();
    await until(first, (s) => idle(s) && s.orders.length == 5);
    first.dispose();

    answerPage(1, () => throw _networkError);
    final c = container();
    await until(c, (s) => idle(s) && s.refreshError != null);
    notifier(c).setQuery('não existe');
    final state = await until(c, (s) => s.orders.isEmpty);

    expect(state.showFullError, isFalse);
    expect(state.showEmpty, isTrue);
    expect(state.isFiltered, isTrue);
  });

  test('a rede volta: busca a primeira página de novo', () async {
    network = FakeNetwork(up: false);
    answerPage(1, () => throw _networkError);
    final c = container();
    await until(c, (s) => idle(s) && s.refreshError != null);
    expect(c.read(onlineProvider), isFalse);

    answerPage(1, () => pageOf(orderDtos(1, 2)));
    network.change(up: true);

    final state = await until(c, (s) => idle(s) && s.orders.length == 2);
    expect(state.refreshError, isNull);
  });

  test('o horário da última sincronização vale ao abrir sem rede', () async {
    answerPage(1, () => pageOf(orderDtos(1, 2)));
    final first = container();
    await until(first, (s) => idle(s) && s.orders.length == 2);
    first.dispose();
    expect(storage.values[StorageKeys.lastRefreshAt(_seller.uuid)], isNotNull);

    answerPage(1, () => throw _networkError);
    final c = container();
    final state = await until(
      c,
      (s) => idle(s) && s.refreshError != null && s.lastUpdatedAt != null,
    );
    expect(state.lastUpdatedAt, now);
  });

  test('sem usuário logado não busca nada', () async {
    final c = container(user: null);
    await pumpEventQueue();

    expect(c.read(ordersListProvider).orders, isEmpty);
    verifyNever(
      () => api.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    );
  });
}
