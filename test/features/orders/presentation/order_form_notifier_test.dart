import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/sync/sync_status.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';
import 'package:pedidos_em_campo/features/catalog/data/catalog_repository.dart';
import 'package:pedidos_em_campo/features/catalog/domain/customer.dart';
import 'package:pedidos_em_campo/features/catalog/domain/product.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_detail.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_failures.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_input.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_form_notifier.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_form_state.dart';

import '../../../helpers/order_fixtures.dart';
import '../../../helpers/orders_test_app.dart' show seller;

class _MockOrdersRepository extends Mock implements OrdersRepository {}

class _MockCatalogRepository extends Mock implements CatalogRepository {}

const _customer = Customer(
  uuid: 'cust-1',
  name: 'Mercearia Dona Rosa Ltda',
  document: '67.890.123/0001-55',
  city: 'Cambé',
  state: 'PR',
);

const _coffee = Product(
  uuid: 'prod-1',
  sku: 'CAFE-500',
  name: 'Café Torrado 500g',
  unit: ProductUnit.un,
  priceCents: 1890,
  active: true,
);

const _beans = Product(
  uuid: 'prod-3',
  sku: 'FEIJ-1KG',
  name: 'Feijão Carioca 1kg',
  unit: ProductUnit.un,
  priceCents: 849,
  active: true,
);

const _inactive = Product(
  uuid: 'prod-9',
  sku: 'OLD-1',
  name: 'Produto Antigo',
  unit: ProductUnit.box,
  priceCents: 1000,
  active: false,
);

Product _product(int n) => Product(
  uuid: 'p-$n',
  sku: 'SKU-$n',
  name: 'Produto $n',
  unit: ProductUnit.un,
  priceCents: 100,
  active: true,
);

OrderDetail _detail({
  OrderStatus status = OrderStatus.draft,
  bool itemsLoaded = true,
  int version = 1,
  SyncStatus syncStatus = SyncStatus.synced,
}) => OrderDetail(
  order: Order(
    localId: 'local-1',
    serverUuid: 'srv-1',
    ownerUserUuid: seller.uuid,
    status: status,
    customer: const OrderCustomer(
      uuid: 'cust-1',
      name: 'Mercearia Dona Rosa Ltda',
      document: '67.890.123/0001-55',
    ),
    notes: 'Entregar cedo',
    totalCents: 27072,
    version: version,
    syncStatus: syncStatus,
    createdAt: fixtureBase,
    updatedAt: fixtureBase,
    itemsLoaded: itemsLoaded,
    items: itemsLoaded ? const [coffee, sugar] : const [],
  ),
);

void main() {
  late _MockOrdersRepository orders;
  late _MockCatalogRepository catalog;
  late ProviderContainer container;

  setUpAll(() {
    registerFallbackValue(
      const OrderInput(
        customer: OrderCustomer(uuid: 'x', name: 'x'),
        items: [],
      ),
    );
  });

  setUp(() {
    orders = _MockOrdersRepository();
    catalog = _MockCatalogRepository();
    when(() => catalog.refreshIfStale()).thenAnswer((_) async {});
    when(() => catalog.hasProducts()).thenAnswer((_) async => true);
    when(() => catalog.getCustomer(any())).thenAnswer((_) async => _customer);
    container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(seller),
        ordersRepositoryProvider.overrideWithValue(orders),
        catalogRepositoryProvider.overrideWithValue(catalog),
      ],
    );
    addTearDown(container.dispose);
  });

  OrderFormNotifier open([String? localId]) {
    container.listen(orderFormProvider(localId), (_, _) {});
    return container.read(orderFormProvider(localId).notifier);
  }

  OrderFormState read([String? localId]) =>
      container.read(orderFormProvider(localId));

  void stubEdit(OrderDetail? detail, {Map<String, Product>? products}) {
    when(
      () => orders.watchOrder(
        ownerUuid: any(named: 'ownerUuid'),
        localId: any(named: 'localId'),
      ),
    ).thenAnswer((_) => Stream.value(detail));
    when(() => catalog.productsByUuid(any())).thenAnswer(
      (_) async =>
          products ??
          {
            coffee.productUuid: const Product(
              uuid: 'prod-1',
              sku: 'CAFE-500',
              name: 'Café Torrado 500g',
              unit: ProductUnit.un,
              priceCents: 1990,
              active: true,
            ),
            sugar.productUuid: const Product(
              uuid: 'prod-2',
              sku: 'ACUC-1KG',
              name: 'Açúcar Refinado 1kg',
              unit: ProductUnit.un,
              priceCents: 549,
              active: true,
            ),
          },
    );
  }

  OrderFormNotifier filled() {
    final form = open()
      ..selectCustomer(_customer)
      ..addProduct(_coffee);
    form.increment(_coffee.uuid);
    return form;
  }

  group('novo pedido', () {
    test('começa pronto, vazio e com total zero', () {
      open();
      final state = read();
      expect(state.phase, OrderFormPhase.ready);
      expect(state.isEditing, isFalse);
      expect(state.lines, isEmpty);
      expect(state.totalCents, 0);
      expect(state.dirty, isFalse);
      verify(() => catalog.refreshIfStale()).called(1);
    });

    test('total e unidades em centavos inteiros', () {
      final form = open()
        ..addProduct(_coffee)
        ..addProduct(_beans);
      form.setQuantity(_coffee.uuid, 6);
      form.setQuantity(_beans.uuid, 10);

      final state = read();
      expect(state.totalCents, 19830);
      expect(state.unitCount, 16);
      expect(state.dirty, isTrue);
    });

    test('adicionar um produto que já está no pedido soma 1', () {
      open()
        ..addProduct(_coffee)
        ..addProduct(_coffee);
      expect(read().lines.single.quantity, 2);
    });

    test('produto inativo não entra no pedido', () {
      final added = open().addProduct(_inactive);
      expect(added, isFalse);
      expect(read().lines, isEmpty);
    });

    test('no máximo 100 itens', () {
      final form = open();
      for (var i = 1; i <= 100; i++) {
        expect(form.addProduct(_product(i)), isTrue);
      }
      expect(read().canAddMore, isFalse);
      expect(form.addProduct(_product(101)), isFalse);
      expect(read().lines, hasLength(100));
      expect(form.addProduct(_product(1)), isTrue);
    });

    test('quantidade fica entre 1 e 9999', () {
      final form = open()..addProduct(_coffee);
      form.setQuantity(_coffee.uuid, 0);
      expect(read().lines.single.quantity, 1);
      form.decrement(_coffee.uuid);
      expect(read().lines.single.quantity, 1);
      form.setQuantity(_coffee.uuid, 12000);
      expect(read().lines.single.quantity, 9999);
      form.increment(_coffee.uuid);
      expect(read().lines.single.quantity, 9999);
    });

    test('remover e desfazer devolve o item na mesma posição', () {
      final form = open()
        ..addProduct(_coffee)
        ..addProduct(_beans);
      final removed = form.removeLine(_coffee.uuid)!;
      expect(read().lines.map((l) => l.productUuid), [_beans.uuid]);

      form.restoreLine(removed.$1, removed.$2);
      expect(read().lines.map((l) => l.productUuid), [
        _coffee.uuid,
        _beans.uuid,
      ]);
    });
  });

  group('validação', () {
    test('sem cliente e sem itens não salva e mostra os erros', () async {
      final form = open();
      expect(read().visibleErrors.isEmpty, isTrue);

      expect(await form.submit(), isNull);

      final errors = read().visibleErrors;
      expect(errors.customer, OrderFormState.customerRequired);
      expect(errors.items, OrderFormState.itemsRequired);
      verifyNever(
        () => orders.createOrder(
          ownerUuid: any(named: 'ownerUuid'),
          input: any(named: 'input'),
          seller: any(named: 'seller'),
        ),
      );
    });

    test('observação acima de 1000 caracteres é recusada', () async {
      final form = filled()..setNotes('a' * 1001);

      expect(await form.submit(), isNull);
      expect(read().visibleErrors.notes, OrderFormState.notesTooLong);

      form.setNotes('a' * 1000);
      expect(read().validation.isEmpty, isTrue);
    });
  });

  group('salvar', () {
    test('cria pelo repositório com a observação normalizada', () async {
      when(
        () => orders.createOrder(
          ownerUuid: any(named: 'ownerUuid'),
          input: any(named: 'input'),
          seller: any(named: 'seller'),
        ),
      ).thenAnswer((_) async => 'local-9');
      final form = filled()..setNotes('  Entregar pela manhã  ');

      expect(await form.submit(), 'local-9');

      final input =
          verify(
                () => orders.createOrder(
                  ownerUuid: seller.uuid,
                  input: captureAny(named: 'input'),
                  seller: const OrderSeller(
                    uuid: 'seller-1',
                    name: 'Bia Vendedora',
                  ),
                ),
              ).captured.single
              as OrderInput;
      expect(input.customer.uuid, _customer.uuid);
      expect(input.notes, 'Entregar pela manhã');
      expect(input.items.single.productUuid, _coffee.uuid);
      expect(input.items.single.quantity, 2);
      expect(input.totalCents, 3780);
      expect(read().dirty, isFalse);
      expect(read().phase, OrderFormPhase.ready);
    });

    test('observação só com espaços vai como null', () async {
      when(
        () => orders.createOrder(
          ownerUuid: any(named: 'ownerUuid'),
          input: any(named: 'input'),
          seller: any(named: 'seller'),
        ),
      ).thenAnswer((_) async => 'local-9');
      final form = filled()..setNotes('   ');

      await form.submit();

      final input =
          verify(
                () => orders.createOrder(
                  ownerUuid: any(named: 'ownerUuid'),
                  input: captureAny(named: 'input'),
                  seller: any(named: 'seller'),
                ),
              ).captured.single
              as OrderInput;
      expect(input.notes, isNull);
    });

    test('422 mostra o erro no item certo e some ao mexer nele', () async {
      when(
        () => orders.createOrder(
          ownerUuid: any(named: 'ownerUuid'),
          input: any(named: 'input'),
          seller: any(named: 'seller'),
        ),
      ).thenThrow(
        const OrderValidationException(
          customer: ['Cliente inválido.'],
          items: {
            1: ['O produto foi excluído.'],
          },
        ),
      );
      final form = filled()..addProduct(_beans);

      expect(await form.submit(), isNull);

      var state = read();
      expect(state.phase, OrderFormPhase.ready);
      expect(state.submitError, isA<OrderValidationException>());
      expect(state.visibleErrors.customer, 'Cliente inválido.');
      expect(state.visibleErrors.lines, {
        _beans.uuid: 'O produto foi excluído.',
      });

      form.increment(_beans.uuid);
      state = read();
      expect(state.visibleErrors.lines, isEmpty);
    });

    test('falha ao gravar no aparelho mantém o que foi preenchido', () async {
      when(
        () => orders.createOrder(
          ownerUuid: any(named: 'ownerUuid'),
          input: any(named: 'input'),
          seller: any(named: 'seller'),
        ),
      ).thenThrow(Exception('sem rede'));
      final form = filled();

      expect(await form.submit(), isNull);

      final state = read();
      expect(state.phase, OrderFormPhase.ready);
      expect(state.submitError, isNotNull);
      expect(state.lines.single.quantity, 2);
      expect(state.customer?.uuid, _customer.uuid);
      expect(state.dirty, isTrue);
    });
  });

  group('editar', () {
    test(
      'preenche com o pedido em cache e o preço atual do catálogo',
      () async {
        stubEdit(_detail());
        open('local-1');
        expect(read('local-1').phase, OrderFormPhase.loading);

        await pumpEventQueue();

        final state = read('local-1');
        expect(state.phase, OrderFormPhase.ready);
        expect(state.customer?.name, 'Mercearia Dona Rosa Ltda');
        expect(state.customerLocation, 'Cambé, PR');
        expect(state.notes, 'Entregar cedo');
        expect(state.lines.map((l) => (l.productUuid, l.quantity)), [
          ('prod-1', 12),
          ('prod-2', 8),
        ]);
        expect(state.lines.first.unitPriceCents, 1990);
        expect(state.lines.first.sku, 'CAFE-500');
        expect(state.totalCents, 23880 + 4392);
        expect(state.dirty, isFalse);
      },
    );

    test('produto inativo no catálogo bloqueia o item', () async {
      stubEdit(_detail(), products: {'prod-1': _coffee});
      final form = open('local-1');
      await pumpEventQueue();

      expect(read('local-1').validation.lines, {
        'prod-2': OrderFormState.productUnavailable,
      });
      expect(await form.submit(), isNull);
      verifyNever(
        () => orders.updateOrder(
          ownerUuid: any(named: 'ownerUuid'),
          localId: any(named: 'localId'),
          input: any(named: 'input'),
          baseVersion: any(named: 'baseVersion'),
        ),
      );

      form.removeLine('prod-2');
      expect(read('local-1').validation.isEmpty, isTrue);
    });

    test('pedido que não é rascunho não abre para edição', () async {
      stubEdit(_detail(status: OrderStatus.sent));
      open('local-1');
      await pumpEventQueue();

      expect(read('local-1').phase, OrderFormPhase.notEditable);
    });

    test('sem os itens em cache, baixa o detalhe antes', () async {
      var fetched = false;
      when(
        () => orders.watchOrder(
          ownerUuid: any(named: 'ownerUuid'),
          localId: any(named: 'localId'),
        ),
      ).thenAnswer((_) => Stream.value(_detail(itemsLoaded: fetched)));
      when(
        () => orders.fetchDetail(
          ownerUuid: any(named: 'ownerUuid'),
          localId: any(named: 'localId'),
        ),
      ).thenAnswer((_) async => fetched = true);
      stubEditProducts(catalog);

      open('local-1');
      await pumpEventQueue();

      verify(
        () => orders.fetchDetail(ownerUuid: seller.uuid, localId: 'local-1'),
      ).called(1);
      expect(read('local-1').phase, OrderFormPhase.ready);
      expect(read('local-1').lines, hasLength(2));
    });

    test('falha ao baixar os itens mostra o erro de carga', () async {
      when(
        () => orders.watchOrder(
          ownerUuid: any(named: 'ownerUuid'),
          localId: any(named: 'localId'),
        ),
      ).thenAnswer((_) => Stream.value(_detail(itemsLoaded: false)));
      when(
        () => orders.fetchDetail(
          ownerUuid: any(named: 'ownerUuid'),
          localId: any(named: 'localId'),
        ),
      ).thenThrow(Exception('sem rede'));

      open('local-1');
      await pumpEventQueue();

      expect(read('local-1').phase, OrderFormPhase.loadError);
      expect(read('local-1').loadError, isNotNull);
    });

    test('salvar edita pelo repositório e devolve o mesmo local_id', () async {
      stubEdit(_detail());
      when(
        () => orders.updateOrder(
          ownerUuid: any(named: 'ownerUuid'),
          localId: any(named: 'localId'),
          input: any(named: 'input'),
          baseVersion: any(named: 'baseVersion'),
        ),
      ).thenAnswer((_) async {});
      final form = open('local-1');
      await pumpEventQueue();
      form.increment('prod-1');

      expect(await form.submit(), 'local-1');
      verify(
        () => orders.updateOrder(
          ownerUuid: seller.uuid,
          localId: 'local-1',
          input: any(named: 'input'),
          baseVersion: any(named: 'baseVersion'),
        ),
      ).called(1);
    });

    test('salvar manda a version de quando a edição abriu, mesmo que o cache '
        'mude depois', () async {
      stubEdit(_detail());
      when(
        () => orders.updateOrder(
          ownerUuid: any(named: 'ownerUuid'),
          localId: any(named: 'localId'),
          input: any(named: 'input'),
          baseVersion: any(named: 'baseVersion'),
        ),
      ).thenAnswer((_) async {});
      final form = open('local-1');
      await pumpEventQueue();
      expect(read('local-1').baseVersion, 1);
      form.increment('prod-1');

      await form.submit();

      verify(
        () => orders.updateOrder(
          ownerUuid: seller.uuid,
          localId: 'local-1',
          input: any(named: 'input'),
          baseVersion: 1,
        ),
      ).called(1);
    });

    for (final (name, before, expected) in [
      (
        'envio do próprio aparelho: passa a partir da versão nova',
        SyncStatus.pending,
        2,
      ),
      (
        'mudança de outro lugar: mantém a versão que o vendedor viu',
        SyncStatus.synced,
        1,
      ),
    ]) {
      test('a version muda com o formulário aberto · $name', () async {
        stubEdit(_detail());
        final changes = StreamController<OrderDetail?>.broadcast();
        addTearDown(changes.close);
        when(
          () => orders.watchOrder(
            ownerUuid: any(named: 'ownerUuid'),
            localId: any(named: 'localId'),
          ),
        ).thenAnswer((_) async* {
          yield _detail(syncStatus: before);
          yield* changes.stream;
        });
        final form = open('local-1');
        await pumpEventQueue();
        form.increment('prod-1');

        changes.add(_detail(version: 2));
        await pumpEventQueue();

        expect(read('local-1').baseVersion, expected);
        expect(read('local-1').lines.first.quantity, 13);
      });
    }

    test('envio que termina enquanto o formulário abre: usa a versão '
        'nova', () async {
      stubEdit(_detail());
      var current = _detail(syncStatus: SyncStatus.pending);
      when(
        () => orders.watchOrder(
          ownerUuid: any(named: 'ownerUuid'),
          localId: any(named: 'localId'),
        ),
      ).thenAnswer((_) => Stream.value(current));
      when(() => catalog.productsByUuid(any())).thenAnswer((_) async {
        current = _detail(version: 2);
        return {'prod-1': _coffee, 'prod-2': _beans};
      });

      open('local-1');
      await pumpEventQueue();

      expect(read('local-1').phase, OrderFormPhase.ready);
      expect(read('local-1').baseVersion, 2);
    });

    test('pedido que saiu do aparelho fecha a edição ao salvar', () async {
      stubEdit(_detail());
      when(
        () => orders.updateOrder(
          ownerUuid: any(named: 'ownerUuid'),
          localId: any(named: 'localId'),
          input: any(named: 'input'),
          baseVersion: any(named: 'baseVersion'),
        ),
      ).thenThrow(const OrderNotFoundException('local-1'));
      final form = open('local-1');
      await pumpEventQueue();
      form.increment('prod-1');

      await form.submit();

      expect(read('local-1').phase, OrderFormPhase.loadError);
      expect(read('local-1').loadError, isA<OrderNotFoundException>());
    });

    test('observação conta emojis como um caractere, como o servidor', () {
      final form = filled()..setNotes('😀' * 1000);
      expect(read().validation.notes, isNull);
      form.setNotes('😀' * 1001);
      expect(read().validation.notes, OrderFormState.notesTooLong);
    });

    test('pedido enviado com o formulário aberto fecha a edição', () async {
      stubEdit(_detail());
      when(
        () => orders.updateOrder(
          ownerUuid: any(named: 'ownerUuid'),
          localId: any(named: 'localId'),
          input: any(named: 'input'),
          baseVersion: any(named: 'baseVersion'),
        ),
      ).thenThrow(const OrderNotEditableException('local-1'));
      final form = open('local-1');
      await pumpEventQueue();
      form.increment('prod-1');

      await form.submit();

      expect(read('local-1').phase, OrderFormPhase.notEditable);
    });
  });
}

void stubEditProducts(CatalogRepository catalog) {
  when(() => catalog.productsByUuid(any()))
      .thenAnswer((_) async => {'prod-1': _coffee, 'prod-2': _beans});
}
