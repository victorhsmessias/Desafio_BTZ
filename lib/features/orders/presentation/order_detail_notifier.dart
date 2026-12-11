import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/session_notifier.dart';
import '../data/orders_repository.dart';
import '../domain/order_detail.dart';
import '../domain/order_failures.dart';

/// Detalhe do pedido lido do SQLite (`null` se não está no aparelho).
final orderDetailProvider = StreamProvider.autoDispose
    .family<OrderDetail?, String>((ref, localId) {
      final owner = ref.watch(currentUserProvider.select((u) => u?.uuid));
      if (owner == null) return Stream.value(null);
      return ref
          .watch(ordersRepositoryProvider)
          .watchOrder(ownerUuid: owner, localId: localId);
    }, retry: _noRetry);

/// Busca o pedido com os itens na API ao abrir o detalhe e grava no banco.
///
/// A tela não lê o resultado daqui (ela lê o banco): este estado só diz se a
/// busca está em andamento ou falhou (`OrderNotFoundException`,
/// `ApiException`).
class OrderDetailFetchNotifier extends AsyncNotifier<void> {
  OrderDetailFetchNotifier(this.localId);

  final String localId;

  @override
  Future<void> build() async {
    final owner = ref.watch(currentUserProvider.select((u) => u?.uuid));
    if (owner == null) return;
    await ref
        .read(ordersRepositoryProvider)
        .fetchDetail(ownerUuid: owner, localId: localId);
  }

  /// "Tentar de novo".
  void retry() => ref.invalidateSelf();
}

final orderDetailFetchProvider = AsyncNotifierProvider.autoDispose
    .family<OrderDetailFetchNotifier, void, String>(
      OrderDetailFetchNotifier.new,
      retry: _noRetry,
    );

/// `true` quando a busca na API falhou (sem ser 404) e o pedido já tem os
/// itens no aparelho: a tela mostra o que está salvo e só avisa.
///
/// Combina as duas fontes porque a rede pode falhar antes de o banco
/// responder; o aviso sai quando as duas condições se encontram.
final detailRefreshFailedProvider = Provider.autoDispose.family<bool, String>((
  ref,
  localId,
) {
  final fetch = ref.watch(orderDetailFetchProvider(localId));
  final cached = ref.watch(orderDetailProvider(localId)).value;
  return fetch.hasError &&
      !fetch.isLoading &&
      fetch.error is! OrderNotFoundException &&
      cached != null &&
      cached.order.itemsLoaded;
});

/// Sem retry automático do Riverpod: a falha aparece na tela, com "Tentar de
/// novo", e um 404 não vira uma sequência de chamadas.
Duration? _noRetry(int retryCount, Object error) => null;
