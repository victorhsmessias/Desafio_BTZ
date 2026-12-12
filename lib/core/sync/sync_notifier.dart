import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/session_notifier.dart';
import '../../features/orders/data/order_sync_handler.dart';
import '../utils/clock.dart';
import 'connectivity.dart';
import 'sync_engine.dart';
import 'sync_pause.dart';
import 'sync_queue_dao.dart';

final syncEngineProvider = Provider<SyncEngine>(
  (ref) => SyncEngine(
    queue: ref.watch(syncQueueDaoProvider),
    handler: ref.watch(orderSyncHandlerProvider),
    currentUser: () => ref.read(syncPauseProvider)
        ? null
        : ref.read(currentUserProvider)?.uuid,
    pause: () => ref.read(syncPauseProvider.notifier).pause(),
    clock: ref.watch(clockProvider),
  ),
);

class SyncNotifier extends Notifier<bool> {
  Timer? _backoff;

  @override
  bool build() {
    ref.onDispose(() => _backoff?.cancel());
    ref.listen(currentUserProvider.select((u) => u?.uuid), (_, user) {
      _backoff?.cancel();
      if (user != null) request();
    });
    ref.listen(syncPauseProvider, (_, paused) {
      paused ? _backoff?.cancel() : request();
    });
    ref.listen(onlineProvider, (_, online) {
      if (online) unawaited(syncNow());
    });
    if (ref.read(currentUserProvider) != null) {
      Future.microtask(() {
        if (ref.mounted) request();
      });
    }
    return false;
  }

  void request() => unawaited(_run(ignoreBackoff: false));

  Future<void> syncNow() => _run(ignoreBackoff: true);

  Future<void> _run({required bool ignoreBackoff}) async {
    if (!ref.read(onlineProvider) ||
        ref.read(currentUserProvider) == null ||
        ref.read(syncPauseProvider)) {
      return;
    }
    final engine = ref.read(syncEngineProvider);
    state = true;
    SyncRunResult? result;
    try {
      result = await engine.run(ignoreBackoff: ignoreBackoff);
    } on Object {
      // Falha do banco: a fila continua lá para o próximo gatilho.
    }
    if (!ref.mounted) return;
    state = engine.isRunning;
    _schedule(result?.nextAttemptAt);
    if (result?.networkFailed ?? false) {
      ref.read(onlineProvider.notifier).recheck();
    }
  }

  void _schedule(DateTime? nextAttemptAt) {
    _backoff?.cancel();
    if (nextAttemptAt == null) return;
    final delay = nextAttemptAt.difference(ref.read(clockProvider)());
    _backoff = Timer(delay.isNegative ? Duration.zero : delay, request);
  }
}

final syncProvider = NotifierProvider<SyncNotifier, bool>(SyncNotifier.new);
