import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/session_notifier.dart';
import '../network/auth_events.dart';

class SyncPauseNotifier extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(currentUserProvider.select((u) => u?.uuid));
    final failures = ref.watch(authEventsProvider).stream.listen((failure) {
      if (failure == AuthFailure.invalidApiKey) pause();
    });
    ref.onDispose(failures.cancel);
    return false;
  }

  void pause() => state = true;
}

final syncPauseProvider = NotifierProvider<SyncPauseNotifier, bool>(
  SyncPauseNotifier.new,
);
