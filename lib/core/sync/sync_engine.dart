import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

import '../database/app_database.dart';
import '../network/api_exception.dart';
import '../utils/clock.dart';
import 'sync_queue_dao.dart';

abstract interface class SyncHandler {
  Future<void> send(SyncQueueRow item);

  Future<void> postpone(
    SyncQueueRow item,
    ApiException error, {
    required DateTime nextAttemptAt,
  });

  Future<void> reject(SyncQueueRow item, ApiException error);
}

@immutable
class SyncRunResult {
  const SyncRunResult({this.nextAttemptAt, this.networkFailed = false});

  final DateTime? nextAttemptAt;
  final bool networkFailed;
}

class SyncEngine {
  SyncEngine({
    required this._queue,
    required this._handler,
    required this._currentUser,
    required this._pause,
    required this._clock,
  });

  static const maxBackoff = Duration(minutes: 5);

  final SyncQueueDao _queue;
  final SyncHandler _handler;

  /// Lido antes de cada item, para a fila de um usuário nunca sair com o token
  /// de outro.
  final String? Function() _currentUser;

  final void Function() _pause;
  final Clock _clock;

  Future<SyncRunResult>? _running;
  bool _again = false;
  bool _ignoreBackoff = false;

  bool get isRunning => _running != null;

  static Duration backoffFor(int attempt) {
    final exponent = math.min(math.max(attempt, 1), 16);
    final delay = Duration(seconds: 1 << exponent);
    return delay > maxBackoff ? maxBackoff : delay;
  }

  Future<SyncRunResult> run({bool ignoreBackoff = false}) {
    _again = true;
    _ignoreBackoff |= ignoreBackoff;
    return _running ??= _drain();
  }

  Future<SyncRunResult> _drain() async {
    try {
      var result = const SyncRunResult();
      while (_again) {
        _again = false;
        final ignoreBackoff = _ignoreBackoff;
        _ignoreBackoff = false;
        result = await _pass(ignoreBackoff: ignoreBackoff);
      }
      return result;
    } finally {
      // Síncrono com o fim do laço: um `run` logo depois já abre outra execução.
      _running = null;
    }
  }

  Future<SyncRunResult> _pass({required bool ignoreBackoff}) async {
    final user = _currentUser();
    if (user != null && ignoreBackoff) await _queue.releaseBackoff(user);

    while (true) {
      final user = _currentUser();
      if (user == null) return const SyncRunResult();
      final heads = _firstOfEachOrder(await _queue.forUser(user));
      if (_currentUser() != user) continue;

      final now = _clock();
      final item = _next(heads.where((i) => i.isReadyAt(now)));
      if (item == null) {
        return SyncRunResult(nextAttemptAt: _earliest(heads));
      }

      await _queue.markAttempt(item);
      try {
        await _handler.send(item);
      } on Object catch (cause) {
        // Falha que não é da API para o pedido: repetir poderia duplicar um envio
        // que já chegou ao servidor.
        final error = cause is ApiException
            ? cause
            : ApiException(kind: ApiErrorKind.unknown, message: '$cause');
        final result = await _fail(item, error);
        if (result != null) return result;
      }
    }
  }

  Future<SyncRunResult?> _fail(SyncQueueRow item, ApiException error) async {
    // Outra sessão entrou durante o envio: decidir agora usaria o token dela.
    if (_currentUser() != item.userUuid) {
      await _handler.postpone(item, error, nextAttemptAt: _clock());
      return const SyncRunResult();
    }
    if (error.isRefusal) {
      try {
        await _handler.reject(item, error);
        return null;
      } on ApiException catch (cause) {
        error = cause;
      }
    }
    if (error.isUnauthorized) {
      if (_currentUser() == item.userUuid) _pause();
      await _handler.postpone(item, error, nextAttemptAt: _clock());
      return const SyncRunResult();
    }
    final next = _clock().add(backoffFor(item.attempts + 1));
    await _handler.postpone(item, error, nextAttemptAt: next);
    if (error.isServerError || error.isRefusal) return null;
    final heads = _firstOfEachOrder(await _queue.forUser(item.userUuid));
    return SyncRunResult(
      nextAttemptAt: _earliest(heads, after: _clock()) ?? next,
      networkFailed: !error.isRateLimited,
    );
  }

  static List<SyncQueueRow> _firstOfEachOrder(List<SyncQueueRow> items) {
    final seen = <String>{};
    return [
      for (final item in items)
        if (seen.add(item.orderLocalId)) item,
    ];
  }

  /// Menos tentativas primeiro: senão um pedido que sempre dá timeout
  /// encerraria toda execução antes dos outros.
  static SyncQueueRow? _next(Iterable<SyncQueueRow> ready) {
    SyncQueueRow? next;
    for (final item in ready) {
      if (next == null || item.attempts < next.attempts) next = item;
    }
    return next;
  }

  static DateTime? _earliest(List<SyncQueueRow> items, {DateTime? after}) {
    DateTime? earliest;
    for (final item in items) {
      final next = item.nextAttemptAt;
      if (after != null && next != null && !next.isAfter(after)) continue;
      if (next != null && (earliest == null || next.isBefore(earliest))) {
        earliest = next;
      }
    }
    return earliest;
  }
}
