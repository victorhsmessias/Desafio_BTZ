import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/data/auth_api.dart';
import '../../features/auth/presentation/session_notifier.dart';
import '../network/api_exception.dart';

abstract interface class NetworkMonitor {
  Future<bool> hasNetwork();

  Stream<bool> get changes;
}

class ConnectivityPlusMonitor implements NetworkMonitor {
  ConnectivityPlusMonitor([Connectivity? connectivity])
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  @override
  Future<bool> hasNetwork() async =>
      _isUp(await _connectivity.checkConnectivity());

  @override
  Stream<bool> get changes => _connectivity.onConnectivityChanged.map(_isUp);

  static bool _isUp(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);
}

final networkMonitorProvider = Provider<NetworkMonitor>(
  (ref) => ConnectivityPlusMonitor(),
);

typedef ServerProbe = Future<bool> Function();

final serverProbeProvider = Provider<ServerProbe>(
  (ref) => () async {
    if (ref.read(currentUserProvider) == null) return true;
    try {
      await ref.read(authApiProvider).me();
      return true;
    } on ApiException catch (error) {
      return error.kind != ApiErrorKind.network &&
          error.kind != ApiErrorKind.timeout;
    }
  },
);

class OnlineNotifier extends Notifier<bool> {
  static const firstRetry = Duration(seconds: 5);
  static const maxRetry = Duration(minutes: 1);

  bool _hasNetwork = true;
  bool _probing = false;
  Duration _retryDelay = firstRetry;
  Timer? _retry;

  @override
  bool build() {
    final changes = ref
        .watch(networkMonitorProvider)
        .changes
        .listen(_onNetwork, onError: (Object _) {});
    ref.onDispose(() {
      changes.cancel();
      _retry?.cancel();
    });
    unawaited(refresh());
    return true;
  }

  Future<void> refresh() async {
    try {
      final up = await ref.read(networkMonitorProvider).hasNetwork();
      if (ref.mounted) _onNetwork(up);
    } on Object {
      // Plataforma sem o plugin: segue como online.
    }
  }

  void recheck() {
    if (_hasNetwork) unawaited(_probe());
  }

  void _onNetwork(bool up) {
    _hasNetwork = up;
    _retry?.cancel();
    _retryDelay = firstRetry;
    if (!up) {
      state = false;
    } else if (!state) {
      unawaited(_probe());
    }
  }

  Future<void> _probe() async {
    if (_probing) return;
    _probing = true;
    _retry?.cancel();
    var reachable = false;
    try {
      reachable = await ref.read(serverProbeProvider)();
    } on Object {
      reachable = false;
    } finally {
      _probing = false;
    }
    if (!ref.mounted || !_hasNetwork) return;
    state = reachable;
    if (reachable) {
      _retryDelay = firstRetry;
      return;
    }
    _retry = Timer(_retryDelay, () => unawaited(_probe()));
    final doubled = _retryDelay * 2;
    _retryDelay = doubled > maxRetry ? maxRetry : doubled;
  }
}

final onlineProvider = NotifierProvider<OnlineNotifier, bool>(
  OnlineNotifier.new,
);
