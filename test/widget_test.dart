import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/app/app.dart';
import 'package:pedidos_em_campo/app/widgets/offline_bar.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/database/database_provider.dart';
import 'package:pedidos_em_campo/core/network/api_config.dart';
import 'package:pedidos_em_campo/core/network/api_envelope.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/network/auth_events.dart';
import 'package:pedidos_em_campo/core/storage/secure_storage.dart';
import 'package:pedidos_em_campo/core/sync/connectivity.dart';
import 'package:pedidos_em_campo/core/sync/sync_status.dart';
import 'package:pedidos_em_campo/core/utils/clock.dart';
import 'package:pedidos_em_campo/features/auth/data/auth_api.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';
import 'package:pedidos_em_campo/features/catalog/data/catalog_api.dart';
import 'package:pedidos_em_campo/features/catalog/domain/customer.dart';
import 'package:pedidos_em_campo/features/catalog/domain/product.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_input.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

import 'helpers/conflict_fixtures.dart';
import 'helpers/fake_network.dart';
import 'helpers/in_memory_store.dart';
import 'helpers/order_fixtures.dart';

class _MockAuthApi extends Mock implements AuthApi {}

class _MockOrdersApi extends Mock implements OrdersApi {}

class _MockCatalogApi extends Mock implements CatalogApi {}

const _emptyMeta = PageMeta(currentPage: 1, perPage: 20, total: 0, lastPage: 1);

const _userJson =
    '{"uuid":"u-1","name":"Bia Vendedora","email":"bia@teste.com","type":"seller"}';

void main() {
  final now = DateTime.utc(2026, 12, 11, 12);
  late _MockAuthApi api;
  late _MockOrdersApi ordersApi;
  late _MockCatalogApi catalogApi;
  late AppDatabase db;
  late InMemoryStore storage;
  late FakeNetwork network;

  setUpAll(() {
    registerFallbackValue(OrderStatus.draft);
    registerFallbackValue(
      const OrderInput(
        customer: OrderCustomer(uuid: 'x', name: 'x'),
        items: [],
      ),
    );
  });

  setUp(() {
    api = _MockAuthApi();
    ordersApi = _MockOrdersApi();
    catalogApi = _MockCatalogApi();
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    when(
      () => ordersApi.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    ).thenAnswer(
      (_) async => const Paged<OrderDto>(items: [], meta: _emptyMeta),
    );
    when(() => catalogApi.customers(page: any(named: 'page'))).thenAnswer(
      (_) async => const Paged<Customer>(items: [], meta: _emptyMeta),
    );
    when(() => catalogApi.products(page: any(named: 'page'))).thenAnswer(
      (_) async => const Paged<Product>(items: [], meta: _emptyMeta),
    );
    storage = InMemoryStore();
    network = FakeNetwork();
    when(() => api.me()).thenAnswer(
      (_) async => const AuthUser(
        uuid: 'u-1',
        name: 'Bia Vendedora',
        email: 'bia@teste.com',
        role: UserRole.seller,
      ),
    );
    when(() => api.logout()).thenAnswer((_) async {});
  });

  Future<ProviderContainer> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiConfigProvider.overrideWithValue(
            const ApiConfig(
              baseUrl: 'https://api.test/api/v1',
              apiKey: 'chave',
            ),
          ),
          secureStorageProvider.overrideWithValue(storage),
          authApiProvider.overrideWithValue(api),
          ordersApiProvider.overrideWithValue(ordersApi),
          catalogApiProvider.overrideWithValue(catalogApi),
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          networkMonitorProvider.overrideWithValue(network),
        ],
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();
    // O drift fecha as streams em um timer de 0 ms, que precisa rodar antes da
    // checagem de timers pendentes do flutter_test.
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });
    return ProviderScope.containerOf(tester.element(find.byType(App)));
  }

  Future<void> logout(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Conta de Bia Vendedora'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sair'));
    await tester.pumpAndSettle();
  }

  void saveSession() {
    storage.values[StorageKeys.authToken] = 'tok';
    storage.values[StorageKeys.authExpiresAt] = now
        .add(const Duration(hours: 3))
        .toIso8601String();
    storage.values[StorageKeys.authUser] = _userJson;
  }

  void leaveAndResume(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  testWidgets('sem sessão abre no login', (tester) async {
    await pumpApp(tester);

    expect(
      find.text('Acesse com o e-mail e a senha da sua conta.'),
      findsOneWidget,
    );
  });

  testWidgets('com sessão abre na lista de pedidos do vendedor', (
    tester,
  ) async {
    saveSession();
    await pumpApp(tester);

    expect(find.text('Meus pedidos'), findsOneWidget);
    expect(find.text('BV'), findsOneWidget);
    expect(find.text('Nenhum pedido ainda'), findsOneWidget);
  });

  testWidgets('entrar com "lembrar", sair e o e-mail continua preenchido', (
    tester,
  ) async {
    when(() => api.login(email: 'bia@teste.com', password: 'senha123'))
        .thenAnswer(
          (_) async => LoginResponse(
            accessToken: 'tok',
            expiresAt: now.add(const Duration(hours: 6)),
            user: const AuthUser(
              uuid: 'u-1',
              name: 'Bia Vendedora',
              email: 'bia@teste.com',
              role: UserRole.seller,
            ),
          ),
        );
    await pumpApp(tester);
    final fields = find.byType(TextFormField);

    await tester.enterText(fields.at(0), 'bia@teste.com');
    await tester.enterText(fields.at(1), 'senha123');
    await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
    await tester.pumpAndSettle();
    expect(find.text('Meus pedidos'), findsOneWidget);

    await logout(tester);

    expect(find.widgetWithText(TextFormField, 'bia@teste.com'), findsOneWidget);
  });

  testWidgets('Sair volta ao login', (tester) async {
    saveSession();
    await pumpApp(tester);

    await logout(tester);

    expect(
      find.text('Acesse com o e-mail e a senha da sua conta.'),
      findsOneWidget,
    );
    expect(find.text('Sessão expirada'), findsNothing);
  });

  testWidgets('401 E29 leva ao login com aviso de sessão expirada', (
    tester,
  ) async {
    saveSession();
    final container = await pumpApp(tester);

    container.read(authEventsProvider).emit(AuthFailure.sessionExpired);
    await tester.pumpAndSettle();

    expect(find.text('Sessão expirada'), findsOneWidget);
    expect(storage.values.containsKey(StorageKeys.authToken), isFalse);
    expect(storage.values[StorageKeys.authUser], _userJson);
  });

  testWidgets('pedido criado sem rede sobe ao voltar do segundo plano', (
    tester,
  ) async {
    saveSession();
    network.up = false;
    final container = await pumpApp(tester);
    await container
        .read(ordersRepositoryProvider)
        .createOrder(
          ownerUuid: 'u-1',
          input: const OrderInput(
            customer: OrderCustomer(uuid: 'cust-1', name: 'Cliente 1 Ltda'),
            items: [],
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text('Pendente'), findsOneWidget);
    expect(find.byType(OfflineBar), findsOneWidget);
    when(() => ordersApi.create(any())).thenAnswer((_) async => orderDto(1));

    network.up = true;
    leaveAndResume(tester);
    await tester.pumpAndSettle();

    verify(() => ordersApi.create(any())).called(1);
    expect(find.byType(OfflineBar), findsNothing);
    expect(find.text('Pendente'), findsNothing);
  });

  testWidgets('online, com o pedido em backoff, voltar do segundo plano envia '
      'na hora', (tester) async {
    saveSession();
    final container = await pumpApp(tester);
    when(() => ordersApi.create(any())).thenThrow(httpError(500));
    await container
        .read(ordersRepositoryProvider)
        .createOrder(ownerUuid: 'u-1', input: coffeeInput(1));
    await tester.pumpAndSettle();
    verify(() => ordersApi.create(any())).called(1);
    final waiting = await tester.runAsync(
      () => db.select(db.syncQueue).getSingle(),
    );
    expect(waiting!.nextAttemptAt!.isAfter(now), isTrue);

    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    verifyNever(() => ordersApi.create(any()));
    expect(container.read(onlineProvider), isTrue);
    expect(find.text('Pendente'), findsOneWidget);

    when(() => ordersApi.create(any())).thenAnswer((_) async => orderDto(1));
    leaveAndResume(tester);
    await tester.pump();
    await tester.pumpAndSettle();

    verify(() => ordersApi.create(any())).called(1);
    expect(find.text('Pendente'), findsNothing);
    expect(await tester.runAsync(() => db.select(db.syncQueue).get()), isEmpty);
  });

  testWidgets('401 no envio leva ao login sem apagar o pedido nem a '
      'fila', (tester) async {
    saveSession();
    final container = await pumpApp(tester);
    when(() => ordersApi.create(any())).thenAnswer((_) async {
      container.read(authEventsProvider).emit(AuthFailure.sessionExpired);
      throw const ApiException(kind: ApiErrorKind.http, statusCode: 401);
    });
    await container
        .read(ordersRepositoryProvider)
        .createOrder(
          ownerUuid: 'u-1',
          input: const OrderInput(
            customer: OrderCustomer(uuid: 'cust-1', name: 'Cliente 1 Ltda'),
            items: [],
          ),
        );
    await tester.pumpAndSettle();

    expect(find.text('Sessão expirada'), findsOneWidget);
    expect(storage.values.containsKey(StorageKeys.authToken), isFalse);
    final (orders, queue) = (await tester.runAsync(
      () async => (
        await db.select(db.orders).get(),
        await db.select(db.syncQueue).get(),
      ),
    ))!;
    expect(orders, hasLength(1));
    expect(queue, hasLength(1));
  });

  testWidgets('401 no envio → login com o aviso → entrar de novo retoma a '
      'fila sozinho', (tester) async {
    saveSession();
    final container = await pumpApp(tester);
    when(() => ordersApi.create(any())).thenAnswer((_) async {
      container.read(authEventsProvider).emit(AuthFailure.sessionExpired);
      throw httpError(401);
    });
    final repository = container.read(ordersRepositoryProvider);
    final first = await repository.createOrder(
      ownerUuid: 'u-1',
      input: coffeeInput(1),
    );
    await repository.createOrder(ownerUuid: 'u-1', input: coffeeInput(2));
    await tester.pumpAndSettle();

    expect(find.text('Sessão expirada'), findsOneWidget);
    verify(() => ordersApi.create(any())).called(1);

    final uploaded = <OrderDto>[];
    when(() => ordersApi.create(any())).thenAnswer((_) async {
      uploaded.add(orderDto(uploaded.length + 1));
      return uploaded.last;
    });
    when(
      () => ordersApi.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    ).thenAnswer((_) async => pageOf(uploaded));
    when(() => api.login(email: 'bia@teste.com', password: 'senha123'))
        .thenAnswer(
          (_) async => LoginResponse(
            accessToken: 'tok-2',
            expiresAt: now.add(const Duration(hours: 6)),
            user: const AuthUser(
              uuid: 'u-1',
              name: 'Bia Vendedora',
              email: 'bia@teste.com',
              role: UserRole.seller,
            ),
          ),
        );
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'bia@teste.com');
    await tester.enterText(fields.at(1), 'senha123');
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
    await tester.pumpAndSettle();

    expect(find.text('Meus pedidos'), findsOneWidget);
    verify(() => ordersApi.create(coffeeInput(1))).called(1);
    verify(() => ordersApi.create(coffeeInput(2))).called(1);
    final (orders, queue) = (await tester.runAsync(
      () async => (
        await db.select(db.orders).get(),
        await db.select(db.syncQueue).get(),
      ),
    ))!;
    expect(orders.map((o) => o.localId), contains(first));
    expect(orders.map((o) => o.syncStatus), [
      SyncStatus.synced,
      SyncStatus.synced,
    ]);
    expect(queue, isEmpty);
  });

  testWidgets('403 no envio: avisa por snackbar e o pedido volta ao estado do '
      'servidor', (tester) async {
    saveSession();
    final draft = orderDto(1, items: const [coffee]);
    when(
      () => ordersApi.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    ).thenAnswer((_) async => pageOf([draft]));
    when(() => ordersApi.get('srv-1')).thenAnswer((_) async => draft);
    when(() => ordersApi.changeStatus('srv-1', OrderStatus.sent, version: 1))
        .thenThrow(httpError(403, message: 'Você não pode enviar.'));
    final container = await pumpApp(tester);
    final row = await tester.runAsync(() => db.select(db.orders).getSingle());

    await container
        .read(ordersRepositoryProvider)
        .changeStatus(
          ownerUuid: 'u-1',
          localId: row!.localId,
          target: OrderStatus.sent,
        );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text(
          'Você não pode enviar.\nO pedido de Cliente 1 Ltda voltou ao estado '
          'do servidor.',
        ),
      ),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
    expect(find.text('Sincronizado'), findsOneWidget);
    expect(await tester.runAsync(() => db.select(db.syncQueue).get()), isEmpty);
  });

  testWidgets('401 E16 mostra o aviso de chave na home', (tester) async {
    saveSession();
    final container = await pumpApp(tester);

    container.read(authEventsProvider).emit(AuthFailure.invalidApiKey);
    await tester.pumpAndSettle();

    expect(find.text('Chave da API inválida ou vencida'), findsOneWidget);
    expect(
      find.textContaining('O envio dos pedidos está pausado.'),
      findsOneWidget,
    );
    await container
        .read(ordersRepositoryProvider)
        .createOrder(ownerUuid: 'u-1', input: coffeeInput(1));
    await tester.pumpAndSettle();
    expect(find.text('Pendente'), findsOneWidget);
    verifyNever(() => ordersApi.create(any()));
  });
}
