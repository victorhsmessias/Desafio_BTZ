import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/session_notifier.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/domain/customer.dart';
import '../../catalog/domain/product.dart';
import '../data/orders_repository.dart';
import '../domain/order.dart';
import '../domain/order_detail.dart';
import '../domain/order_failures.dart';
import '../domain/order_item.dart';
import 'order_form_state.dart';

/// Formulário de pedido: novo (`localId == null`) ou edição de um rascunho.
///
/// Lê o pedido e o catálogo do SQLite e salva pelo `OrdersRepository`; não
/// sabe se a gravação vai à API (fase 4) ou à fila (fase 5).
class OrderFormNotifier extends Notifier<OrderFormState> {
  OrderFormNotifier(this.localId);

  final String? localId;

  @override
  OrderFormState build() {
    unawaited(_refreshCatalog());
    final id = localId;
    if (id == null) {
      return const OrderFormState(localId: null, phase: OrderFormPhase.ready);
    }
    unawaited(_load(id));
    return OrderFormState(localId: id, phase: OrderFormPhase.loading);
  }

  // ---------------------------------------------------------------------------
  // Cliente

  void selectCustomer(Customer customer) {
    if (!_isEditable) return;
    state = state.copyWith(
      customer: OrderCustomer(
        uuid: customer.uuid,
        name: customer.name,
        document: customer.document,
      ),
      customerLocation: customerLocationOf(customer),
      dirty: true,
      serverErrors: _serverErrorsWithout(customer: true),
    );
  }

  // ---------------------------------------------------------------------------
  // Itens

  /// Adiciona [product] com quantidade 1, ou soma 1 se ele já está no pedido.
  ///
  /// Devolve `false` sem mudar nada se o produto está inativo ou se o pedido
  /// já tem o máximo de itens.
  bool addProduct(Product product) {
    if (!_isEditable || !product.active) return false;
    final lines = state.lines;
    final index = lines.indexWhere((l) => l.productUuid == product.uuid);
    if (index >= 0) {
      setQuantity(product.uuid, lines[index].quantity + 1);
      return true;
    }
    if (!state.canAddMore) return false;
    state = state.copyWith(
      lines: [...lines, OrderFormLine.fromProduct(product)],
      dirty: true,
    );
    return true;
  }

  /// Troca a quantidade, limitada a 1..9999.
  void setQuantity(String productUuid, int quantity) {
    if (!_isEditable) return;
    final clamped = quantity.clamp(
      OrderItem.minQuantity,
      OrderItem.maxQuantity,
    );
    final lines = state.lines;
    final index = lines.indexWhere((l) => l.productUuid == productUuid);
    if (index < 0 || lines[index].quantity == clamped) return;
    state = state.copyWith(
      lines: [
        for (var i = 0; i < lines.length; i++)
          i == index ? lines[i].withQuantity(clamped) : lines[i],
      ],
      dirty: true,
      serverErrors: _serverErrorsWithout(line: productUuid),
    );
  }

  void increment(String productUuid) => _step(productUuid, 1);

  /// Tira 1, sem passar de 1 (para remover, use [removeLine]).
  void decrement(String productUuid) => _step(productUuid, -1);

  void _step(String productUuid, int delta) {
    final line = _line(productUuid);
    if (line != null) setQuantity(productUuid, line.quantity + delta);
  }

  /// Remove o item e devolve a posição e o item, para "Desfazer".
  (int, OrderFormLine)? removeLine(String productUuid) {
    if (!_isEditable) return null;
    final lines = state.lines;
    final index = lines.indexWhere((l) => l.productUuid == productUuid);
    if (index < 0) return null;
    final removed = lines[index];
    state = state.copyWith(
      lines: [...lines]..removeAt(index),
      dirty: true,
      serverErrors: _serverErrorsWithout(line: productUuid),
    );
    return (index, removed);
  }

  /// Desfaz o [removeLine].
  void restoreLine(int index, OrderFormLine line) {
    if (!_isEditable || _line(line.productUuid) != null || !state.canAddMore) {
      return;
    }
    final lines = [...state.lines];
    lines.insert(index.clamp(0, lines.length), line);
    state = state.copyWith(lines: lines, dirty: true);
  }

  // ---------------------------------------------------------------------------
  // Observação

  void setNotes(String notes) {
    if (!_isEditable || notes == state.notes) return;
    state = state.copyWith(
      notes: notes,
      dirty: true,
      serverErrors: _serverErrorsWithout(notes: true),
    );
  }

  // ---------------------------------------------------------------------------
  // Salvar

  /// Valida e salva. Devolve o `localId` do pedido salvo, ou `null` com os
  /// erros no estado ([OrderFormState.visibleErrors] e `submitError`).
  Future<String?> submit() async {
    final current = state;
    if (current.phase != OrderFormPhase.ready) return null;
    if (!current.validation.isEmpty) {
      state = current.copyWith(showErrors: true, submitError: null);
      return null;
    }
    final owner = ref.read(currentUserProvider)?.uuid;
    if (owner == null) return null;

    state = current.copyWith(
      phase: OrderFormPhase.saving,
      showErrors: true,
      submitError: null,
      serverErrors: const OrderFormErrors(),
    );
    final repository = ref.read(ordersRepositoryProvider);
    final input = current.toInput();
    try {
      final id = localId;
      final String savedId;
      if (id == null) {
        savedId = await repository.createOrder(ownerUuid: owner, input: input);
      } else {
        await repository.updateOrder(
          ownerUuid: owner,
          localId: id,
          input: input,
          baseVersion: current.baseVersion,
        );
        savedId = id;
      }
      if (ref.mounted) {
        state = state.copyWith(phase: OrderFormPhase.ready, dirty: false);
      }
      return savedId;
    } on OrderValidationException catch (error) {
      _failed(error, serverErrors: _fromServer(error, current.lines));
    } on OrderConflictException catch (error) {
      _failed(
        error,
        phase: error.kind == OrderConflictKind.statusNotAllowed
            ? OrderFormPhase.notEditable
            : OrderFormPhase.ready,
      );
    } on OrderNotFoundException catch (error) {
      // Excluído no servidor: o pedido já saiu do aparelho.
      if (ref.mounted) {
        state = state.copyWith(
          phase: OrderFormPhase.loadError,
          loadError: error,
        );
      }
    } on OrderNotEditableException catch (error) {
      _failed(
        error,
        phase: error.itemsMissing
            ? OrderFormPhase.ready
            : OrderFormPhase.notEditable,
      );
    } catch (error) {
      _failed(error);
    }
    return null;
  }

  /// Lê de novo o pedido do aparelho (depois de um 409 ou de falha ao abrir),
  /// descartando as alterações do formulário.
  Future<void> reload() async {
    final id = localId;
    if (id == null) return;
    state = OrderFormState(localId: id, phase: OrderFormPhase.loading);
    await _load(id);
  }

  // ---------------------------------------------------------------------------

  bool get _isEditable => state.phase == OrderFormPhase.ready;

  OrderFormLine? _line(String productUuid) {
    for (final line in state.lines) {
      if (line.productUuid == productUuid) return line;
    }
    return null;
  }

  void _failed(
    Object error, {
    OrderFormPhase phase = OrderFormPhase.ready,
    OrderFormErrors? serverErrors,
  }) {
    if (!ref.mounted) return;
    state = state.copyWith(
      phase: phase,
      submitError: error,
      serverErrors: serverErrors,
    );
  }

  /// Erros do 422 por campo; os dos itens vêm pelo índice da lista enviada.
  static OrderFormErrors _fromServer(
    OrderValidationException error,
    List<OrderFormLine> sent,
  ) {
    return OrderFormErrors(
      customer: error.customer.firstOrNull,
      notes: error.notes.firstOrNull,
      lines: {
        for (final entry in error.items.entries)
          if (entry.key >= 0 &&
              entry.key < sent.length &&
              entry.value.isNotEmpty)
            sent[entry.key].productUuid: entry.value.first,
      },
    );
  }

  OrderFormErrors _serverErrorsWithout({
    bool customer = false,
    bool notes = false,
    String? line,
  }) {
    final current = state.serverErrors;
    if (current.isEmpty) return current;
    return OrderFormErrors(
      customer: customer ? null : current.customer,
      items: current.items,
      lines: {...current.lines}..remove(line),
      notes: notes ? null : current.notes,
    );
  }

  Future<void> _load(String id) async {
    final owner = ref.read(currentUserProvider)?.uuid;
    if (owner == null) return;
    final orders = ref.read(ordersRepositoryProvider);
    final catalog = ref.read(catalogRepositoryProvider);
    try {
      Future<OrderDetail?> read() =>
          orders.watchOrder(ownerUuid: owner, localId: id).first;

      var detail = await read();
      final needsItems =
          detail == null ||
          (detail.order.status.isEditable && !detail.order.itemsLoaded);
      if (needsItems) {
        await orders.fetchDetail(ownerUuid: owner, localId: id);
        detail = await read();
      }
      if (detail == null) throw OrderNotFoundException(id);
      final order = detail.order;
      if (!order.status.isEditable) {
        if (ref.mounted) {
          state = state.copyWith(phase: OrderFormPhase.notEditable);
        }
        return;
      }
      if (!order.itemsLoaded) {
        throw OrderNotEditableException(id, itemsMissing: true);
      }

      final products = await catalog.productsByUuid(
        order.items.map((i) => i.productUuid),
      );
      final catalogLoaded = await catalog.hasProducts();
      final customer = await catalog.getCustomer(order.customer.uuid);
      if (!ref.mounted) return;
      state = OrderFormState(
        localId: id,
        phase: OrderFormPhase.ready,
        baseVersion: order.version,
        customer: order.customer,
        customerLocation: customer == null
            ? null
            : customerLocationOf(customer),
        notes: order.notes ?? '',
        lines: [
          for (final item in order.items)
            _lineFromItem(item, products[item.productUuid], catalogLoaded),
        ],
      );
    } catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(phase: OrderFormPhase.loadError, loadError: error);
    }
  }

  /// Item do pedido em cache → item do formulário, com o preço atual do
  /// catálogo (o `PUT` recalcula) ou o gravado, se o produto não está lá.
  ///
  /// Produto fora do cache só conta como excluído se o catálogo já foi
  /// baixado; sem catálogo, quem decide é o servidor (422).
  static OrderFormLine _lineFromItem(
    OrderItem item,
    Product? product,
    bool catalogLoaded,
  ) {
    return OrderFormLine(
      productUuid: item.productUuid,
      name: product?.name ?? item.productName,
      sku: product?.sku,
      unit: product?.unit,
      unitPriceCents: product?.priceCents ?? item.unitPriceCents,
      quantity: item.quantity,
      unavailable: product == null ? catalogLoaded : !product.active,
    );
  }

  /// Atualiza o catálogo se estiver velho. Falha não bloqueia o formulário:
  /// os seletores mostram o que houver em cache.
  Future<void> _refreshCatalog() async {
    try {
      await ref.read(catalogRepositoryProvider).refreshIfStale();
    } catch (_) {
      // Sem rede: segue com o cache.
    }
  }
}

final orderFormProvider = NotifierProvider.autoDispose
    .family<OrderFormNotifier, OrderFormState, String?>(OrderFormNotifier.new);
