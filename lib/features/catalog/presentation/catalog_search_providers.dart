import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/catalog_repository.dart';
import '../domain/customer.dart';
import '../domain/product.dart';

/// Clientes em cache que batem com a busca (nome ou CNPJ).
final customerSearchProvider = StreamProvider.autoDispose
    .family<List<Customer>, String>(
      (ref, query) =>
          ref.watch(catalogRepositoryProvider).watchCustomers(query: query),
      retry: _noRetry,
    );

/// Produtos ativos em cache que batem com a busca (nome ou SKU): só eles
/// podem entrar em pedidos.
final activeProductSearchProvider = StreamProvider.autoDispose
    .family<List<Product>, String>(
      (ref, query) => ref
          .watch(catalogRepositoryProvider)
          .watchProducts(query: query, activeOnly: true),
      retry: _noRetry,
    );

/// Erro de leitura do banco aparece na hora, com "Tentar de novo".
Duration? _noRetry(int retryCount, Object error) => null;
