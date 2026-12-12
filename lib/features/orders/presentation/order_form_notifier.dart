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
import 'order_detail_notifier.dart';
import 'order_form_state.dart';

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
    ref.listen(
      orderDetailProvider(id),
      (previous, next) =>
          _followOwnSync(previous?.value?.order, next.value?.order),
    );
    unawaited(_load(id));
    return OrderFormState(localId: id, phase: OrderFormPhase.loading);
  }

  /// O envio deste aparelho pode trocar a `version` com o formulário aberto.
  /// Manter a antiga daria um 409 contra a própria mudança.
  void _followOwnSync(Order? before, Order? now) {
    final version = now?.version;
    if (before == null || !before.isPending || version == null) return;
    if (version == before.version || state.baseVersion != before.version) {
      return;
    }
    state = state.copyWith(baseVersion: version);
  }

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

  void decrement(String productUuid) => _step(productUuid, -1);

  void _step(String productUuid, int delta) {
    final line = _line(productUuid);
    if (line != null) setQuantity(productUuid, line.quantity + delta);
  }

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

  void restoreLine(int index, OrderFormLine line) {
    if (!_isEditable || _line(line.productUuid) != null || !state.canAddMore) {
      return;
    }
    final lines = [...state.lines];
    lines.insert(index.clamp(0, lines.length), line);
    state = state.copyWith(lines: lines, dirty: true);
  }

  void setNotes(String notes) {
    if (!_isEditable || notes == state.notes) return;
    state = state.copyWith(
      notes: notes,
      dirty: true,
      serverErrors: _serverErrorsWithout(notes: true),
    );
  }

  Future<String?> submit() async {
    final current = state;
    if (current.phase != OrderFormPhase.ready) return null;
    if (!current.validation.isEmpty) {
      state = current.copyWith(showErrors: true, submitError: null);
      return null;
    }
    final user = ref.read(currentUserProvider);
    if (user == null) return null;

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
        savedId = await repository.createOrder(
          ownerUuid: user.uuid,
          input: input,
          seller: OrderSeller(uuid: user.uuid, name: user.name),
        );
      } else {
        await repository.updateOrder(
          ownerUuid: user.uuid,
          localId: id,
          input: input,
          baseVersion: state.baseVersion,
        );
        savedId = id;
      }
      if (ref.mounted) {
        state = state.copyWith(phase: OrderFormPhase.ready, dirty: false);
      }
      return savedId;
    } on OrderValidationException catch (error) {
      _failed(error, serverErrors: _fromServer(error, current.lines));
    } on OrderNotFoundException catch (error) {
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

  Future<void> reload() async {
    final id = localId;
    if (id == null) return;
    state = OrderFormState(localId: id, phase: OrderFormPhase.loading);
    await _load(id);
  }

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
          (detail.order.isEditable && !detail.order.itemsLoaded);
      if (needsItems) {
        await orders.fetchDetail(ownerUuid: owner, localId: id);
        detail = await read();
      }
      if (detail == null) throw OrderNotFoundException(id);
      final order = detail.order;
      if (!order.isEditable) {
        if (order.hasConflict) throw OrderConflictException(id);
        if (ref.mounted) {
          state = state.copyWith(phase: OrderFormPhase.notEditable);
        }
        return;
      }
      if (!order.itemsLoaded) {
        throw OrderNotEditableException(id, itemsMissing: true);
      }

      final conflict = order.hasConflict
          ? await orders.watchConflict(ownerUuid: owner, localId: id).first
          : null;
      final products = await catalog.productsByUuid(
        order.items.map((i) => i.productUuid),
      );
      final catalogLoaded = await catalog.hasProducts();
      final customer = await catalog.getCustomer(order.customer.uuid);
      // Um envio pode ter terminado durante as leituras acima.
      final latest = await read();
      if (!ref.mounted) return;
      if (latest?.order.version != order.version) {
        return await _load(id);
      }
      final lines = [
        for (final item in order.items)
          _lineFromItem(item, products[item.productUuid], catalogLoaded),
      ];
      state = OrderFormState(
        localId: id,
        phase: OrderFormPhase.ready,
        submitError: conflict?.validation,
        serverErrors: conflict == null
            ? const OrderFormErrors()
            : _fromServer(conflict.validation, lines),
        baseVersion: order.version,
        customer: order.customer,
        customerLocation: customer == null
            ? null
            : customerLocationOf(customer),
        notes: order.notes ?? '',
        lines: lines,
      );
      if (conflict != null) unawaited(_recheckProducts());
    } catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(phase: OrderFormPhase.loadError, loadError: error);
    }
  }

  Future<void> _recheckProducts() async {
    await _refreshCatalog(force: true);
    if (!ref.mounted) return;
    final catalog = ref.read(catalogRepositoryProvider);
    final products = await catalog.productsByUuid(
      state.lines.map((l) => l.productUuid),
    );
    final catalogLoaded = await catalog.hasProducts();
    if (!ref.mounted) return;
    state = state.copyWith(
      lines: [
        for (final line in state.lines)
          line.withAvailability(
            _isUnavailable(products[line.productUuid], catalogLoaded),
          ),
      ],
    );
  }

  static bool _isUnavailable(Product? product, bool catalogLoaded) =>
      product == null ? catalogLoaded : !product.active;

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
      unavailable: _isUnavailable(product, catalogLoaded),
    );
  }

  Future<void> _refreshCatalog({bool force = false}) async {
    try {
      final catalog = ref.read(catalogRepositoryProvider);
      await (force ? catalog.refresh() : catalog.refreshIfStale());
    } catch (_) {
      // Sem rede: segue com o cache.
    }
  }
}

final orderFormProvider = NotifierProvider.autoDispose
    .family<OrderFormNotifier, OrderFormState, String?>(OrderFormNotifier.new);
