import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_call.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_routes.dart';
import '../../../core/network/dio_provider.dart';
import '../domain/order_status.dart';
import 'models/order_dto.dart';

/// Leitura de pedidos na API (bearer). Só o `OrdersRepository` usa.
///
/// Erros saem sempre como `ApiException`.
class OrdersApi {
  OrdersApi(this._dio);

  final Dio _dio;

  /// `GET /orders`: resumo sem itens, mais novos primeiro. O vendedor recebe
  /// só os próprios pedidos; o admin, todos.
  Future<Paged<OrderDto>> list({
    required int page,
    required int perPage,
    OrderStatus? status,
  }) => guardApiCall(() async {
    final response = await _dio.get<Object?>(
      ApiRoutes.orders,
      queryParameters: {
        'page': page,
        'per_page': perPage,
        'status': ?status?.apiValue,
      },
    );
    return ApiEnvelope.page(response.data, OrderDto.fromJson);
  });

  /// `GET /orders/{uuid}`: pedido com os itens.
  Future<OrderDto> get(String uuid) => guardApiCall(() async {
    final response = await _dio.get<Object?>(ApiRoutes.order(uuid));
    return OrderDto.fromJson(ApiEnvelope.dataObject(response.data));
  });
}

final ordersApiProvider = Provider<OrdersApi>(
  (ref) => OrdersApi(ref.watch(dioProvider)),
);
