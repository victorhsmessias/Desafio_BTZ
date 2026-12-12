import 'package:flutter/foundation.dart' show immutable, listEquals;

import '../../../core/sync/sync_status.dart';
import 'conflict_reason.dart';
import 'order_item.dart';
import 'order_status.dart';

@immutable
class OrderCustomer {
  const OrderCustomer({required this.uuid, required this.name, this.document});

  final String uuid;
  final String name;
  final String? document;

  @override
  bool operator ==(Object other) =>
      other is OrderCustomer &&
      other.uuid == uuid &&
      other.name == name &&
      other.document == document;

  @override
  int get hashCode => Object.hash(uuid, name, document);
}

@immutable
class OrderSeller {
  const OrderSeller({required this.uuid, required this.name});

  final String uuid;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is OrderSeller && other.uuid == uuid && other.name == name;

  @override
  int get hashCode => Object.hash(uuid, name);
}

@immutable
class Order {
  const Order({
    required this.localId,
    required this.ownerUserUuid,
    required this.status,
    required this.customer,
    required this.totalCents,
    required this.createdAt,
    required this.updatedAt,
    this.serverUuid,
    this.seller,
    this.notes,
    this.version,
    this.itemsLoaded = false,
    this.items = const [],
    this.syncStatus = SyncStatus.synced,
    this.conflictReason,
    this.lastError,
  });

  static const Object _unset = Object();

  static const maxItems = 100;
  static const maxNotesLength = 1000;

  final String localId;
  final String? serverUuid;
  final String ownerUserUuid;
  final OrderStatus status;
  final OrderCustomer customer;
  final OrderSeller? seller;
  final String? notes;
  final int totalCents;
  final int? version;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool itemsLoaded;
  final List<OrderItem> items;
  final SyncStatus syncStatus;
  final ConflictReason? conflictReason;
  final String? lastError;

  bool get existsOnServer => serverUuid != null;

  bool get isPending => syncStatus == SyncStatus.pending;

  bool get hasConflict => syncStatus == SyncStatus.conflict;

  /// Recusado na validação, o pedido volta a ser editável mesmo já marcado como
  /// enviado no aparelho: no servidor ele ainda é rascunho.
  bool get isEditable => hasConflict
      ? conflictReason == ConflictReason.invalid
      : status.isEditable;

  Order copyWith({
    String? localId,
    Object? serverUuid = _unset,
    String? ownerUserUuid,
    OrderStatus? status,
    OrderCustomer? customer,
    Object? seller = _unset,
    Object? notes = _unset,
    int? totalCents,
    Object? version = _unset,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? itemsLoaded,
    List<OrderItem>? items,
    SyncStatus? syncStatus,
    Object? conflictReason = _unset,
    Object? lastError = _unset,
  }) {
    return Order(
      localId: localId ?? this.localId,
      serverUuid: identical(serverUuid, _unset)
          ? this.serverUuid
          : serverUuid as String?,
      ownerUserUuid: ownerUserUuid ?? this.ownerUserUuid,
      status: status ?? this.status,
      customer: customer ?? this.customer,
      seller: identical(seller, _unset) ? this.seller : seller as OrderSeller?,
      notes: identical(notes, _unset) ? this.notes : notes as String?,
      totalCents: totalCents ?? this.totalCents,
      version: identical(version, _unset) ? this.version : version as int?,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      itemsLoaded: itemsLoaded ?? this.itemsLoaded,
      items: items ?? this.items,
      syncStatus: syncStatus ?? this.syncStatus,
      conflictReason: identical(conflictReason, _unset)
          ? this.conflictReason
          : conflictReason as ConflictReason?,
      lastError: identical(lastError, _unset)
          ? this.lastError
          : lastError as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Order &&
      other.localId == localId &&
      other.serverUuid == serverUuid &&
      other.ownerUserUuid == ownerUserUuid &&
      other.status == status &&
      other.customer == customer &&
      other.seller == seller &&
      other.notes == notes &&
      other.totalCents == totalCents &&
      other.version == version &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt &&
      other.itemsLoaded == itemsLoaded &&
      other.syncStatus == syncStatus &&
      other.conflictReason == conflictReason &&
      other.lastError == lastError &&
      listEquals(other.items, items);

  @override
  int get hashCode => Object.hash(
    localId,
    serverUuid,
    ownerUserUuid,
    status,
    customer,
    seller,
    notes,
    totalCents,
    version,
    createdAt,
    updatedAt,
    itemsLoaded,
    syncStatus,
    conflictReason,
    lastError,
    Object.hashAll(items),
  );

  @override
  String toString() =>
      'Order($localId, server: $serverUuid, ${status.name}, $totalCents)';
}
