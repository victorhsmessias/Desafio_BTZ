import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AuthFailure { sessionExpired, invalidApiKey }

class AuthEvents {
  final _controller = StreamController<AuthFailure>.broadcast();

  Stream<AuthFailure> get stream => _controller.stream;

  void emit(AuthFailure failure) {
    if (!_controller.isClosed) _controller.add(failure);
  }

  Future<void> close() => _controller.close();
}

final authEventsProvider = Provider<AuthEvents>((ref) {
  final events = AuthEvents();
  ref.onDispose(events.close);
  return events;
});
