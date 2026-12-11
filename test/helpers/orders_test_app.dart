import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/app/router.dart';
import 'package:pedidos_em_campo/app/theme/app_theme.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/database/database_provider.dart';
import 'package:pedidos_em_campo/core/network/api_envelope.dart';
import 'package:pedidos_em_campo/core/utils/clock.dart';
import 'package:pedidos_em_campo/core/utils/id_generator.dart';
import 'package:pedidos_em_campo/features/auth/domain/auth_user.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';
import 'package:pedidos_em_campo/features/catalog/data/catalog_api.dart';
import 'package:pedidos_em_campo/features/catalog/domain/customer.dart';
import 'package:pedidos_em_campo/features/catalog/domain/product.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_detail_page.dart';
import 'package:pedidos_em_campo/features/orders/presentation/orders_page.dart';

import 'order_fixtures.dart';

class MockOrdersApi extends Mock implements OrdersApi {}

class MockCatalogApi extends Mock implements CatalogApi {}

const seller = AuthUser(
  uuid: 'seller-1',
  name: 'Bia Vendedora',
  email: 'bia@teste.com',
  role: UserRole.seller,
);

const admin = AuthUser(
  uuid: 'admin-1',
  name: 'Ana Administradora',
  email: 'ana@teste.com',
  role: UserRole.admin,
);

/// Banco em memória que fecha as streams sem timer pendente (necessário em
/// `testWidgets`).
AppDatabase memoryDatabase() => AppDatabase(
  DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
);

/// Catálogo vazio na API (a lista atualiza o catálogo em segundo plano).
void stubEmptyCatalog(MockCatalogApi catalog) {
  const meta = PageMeta(currentPage: 1, perPage: 100, total: 0, lastPage: 1);
  when(() => catalog.customers(page: any(named: 'page')))
      .thenAnswer((_) async => const Paged<Customer>(items: [], meta: meta));
  when(() => catalog.products(page: any(named: 'page')))
      .thenAnswer((_) async => const Paged<Product>(items: [], meta: meta));
}

/// Tela de teste com as rotas reais da lista e do detalhe (sem a sessão: o
/// usuário logado vem direto do `currentUserProvider`).
Future<GoRouter> pumpOrdersApp(
  WidgetTester tester, {
  required AppDatabase db,
  required OrdersApi ordersApi,
  required CatalogApi catalogApi,
  required DateTime now,
  AuthUser user = seller,
  String initialLocation = AppRoutes.home,
}) async {
  // Tamanho de celular (400 x 900 dp).
  tester.view.physicalSize = const Size(1200, 2700);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: AppRoutes.home,
        builder: (context, state) => const OrdersPage(),
      ),
      GoRoute(
        path: AppRoutes.orderDetail,
        builder: (context, state) =>
            OrderDetailPage(localId: state.pathParameters['localId']!),
      ),
    ],
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(user),
        appDatabaseProvider.overrideWithValue(db),
        ordersApiProvider.overrideWithValue(ordersApi),
        catalogApiProvider.overrideWithValue(catalogApi),
        clockProvider.overrideWithValue(() => now),
        idGeneratorProvider.overrideWithValue(sequentialIds()),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light(),
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: router,
      ),
    ),
  );

  // Desmonta a árvore e deixa o drift fechar as streams antes da checagem de
  // timers pendentes do flutter_test.
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    router.dispose();
  });
  return router;
}

/// Avança o relógio em passos curtos para as futures do banco e da API
/// mockada terminarem (sem `pumpAndSettle`, que não termina com um
/// `CircularProgressIndicator` na tela).
Future<void> settle(WidgetTester tester, {int frames = 10}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
