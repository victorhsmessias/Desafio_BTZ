import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_call.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_routes.dart';
import '../../../core/network/dio_provider.dart';
import '../domain/order_input.dart';
import '../domain/order_status.dart';
import 'models/order_dto.dart';

class OrdersApi {
  OrdersApi(this._dio);

  final Dio _dio;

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

  Future<OrderDto> get(String uuid) => guardApiCall(() async {
    final response = await _dio.get<Object?>(ApiRoutes.order(uuid));
    return OrderDto.fromJson(ApiEnvelope.dataObject(response.data));
  });

  Future<OrderDto> create(OrderInput input) => guardApiCall(() async {
    final response = await _dio.post<Object?>(
      ApiRoutes.orders,
      data: input.toApiJson(),
    );
    return OrderDto.fromJson(ApiEnvelope.dataObject(response.data));
  });

  Future<OrderDto> update(
    String uuid,
    OrderInput input, {
    required int version,
  }) => guardApiCall(() async {
    final response = await _dio.put<Object?>(
      ApiRoutes.order(uuid),
      data: {...input.toApiJson(), 'version': version},
    );
    return OrderDto.fromJson(ApiEnvelope.dataObject(response.data));
  });

  Future<OrderDto> changeStatus(
    String uuid,
    OrderStatus status, {
    required int version,
  }) => guardApiCall(() async {
    final response = await _dio.patch<Object?>(
      ApiRoutes.orderStatus(uuid),
      data: {'status': status.apiValue, 'version': version},
    );
    return OrderDto.fromJson(ApiEnvelope.dataObject(response.data));
  });

  Future<void> delete(String uuid, {required int version}) =>
      guardApiCall(() async {
        await _dio.delete<Object?>(
          ApiRoutes.order(uuid),
          data: {'version': version},
        );
      });
}

final ordersApiProvider = Provider<OrdersApi>(
  (ref) => OrdersApi(ref.watch(dioProvider)),
);
