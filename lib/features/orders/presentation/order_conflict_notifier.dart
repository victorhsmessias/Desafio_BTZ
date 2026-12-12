import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/session_notifier.dart';
import '../data/orders_repository.dart';
import '../domain/order.dart';
import '../domain/order_conflict.dart';

final orderConflictProvider = StreamProvider.autoDispose
    .family<OrderConflict?, String>((ref, localId) {
      final owner = ref.watch(currentUserProvider.select((u) => u?.uuid));
      if (owner == null) return Stream.value(null);
      return ref
          .watch(ordersRepositoryProvider)
          .watchConflict(ownerUuid: owner, localId: localId);
    }, retry: (_, _) => null);

final conflictIdsProvider = StreamProvider.autoDispose<List<String>>((ref) {
  final owner = ref.watch(currentUserProvider.select((u) => u?.uuid));
  if (owner == null) return Stream.value(const []);
  return ref.watch(ordersRepositoryProvider).watchConflictIds(owner);
});

enum ConflictAction { keepMine, useServer, saveAsDraft }

@immutable
class ConflictActionState {
  const ConflictActionState({this.running, this.resolved = false, this.error});

  final ConflictAction? running;
  final bool resolved;
  final Object? error;

  bool get isBusy => running != null;
}

class ConflictActionsNotifier extends Notifier<ConflictActionState> {
  ConflictActionsNotifier(this.localId);

  final String localId;

  @override
  ConflictActionState build() => const ConflictActionState();

  Future<bool> keepMine() async =>
      await _run(ConflictAction.keepMine, (repository, owner, _) async {
        await repository.keepMine(ownerUuid: owner, localId: localId);
        return true;
      }) ??
      false;

  Future<bool> useServer() async =>
      await _run(ConflictAction.useServer, (repository, owner, _) async {
        await repository.useServerVersion(ownerUuid: owner, localId: localId);
        return true;
      }) ??
      false;

  Future<String?> saveAsDraft() => _run(
    ConflictAction.saveAsDraft,
    (repository, owner, seller) => repository.saveAsNewDraft(
      ownerUuid: owner,
      localId: localId,
      seller: seller,
    ),
  );

  Future<T?> _run<T>(
    ConflictAction action,
    Future<T> Function(
      OrdersRepository repository,
      String owner,
      OrderSeller seller,
    )
    call,
  ) async {
    if (state.isBusy || state.resolved) return null;
    final user = ref.read(currentUserProvider);
    if (user == null) return null;
    state = ConflictActionState(running: action);
    try {
      final result = await call(
        ref.read(ordersRepositoryProvider),
        user.uuid,
        OrderSeller(uuid: user.uuid, name: user.name),
      );
      if (ref.mounted) state = const ConflictActionState(resolved: true);
      return result;
    } on Object catch (error) {
      if (ref.mounted) state = ConflictActionState(error: error);
      return null;
    }
  }
}

final conflictActionsProvider = NotifierProvider.autoDispose
    .family<ConflictActionsNotifier, ConflictActionState, String>(
      ConflictActionsNotifier.new,
    );
