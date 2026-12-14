import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/app/router.dart';
import 'package:pedidos_em_campo/app/theme/app_theme.dart';
import 'package:pedidos_em_campo/app/theme/app_typography.dart';
import 'package:pedidos_em_campo/app/widgets/offline_bar.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/storage/api_key_store.dart';
import 'package:pedidos_em_campo/core/storage/secure_storage.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';
import 'package:pedidos_em_campo/features/auth/data/auth_api.dart';
import 'package:pedidos_em_campo/features/auth/presentation/login_page.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_conflict_page.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_detail_page.dart';
import 'package:pedidos_em_campo/features/orders/presentation/widgets/sync_badge.dart';

import '../helpers/conflict_fixtures.dart';
import '../helpers/fake_network.dart';
import '../helpers/in_memory_store.dart';
import '../helpers/order_fixtures.dart';
import '../helpers/orders_test_app.dart';
import '../helpers/sync_test_setup.dart';

class _MockAuthApi extends Mock implements AuthApi {}

const _tallPhone = Size(1200, 3900);

Future<void> _loadManrope() async {
  final loader = FontLoader(AppTypography.fontFamily);
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/Manrope-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(bytes.buffer.asByteData()));
  }
  await loader.load();
}

void main() {
  final now = DateTime.utc(2026, 12, 11, 15, 30);
  late AppDatabase db;
  late MockOrdersApi api;
  late MockCatalogApi catalog;

  setUpAll(() async {
    registerFallbackValue(OrderStatus.draft);
    registerFallbackValue(coffeeInput(1));
    await initializeDateFormatting(Formatters.locale);
  });

  setUp(() {
    db = memoryDatabase();
    api = MockOrdersApi();
    catalog = MockCatalogApi();
    stubEmptyCatalog(catalog);
  });
  tearDown(() => db.close());

  Future<void> pumpLogin(WidgetTester tester, InMemoryStore storage) async {
    tester.view.physicalSize = _tallPhone;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authApiProvider.overrideWithValue(_MockAuthApi()),
          secureStorageProvider.overrideWithValue(storage),
          apiKeyReaderProvider.overrideWithValue(() async => 'chave'),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const LoginPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<String> seedOrderInConflict(WidgetTester tester) async =>
      (await tester.runAsync(
        () => seedConflict(
          db,
          base: orderDto(1, items: const [coffee]),
          change: (r, id) => r.updateOrder(
            ownerUuid: seller.uuid,
            localId: id,
            input: coffeeInput(2),
          ),
          error: httpError(409, message: 'Versão desatualizada.'),
          server: orderDto(1, version: 2, items: const [sugar]),
        ),
      ))!;

  Future<void> seedPendingOrder(WidgetTester tester) => tester.runAsync(
    () => ordersRepository(
      api: MockOrdersApi(),
      db: db,
      clock: () => now,
      idPrefix: 'pendente',
    ).createOrder(ownerUuid: seller.uuid, input: coffeeInput(3)),
  );

  Future<void> seedCatalog(WidgetTester tester) => tester.runAsync(() async {
    await db
        .into(db.customers)
        .insert(
          CustomersCompanion.insert(
            uuid: 'cust-1',
            name: 'Mercearia Dona Rosa Ltda',
            document: '67.890.123/0001-55',
            city: 'Cambé',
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
            active: const Value(true),
            cachedAt: now,
          ),
        );
  });

  Future<void> open(
    WidgetTester tester, {
    String location = AppRoutes.home,
    FakeNetwork? network,
  }) async {
    await pumpOrdersApp(
      tester,
      db: db,
      ordersApi: api,
      catalogApi: catalog,
      now: now,
      initialLocation: location,
      network: network,
    );
    tester.view.physicalSize = _tallPhone;
    await settle(tester);
  }

  final screens = <(String, Future<void> Function(WidgetTester))>[];
  void screen(String name, Future<void> Function(WidgetTester) arrange) =>
      screens.add((name, arrange));

  screen('login', (tester) async {
    await pumpLogin(tester, InMemoryStore());

    expect(find.text('Esqueceu a senha?'), findsOneWidget);
  });

  screen('login com sessão expirada e erros nos campos', (tester) async {
    final storage = InMemoryStore();
    storage.values[StorageKeys.authUser] =
        '{"uuid":"u-1","name":"Bia","email":"bia@teste.com","type":"seller"}';
    await pumpLogin(tester, storage);
    await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
    await tester.pumpAndSettle();

    expect(find.text('Sessão expirada'), findsOneWidget);
    expect(find.text('Informe a senha.'), findsOneWidget);
  });

  Future<void> openList(WidgetTester tester, {FakeNetwork? network}) async {
    await seedOrderInConflict(tester);
    await tester.runAsync(
      () => db
          .update(db.orders)
          .write(const OrdersCompanion(customerName: Value('Padaria Central'))),
    );
    await seedPendingOrder(tester);
    final synced = orderDto(5, status: OrderStatus.sent);
    when(
      () => api.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    ).thenAnswer((_) async => pageOf([orderDto(1, version: 2), synced]));
    when(() => api.get(any())).thenAnswer((_) async => synced);
    when(() => api.create(any())).thenThrow(httpError(429));
    await open(tester, network: network);
  }

  screen('lista com sincronizado, pendente e em conflito', (tester) async {
    await openList(tester);

    for (final badge in ['Sincronizado', 'Pendente', 'Conflito']) {
      expect(find.text(badge), findsOneWidget);
    }
    expect(find.text('1 pedido com conflito'), findsOneWidget);
  });

  screen('lista offline', (tester) async {
    final network = FakeNetwork();
    await openList(tester, network: network);
    network.change(up: false);
    await settle(tester);

    expect(find.byType(OfflineBar), findsOneWidget);
    expect(find.text('Sincronizado'), findsOneWidget);
  });

  screen('detalhe em conflito', (tester) async {
    final localId = await seedOrderInConflict(tester);
    await open(tester, location: AppRoutes.orderDetailPath(localId));

    expect(find.byType(OrderDetailPage), findsOneWidget);
    expect(tester.widget<SyncBadge>(find.byType(SyncBadge)).onTap, isNotNull);
    expect(find.text('Café Torrado 500g'), findsOneWidget);
  });

  screen('formulário com cliente e item', (tester) async {
    await seedCatalog(tester);
    await open(tester, location: AppRoutes.newOrder);
    for (final label in [
      'Escolher cliente',
      'Mercearia Dona Rosa Ltda',
      'Adicionar produto',
      'Café Torrado 500g',
    ]) {
      await tester.tap(find.text(label));
      await settle(tester);
    }

    expect(find.text('Trocar'), findsOneWidget);
    expect(find.text('1 de no máximo 100'), findsOneWidget);
  });

  screen('tela de conflito', (tester) async {
    final localId = await seedOrderInConflict(tester);
    await open(tester, location: AppRoutes.orderConflictPath(localId));

    expect(find.byType(OrderConflictPage), findsOneWidget);
    expect(find.text('Manter a minha'), findsOneWidget);
    expect(find.text('Usar a do servidor'), findsOneWidget);
  });

  void check(String description, AccessibilityGuideline guideline) {
    for (final (name, arrange) in screens) {
      testWidgets('$name: $description', (tester) async {
        final semantics = tester.ensureSemantics();
        await arrange(tester);
        await expectLater(tester, meetsGuideline(guideline));
        semantics.dispose();
      });
    }
  }

  // Precisa vir antes de carregar a Manrope: a medição é feita em 1x, e nela o
  // traço fino vira só antialiasing. A fonte de teste pinta blocos na cor exata.
  group('contraste', () {
    check('os textos têm contraste AA', textContrastGuideline);
    check(
      'badges, chips e cards também têm contraste AA',
      CustomMinimumContrastGuideline(finder: find.byType(Text)),
    );
  });

  group('toque', () {
    setUpAll(_loadManrope);

    check('os alvos de toque têm ao menos 44 x 44', iOSTapTargetGuideline);
    check('os alvos de toque têm rótulo', labeledTapTargetGuideline);
  });
}
