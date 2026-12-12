import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_envelope.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/core/utils/formatters.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_detail_page.dart';
import 'package:pedidos_em_campo/features/orders/presentation/widgets/orders_header.dart';
import 'package:pedidos_em_campo/features/orders/presentation/widgets/orders_skeleton.dart';

import '../../../helpers/order_fixtures.dart';
import '../../../helpers/orders_test_app.dart';

const _networkError = ApiException(kind: ApiErrorKind.network);

void main() {
  final now = DateTime.utc(2026, 12, 11, 15, 30);
  late AppDatabase db;
  late MockOrdersApi api;
  late MockCatalogApi catalog;

  setUpAll(() async {
    registerFallbackValue(OrderStatus.draft);
    await initializeDateFormatting(Formatters.locale);
  });

  setUp(() {
    db = memoryDatabase();
    api = MockOrdersApi();
    catalog = MockCatalogApi();
    stubEmptyCatalog(catalog);
  });
  tearDown(() => db.close());

  /// Responde `GET /orders?page=[page]` sem filtro (ou com [status]).
  void answerPage(
    int page,
    FutureOr<Paged<OrderDto>> Function() answer, {
    OrderStatus? status,
  }) {
    when(
      () => api.list(
        page: page,
        perPage: any(named: 'perPage'),
        status: any(
          named: 'status',
          that: status == null ? isNull : equals(status),
        ),
      ),
    ).thenAnswer((_) async => answer());
  }

  Future<void> pumpPage(WidgetTester tester, {bool asAdmin = false}) =>
      pumpOrdersApp(
        tester,
        db: db,
        ordersApi: api,
        catalogApi: catalog,
        now: now,
        user: asAdmin ? admin : seller,
      );

  Finder headerChip(String label) => find.descendant(
    of: find.byType(OrdersHeader),
    matching: find.text(label),
  );

  /// Os chips rolam na horizontal: traz o chip para a tela antes de tocar.
  Future<void> tapChip(WidgetTester tester, String label) async {
    await tester.ensureVisible(headerChip(label));
    await tester.pump();
    await tester.tap(headerChip(label));
  }

  testWidgets('mostra o skeleton na primeira carga e depois os pedidos', (
    tester,
  ) async {
    final firstPage = Completer<Paged<OrderDto>>();
    answerPage(1, () => firstPage.future);

    await pumpPage(tester);
    await settle(tester, frames: 3);

    expect(find.byType(OrdersSkeleton), findsOneWidget);
    expect(find.bySemanticsLabel('Carregando pedidos'), findsOneWidget);
    expect(find.text('Novo pedido'), findsNothing);

    firstPage.complete(pageOf(orderDtos(1, 3)));
    await settle(tester);

    expect(find.byType(OrdersSkeleton), findsNothing);
    expect(find.text('Cliente 1 Ltda'), findsOneWidget);
    expect(find.text('Cliente 3 Ltda'), findsOneWidget);
    expect(find.text('HOJE'), findsOneWidget);
    expect(find.text('Atualizado agora'), findsOneWidget);
    expect(find.text('Novo pedido'), findsOneWidget);
    expect(headerChip('Todos · 3'), findsOneWidget);
  });

  testWidgets(
    'lista vazia mostra "Nenhum pedido ainda" com o CTA "Criar primeiro pedido"',
    (tester) async {
      answerPage(1, () => pageOf(const []));

      await pumpPage(tester);
      await settle(tester);

      expect(find.text('Nenhum pedido ainda'), findsOneWidget);
      expect(find.text('Criar primeiro pedido'), findsOneWidget);
      // O CTA do vazio substitui o FAB.
      expect(find.text('Novo pedido'), findsNothing);

      await tester.tap(find.text('Criar primeiro pedido'));
      await settle(tester);

      // Abre o formulário de novo pedido.
      expect(find.text('Novo pedido'), findsOneWidget);
      expect(find.text('Salvar pedido'), findsOneWidget);
    },
  );

  testWidgets(
    'erro na primeira carga mostra a tela de erro e "Tentar de novo" chama a '
    'API de novo',
    (tester) async {
      var calls = 0;
      answerPage(1, () {
        if (calls++ == 0) throw _networkError;
        return pageOf(orderDtos(1, 2));
      });

      await pumpPage(tester);
      await settle(tester);

      expect(find.text('Não foi possível carregar'), findsOneWidget);
      expect(find.text('Tentar de novo'), findsOneWidget);
      expect(find.text('Cliente 1 Ltda'), findsNothing);

      await tester.tap(find.text('Tentar de novo'));
      await settle(tester);

      expect(find.text('Não foi possível carregar'), findsNothing);
      expect(find.text('Cliente 1 Ltda'), findsOneWidget);
      expect(find.text('Cliente 2 Ltda'), findsOneWidget);
      verify(
        () => api.list(
          page: 1,
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).called(2);
    },
  );

  testWidgets(
    'erro ao carregar a próxima página mostra o rodapé com retry e mantém os '
    'pedidos',
    (tester) async {
      answerPage(1, () => pageOf(orderDtos(1, 2), last: 2, total: 4));
      var page2Calls = 0;
      answerPage(2, () {
        if (page2Calls++ == 0) throw _networkError;
        return pageOf(orderDtos(3, 4), current: 2, last: 2, total: 4);
      });

      await pumpPage(tester);
      await settle(tester);

      // A lista curta monta o rodapé, que dispara o loadMore da página 2.
      expect(find.text('Não carregou a página 2'), findsOneWidget);
      expect(find.text('Cliente 1 Ltda'), findsOneWidget);
      expect(find.text('Cliente 2 Ltda'), findsOneWidget);

      await tester.tap(find.text('Tentar de novo'));
      await settle(tester);

      expect(find.text('Não carregou a página 2'), findsNothing);
      expect(find.text('Cliente 3 Ltda'), findsOneWidget);
      expect(find.text('Cliente 4 Ltda'), findsOneWidget);
      expect(find.text('Cliente 1 Ltda'), findsOneWidget);
      verify(
        () => api.list(
          page: 2,
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).called(2);
      // Última página: não pede a 3.
      verifyNever(
        () => api.list(
          page: 3,
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      );
    },
  );

  testWidgets(
    'chip "Enviado" busca a página do status e mostra só os enviados',
    (tester) async {
      final draft = orderDto(1);
      final sent2 = orderDto(2, status: OrderStatus.sent);
      final sent3 = orderDto(3, status: OrderStatus.sent);
      answerPage(1, () => pageOf([draft, sent2, sent3]));
      answerPage(1, () => pageOf([sent2, sent3]), status: OrderStatus.sent);

      await pumpPage(tester);
      await settle(tester);
      expect(find.text('Cliente 1 Ltda'), findsOneWidget);

      await tapChip(tester, 'Enviado');
      await settle(tester);

      expect(headerChip('Enviado · 2'), findsOneWidget);
      expect(headerChip('Todos'), findsOneWidget);
      expect(find.text('Cliente 1 Ltda'), findsNothing);
      expect(find.text('Cliente 2 Ltda'), findsOneWidget);
      expect(find.text('Cliente 3 Ltda'), findsOneWidget);
      verify(
        () => api.list(
          page: 1,
          perPage: any(named: 'perPage'),
          status: OrderStatus.sent,
        ),
      ).called(1);
    },
  );

  testWidgets(
    'filtro sem resultados mostra "Nenhum pedido encontrado" e mantém o FAB',
    (tester) async {
      answerPage(1, () => pageOf(orderDtos(1, 2)));
      answerPage(1, () => pageOf(const []), status: OrderStatus.invoiced);

      await pumpPage(tester);
      await settle(tester);
      await tapChip(tester, 'Faturado');
      await settle(tester);

      expect(find.text('Nenhum pedido encontrado'), findsOneWidget);
      expect(find.text('Criar primeiro pedido'), findsNothing);
      expect(find.text('Novo pedido'), findsOneWidget);
    },
  );

  testWidgets('busca por cliente ou CNPJ filtra no aparelho depois de 300 ms', (
    tester,
  ) async {
    answerPage(
      1,
      () => pageOf([
        orderDto(1, customerName: 'Mercado Bom Preço'),
        orderDto(
          2,
          customerName: 'Padaria Central',
          document: '44.555.666/0001-77',
        ),
        orderDto(3, customerName: 'Mercearia Sol'),
      ]),
    );

    await pumpPage(tester);
    await settle(tester);
    final search = find.byType(TextField);

    await tester.enterText(search, 'padaria');
    await tester.pump(const Duration(milliseconds: 299));
    // Ainda no debounce: nada mudou.
    expect(find.text('Mercado Bom Preço'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1));
    await settle(tester, frames: 3);
    expect(find.text('Padaria Central'), findsOneWidget);
    expect(find.text('Mercado Bom Preço'), findsNothing);
    expect(find.text('Mercearia Sol'), findsNothing);

    // CNPJ só com os dígitos acha o documento com máscara.
    await tester.enterText(search, '44555666');
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester, frames: 3);
    expect(find.text('Padaria Central'), findsOneWidget);
    expect(find.text('Mercearia Sol'), findsNothing);

    await tester.enterText(search, 'farmácia');
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester, frames: 3);
    expect(find.text('Nenhum pedido encontrado'), findsOneWidget);

    // Limpar também passa pelo debounce.
    await tester.tap(find.byTooltip('Limpar busca'));
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester, frames: 3);
    expect(find.text('Mercado Bom Preço'), findsOneWidget);
    expect(find.text('Padaria Central'), findsOneWidget);
    expect(find.text('Mercearia Sol'), findsOneWidget);

    // A busca é local: a API foi chamada só na abertura.
    verify(
      () => api.list(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    ).called(1);
  });

  testWidgets(
    'com busca ativa a próxima página só vem pelo botão, sem encadear',
    (tester) async {
      final firstPage = Completer<Paged<OrderDto>>();
      answerPage(1, () => firstPage.future);
      answerPage(
        2,
        () => pageOf(orderDtos(3, 4), current: 2, last: 2, total: 4),
      );

      await pumpPage(tester);
      await settle(tester, frames: 3);
      // Busca digitada antes de a primeira página chegar.
      await tester.enterText(find.byType(TextField), 'cliente 1');
      await tester.pump(const Duration(milliseconds: 300));
      firstPage.complete(pageOf(orderDtos(1, 2), last: 2, total: 4));
      await settle(tester);

      expect(find.text('Cliente 1 Ltda'), findsOneWidget);
      expect(find.text('Buscar em mais pedidos'), findsOneWidget);
      verifyNever(
        () => api.list(
          page: 2,
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      );

      await tester.tap(find.text('Buscar em mais pedidos'));
      await settle(tester);

      expect(find.text('Buscar em mais pedidos'), findsNothing);
      verify(
        () => api.list(
          page: 2,
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).called(1);
    },
  );

  testWidgets('admin vê o título "Pedidos" e o vendedor no card', (
    tester,
  ) async {
    answerPage(1, () => pageOf([orderDto(1)]));

    await pumpPage(tester, asAdmin: true);
    await settle(tester);

    expect(find.text('Pedidos'), findsOneWidget);
    expect(find.text('Meus pedidos'), findsNothing);
    expect(find.text('11.222.333/0001-01 · Bia Vendedora'), findsOneWidget);
    expect(find.text('AA'), findsOneWidget);
  });

  testWidgets('vendedor vê "Meus pedidos" e o card sem o nome do vendedor', (
    tester,
  ) async {
    answerPage(1, () => pageOf([orderDto(1)]));

    await pumpPage(tester);
    await settle(tester);

    expect(find.text('Meus pedidos'), findsOneWidget);
    expect(find.text('11.222.333/0001-01'), findsOneWidget);
    expect(find.textContaining('Bia Vendedora'), findsNothing);
  });

  testWidgets('tocar no card abre o detalhe do pedido', (tester) async {
    answerPage(1, () => pageOf(orderDtos(1, 2)));
    when(() => api.get('srv-1'))
        .thenAnswer((_) async => orderDto(1, items: const [coffee, sugar]));

    final router = await pumpOrdersApp(
      tester,
      db: db,
      ordersApi: api,
      catalogApi: catalog,
      now: now,
    );
    await settle(tester);

    await tester.tap(find.text('Cliente 1 Ltda'));
    await settle(tester);

    expect(router.state.uri.path, '/pedidos/local-1');
    expect(find.byType(OrderDetailPage), findsOneWidget);
    expect(find.text('Café Torrado 500g'), findsOneWidget);
    verify(() => api.get('srv-1')).called(1);
  });

  Future<void> refreshFailsWithCache(
    WidgetTester tester, {
    required Duration? latency,
  }) async {
    await tester.runAsync(() async {
      final seedApi = MockOrdersApi();
      when(
        () => seedApi.list(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) async => pageOf(orderDtos(1, 2)));
      await OrdersRepository(
        api: seedApi,
        db: db,
        newId: sequentialIds(),
      ).fetchPage(ownerUuid: seller.uuid, page: 1);
    });
    answerPage(1, () async {
      if (latency != null) await Future<void>.delayed(latency);
      throw _networkError;
    });

    await pumpPage(tester);
    await settle(tester);

    expect(find.text('Cliente 1 Ltda'), findsOneWidget);
    expect(find.text('Cliente 2 Ltda'), findsOneWidget);
    expect(find.text('Não foi possível carregar'), findsNothing);
    expect(
      find.text(
        'Não foi possível atualizar. Mostrando os pedidos salvos no '
        'aparelho.',
      ),
      findsOneWidget,
    );
  }

  testWidgets(
    'falha ao atualizar com pedidos salvos mostra a lista e avisa por snackbar',
    (tester) => refreshFailsWithCache(
      tester,
      latency: const Duration(milliseconds: 100),
    ),
  );

  testWidgets(
    'falha imediata ao atualizar (antes do banco responder) também avisa por '
    'snackbar',
    (tester) => refreshFailsWithCache(tester, latency: null),
  );

  testWidgets('puxar para atualizar busca a primeira página de novo', (
    tester,
  ) async {
    answerPage(1, () => pageOf(orderDtos(1, 2)));

    await pumpPage(tester);
    await settle(tester);

    await tester.fling(find.text('Cliente 1 Ltda'), const Offset(0, 400), 1000);
    await settle(tester, frames: 40);

    verify(
      () => api.list(
        page: 1,
        perPage: any(named: 'perPage'),
        status: any(named: 'status'),
      ),
    ).called(2);
  });
}
