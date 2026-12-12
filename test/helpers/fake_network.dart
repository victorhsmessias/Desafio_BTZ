import 'dart:async';

import 'package:pedidos_em_campo/core/sync/connectivity.dart';

class FakeNetwork implements NetworkMonitor {
  FakeNetwork({this.up = true});

  bool up;
  final _changes = StreamController<bool>.broadcast(sync: true);

  void change({required bool up}) {
    this.up = up;
    _changes.add(up);
  }

  @override
  Future<bool> hasNetwork() async => up;

  @override
  Stream<bool> get changes => _changes.stream;
}
