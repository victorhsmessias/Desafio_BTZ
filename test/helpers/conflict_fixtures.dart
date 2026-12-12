import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/features/orders/data/models/order_dto.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_input.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

import 'order_fixtures.dart';
import 'sync_test_setup.dart';

class _SeedOrdersApi extends Mock implements OrdersApi {}

ApiException httpError(
  int status, {
  String? message,
  Map<String, List<String>> fields = const {},
}) => ApiException(
  kind: ApiErrorKind.http,
  statusCode: status,
  message: message ?? 'Erro $status',
  fieldErrors: fields,
);

OrderInput coffeeInput(int quantity, {String? notes = 'Minha observação'}) =>
    OrderInput(
      customer: const OrderCustomer(
        uuid: 'cust-1',
        name: 'Cliente 1 Ltda',
        document: '11.222.333/0001-01',
      ),
      notes: notes,
      items: [
        OrderLineInput(
          productUuid: 'prod-1',
          productName: 'Café Torrado 500g',
          quantity: quantity,
          unitPriceCents: 1890,
        ),
      ],
    );

typedef LocalChange = Future<void> Function(
  OrdersRepository repository,
  String localId,
);

// `server` nulo: o pedido foi excluído lá.
Future<String> seedConflict(
  AppDatabase db, {
  required OrderDto base,
  required LocalChange change,
  required ApiException error,
  required OrderDto? server,
  String owner = 'seller-1',
}) async {
  final api = _seedApi();
  when(
    () => api.list(
      page: any(named: 'page'),
      perPage: any(named: 'perPage'),
      status: any(named: 'status'),
    ),
  ).thenAnswer((_) async => pageOf([base]));
  when(() => api.get(base.uuid)).thenAnswer((_) async => base);
  final repository = ordersRepository(
    api: api,
    db: db,
    idPrefix: 'conflito-${base.uuid}',
  );
  await repository.fetchPage(ownerUuid: owner, page: 1);
  final row =
      await (db.select(db.orders)
            ..where((o) => o.serverUuid.equals(base.uuid))
            ..where((o) => o.ownerUserUuid.equals(owner)))
          .getSingle();
  final localId = row.localId;
  await repository.fetchDetail(ownerUuid: owner, localId: localId);
  await change(repository, localId);

  when(() => api.get(base.uuid))
      .thenAnswer((_) async => server ?? (throw httpError(404)));
  when(() => api.update(any(), any(), version: any(named: 'version')))
      .thenThrow(error);
  when(() => api.changeStatus(any(), any(), version: any(named: 'version')))
      .thenThrow(error);
  when(() => api.delete(any(), version: any(named: 'version')))
      .thenThrow(error);
  await _send(db, api, owner);
  return localId;
}

Future<String> seedRefusedCreate(
  AppDatabase db, {
  required OrderInput input,
  required Map<String, List<String>> fields,
  String owner = 'seller-1',
}) async {
  final api = _seedApi();
  when(() => api.create(any()))
      .thenThrow(httpError(422, message: 'Dados inválidos.', fields: fields));
  final localId = await ordersRepository(
    api: api,
    db: db,
    idPrefix: 'recusado',
  ).createOrder(ownerUuid: owner, input: input);
  await _send(db, api, owner);
  return localId;
}

_SeedOrdersApi _seedApi() {
  registerFallbackValue(OrderStatus.draft);
  registerFallbackValue(coffeeInput(1));
  return _SeedOrdersApi();
}

Future<void> _send(AppDatabase db, OrdersApi api, String owner) =>
    ordersSyncEngine(
      api: api,
      db: db,
      currentUser: () => owner,
      clock: () => fixtureBase,
    ).run();
