import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/sync/sync_engine.dart';
import '../../../core/sync/sync_notices.dart';
import '../../../core/sync/sync_queue_dao.dart';
import '../../../core/sync/sync_status.dart';
import '../../../core/utils/clock.dart';
import '../domain/conflict_reason.dart';
import '../domain/order_conflict.dart';
import 'models/conflict_snapshot.dart';
import 'models/order_dto.dart';
import 'models/order_sync_payload.dart';
import 'orders_api.dart';
import 'orders_local_store.dart';

class OrderSyncHandler implements SyncHandler {
  OrderSyncHandler({
    required this._api,
    required this._db,
    required this._store,
    required this._queue,
    required this._clock,
    required this._notify,
  });

  final OrdersApi _api;
  final AppDatabase _db;
  final OrdersLocalStore _store;
  final SyncQueueDao _queue;
  final Clock _clock;
  final void Function(String message) _notify;

  @override
  Future<void> send(SyncQueueRow item) async {
    final order = await _store.find(item.userUuid, item.orderLocalId);
    if (order == null) return;
    final payload = OrderSyncPayload.decode(item.payloadJson);

    switch (item.operation) {
      case SyncOperation.create:
        await _applyWrite(item, await _api.create(payload.input!));
      case SyncOperation.update:
        await _applyWrite(
          item,
          await _api.update(
            order.serverUuid!,
            payload.input!,
            version: payload.version!,
          ),
        );
      case SyncOperation.changeStatus:
        await _applyWrite(
          item,
          await _api.changeStatus(
            order.serverUuid!,
            payload.status!,
            version: payload.version!,
          ),
        );
      case SyncOperation.delete:
        try {
          await _api.delete(order.serverUuid!, version: payload.version!);
        } on ApiException catch (error) {
          // 404: já não existe no servidor, que era o objetivo.
          if (!error.isNotFound) rethrow;
        }
        await _store.delete(order.localId);
    }
  }

  Future<void> _applyWrite(SyncQueueRow sent, OrderDto dto) =>
      _db.transaction(() async {
        final owner = sent.userUuid;
        var localId = sent.orderLocalId;
        final order = await _store.find(owner, localId);

        if (sent.operation == SyncOperation.create) {
          // A lista pode ter trazido o pedido antes desta resposta.
          final fetched = await _store.findByServerUuid(owner, dto.uuid);
          if (order == null) {
            localId = fetched?.localId ?? localId;
            return _deleteOnServer(owner, localId, dto);
          }
          if (fetched != null && fetched.localId != localId) {
            await _store.delete(fetched.localId);
          }
        }
        if (order == null) return;

        final current = await _queue.byId(sent.id);
        if (current != null) {
          if (current.payloadJson == sent.payloadJson) {
            await _queue.remove(sent.id);
          } else {
            await _queue.replace(
              sent.id,
              operation: SyncOperation.update,
              payloadJson: current.payloadJson,
            );
          }
        }

        final remaining = await _queue.forOrder(localId);
        if (remaining.isEmpty) {
          return _store.writeSynced(owner, localId, dto);
        }
        // Ainda há mudanças locais: elas valem mais que a resposta e partem da
        // versão nova.
        for (final item in remaining) {
          final payload = OrderSyncPayload.decode(item.payloadJson);
          await _queue.replace(
            item.id,
            payloadJson: payload.withVersion(dto.version).encode(),
          );
        }
        await _store.update(
          localId,
          OrdersCompanion(
            serverUuid: Value(dto.uuid),
            version: Value(dto.version),
            lastError: const Value(null),
          ),
        );
      });

  /// O pedido foi excluído no aparelho com o `create` no ar: precisa ser
  /// excluído também no servidor.
  Future<void> _deleteOnServer(
    String owner,
    String localId,
    OrderDto dto,
  ) async {
    await _store.writeSynced(owner, localId, dto);
    await _store.update(
      localId,
      const OrdersCompanion(syncStatus: Value(SyncStatus.pending)),
    );
    await _queue.enqueue(
      orderLocalId: localId,
      userUuid: owner,
      operation: SyncOperation.delete,
      payloadJson: OrderSyncPayload(version: dto.version).encode(),
      createdAt: _clock(),
    );
  }

  @override
  Future<void> postpone(
    SyncQueueRow sent,
    ApiException error, {
    required DateTime nextAttemptAt,
  }) => _ifUnchanged(
    sent,
    () => _queue.recordFailure(
      sent.id,
      error: syncErrorMessage(error),
      nextAttemptAt: nextAttemptAt,
    ),
  );

  @override
  Future<void> reject(SyncQueueRow sent, ApiException error) async {
    final localId = sent.orderLocalId;
    final order = await _store.find(sent.userUuid, localId);
    if (order == null) return;
    final serverUuid = order.serverUuid;
    final isCreate = sent.operation == SyncOperation.create;
    final isDelete = sent.operation == SyncOperation.delete;
    final resolvable = isCreate
        ? error.isValidation
        : error.isConflict ||
              error.isNotFound ||
              error.isValidation ||
              error.isForbidden;

    if (!resolvable) {
      await _ifUnchanged(sent, () async {
        final message = syncErrorMessage(error);
        await _queue.recordFailure(sent.id, error: message);
        await _store.update(
          localId,
          OrdersCompanion(lastError: Value(message)),
        );
      });
      // Só repetir o `create` pode duplicar o pedido; o resto leva a `version`.
      if (isCreate) return;
      throw error;
    }
    if (serverUuid == null) {
      return _ifUnchanged(
        sent,
        () => _markConflict(sent, error, ConflictReason.invalid, null),
      );
    }

    final server = error.isNotFound ? null : await _fetch(serverUuid);
    var refused = false;
    await _ifUnchanged(sent, () async {
      if (server == null) {
        if (isDelete) return _store.delete(localId);
        return _markConflict(sent, error, ConflictReason.deleted, null);
      }
      final editsContent = sent.operation == SyncOperation.update;
      if (error.isForbidden && !editsContent) {
        refused = true;
        return _adopt(sent, server);
      }
      if (error.isConflict && await _alreadyApplied(sent, server)) {
        return _applyWrite(sent, server);
      }
      var reason = await _store.classify(
        sent.userUuid,
        localId,
        server,
        isDelete: isDelete,
      );
      if (reason == null) return _adopt(sent, server);
      if (error.isForbidden) {
        reason = ConflictReason.statusBlocked;
      } else if (error.isValidation &&
          editsContent &&
          reason == ConflictReason.stale) {
        reason = ConflictReason.invalid;
      }
      await _markConflict(sent, error, reason, server);
    });
    if (refused) {
      _notify(
        '${syncErrorMessage(error)}\nO pedido de ${order.customerName} voltou '
        'ao estado do servidor.',
      );
    }
  }

  /// A resposta de um envio anterior se perdeu: o servidor já tem esta operação
  /// e faltam só as seguintes da fila.
  Future<bool> _alreadyApplied(SyncQueueRow sent, OrderDto dto) async {
    final mine = (await _store.load(sent.userUuid, sent.orderLocalId))!;
    final server = dto.toDomain(
      localId: sent.orderLocalId,
      ownerUserUuid: sent.userUuid,
    );
    if (!mine.itemsLoaded || !sameContent(mine, server)) return false;
    final target = OrderSyncPayload.decode(sent.payloadJson).status;
    return switch (sent.operation) {
      SyncOperation.update => true,
      SyncOperation.changeStatus => server.status.index >= target!.index,
      SyncOperation.create || SyncOperation.delete => false,
    };
  }

  Future<void> _ifUnchanged(
    SyncQueueRow sent,
    Future<void> Function() action,
  ) => _db.transaction(() async {
    final current = await _queue.byId(sent.id);
    if (current == null || current.payloadJson != sent.payloadJson) return;
    await action();
  });

  Future<OrderDto?> _fetch(String serverUuid) async {
    try {
      return await _api.get(serverUuid);
    } on ApiException catch (error) {
      if (error.isNotFound) return null;
      rethrow;
    }
  }

  Future<void> _adopt(SyncQueueRow sent, OrderDto server) async {
    await _queue.clearOrder(sent.orderLocalId);
    await _store.writeSynced(sent.userUuid, sent.orderLocalId, server);
  }

  Future<void> _markConflict(
    SyncQueueRow sent,
    ApiException error,
    ConflictReason reason,
    OrderDto? server,
  ) async {
    final message = reason == ConflictReason.deleted
        ? orderDeletedMessage
        : syncErrorMessage(error);
    await _queue.recordFailure(sent.id, error: message);
    await _store.markConflict(
      sent.orderLocalId,
      reason: reason,
      message: message,
      snapshot: ConflictSnapshot(
        order: server,
        fieldErrors: reason == ConflictReason.invalid
            ? error.fieldErrors
            : const {},
      ),
    );
  }
}

const orderDeletedMessage = 'Este pedido não existe mais no servidor.';
const orderChangedMessage = 'Este pedido mudou no servidor.';

String syncErrorMessage(ApiException error) {
  if (error.isValidation) {
    final fields = error.fieldErrors.values.expand((m) => m).toSet();
    if (fields.isNotEmpty) return fields.join('\n');
    return error.message ?? 'O servidor recusou os dados do pedido.';
  }
  if (error.isConflict) {
    return error.message ?? orderChangedMessage;
  }
  if (error.isNotFound) return orderDeletedMessage;
  if (error.isForbidden) {
    return error.message ?? 'Você não tem permissão para esta ação.';
  }
  if (error.isUnauthorized) return 'Sua sessão expirou.';
  if (error.isRateLimited) return 'Muitos envios em pouco tempo.';
  if (error.isServerError) return 'O servidor está com problemas.';
  return switch (error.kind) {
    ApiErrorKind.network ||
    ApiErrorKind.timeout ||
    ApiErrorKind.cancelled => 'Sem conexão com o servidor.',
    _ => 'Não foi possível concluir o envio.',
  };
}

final orderSyncHandlerProvider = Provider<OrderSyncHandler>(
  (ref) => OrderSyncHandler(
    api: ref.watch(ordersApiProvider),
    db: ref.watch(appDatabaseProvider),
    store: ref.watch(ordersLocalStoreProvider),
    queue: ref.watch(syncQueueDaoProvider),
    clock: ref.watch(clockProvider),
    notify: ref.watch(syncNoticesProvider).add,
  ),
);
