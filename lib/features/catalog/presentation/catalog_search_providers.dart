import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/catalog_repository.dart';
import '../domain/customer.dart';
import '../domain/product.dart';

final customerSearchProvider = StreamProvider.autoDispose
    .family<List<Customer>, String>(
      (ref, query) =>
          ref.watch(catalogRepositoryProvider).watchCustomers(query: query),
      retry: _noRetry,
    );

final activeProductSearchProvider = StreamProvider.autoDispose
    .family<List<Product>, String>(
      (ref, query) => ref
          .watch(catalogRepositoryProvider)
          .watchProducts(query: query, activeOnly: true),
      retry: _noRetry,
    );

Duration? _noRetry(int retryCount, Object error) => null;
