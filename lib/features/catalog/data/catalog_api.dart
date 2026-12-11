import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_call.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_routes.dart';
import '../../../core/network/dio_provider.dart';
import '../domain/customer.dart';
import '../domain/product.dart';
import 'models/customer_dto.dart';
import 'models/product_dto.dart';

/// Catálogo do candidato (`/candidate/*`, só `X-Api-Key`).
///
/// Erros saem sempre como `ApiException`.
class CatalogApi {
  CatalogApi(this._dio);

  /// Máximo aceito pela API: menos idas à rede ao baixar o catálogo todo.
  static const perPage = 100;

  final Dio _dio;

  Future<Paged<Customer>> customers({required int page}) =>
      guardApiCall(() async {
        final response = await _dio.get<Object?>(
          ApiRoutes.customers,
          queryParameters: {'page': page, 'per_page': perPage},
        );
        return ApiEnvelope.page(response.data, CustomerDto.fromJson);
      });

  Future<Paged<Product>> products({required int page}) =>
      guardApiCall(() async {
        final response = await _dio.get<Object?>(
          ApiRoutes.products,
          queryParameters: {'page': page, 'per_page': perPage},
        );
        return ApiEnvelope.page(response.data, ProductDto.fromJson);
      });
}

final catalogApiProvider = Provider<CatalogApi>(
  (ref) => CatalogApi(ref.watch(dioProvider)),
);
