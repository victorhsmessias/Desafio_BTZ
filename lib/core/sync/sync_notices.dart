import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

class SyncNotices {
  final _controller = StreamController<String>.broadcast();

  Stream<String> get stream => _controller.stream;

  void add(String message) {
    if (!_controller.isClosed) _controller.add(message);
  }

  Future<void> close() => _controller.close();
}

final syncNoticesProvider = Provider<SyncNotices>((ref) {
  final notices = SyncNotices();
  ref.onDispose(notices.close);
  return notices;
});
