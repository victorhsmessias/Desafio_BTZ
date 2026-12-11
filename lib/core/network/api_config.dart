import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Configuração da API vinda do `.env` via `--dart-define-from-file=.env`.
///
/// A chave nunca é exibida nem registrada em log.
@immutable
class ApiConfig {
  const ApiConfig({required this.baseUrl, required this.apiKey});

  /// Lê `API_BASE_URL` e `API_KEY` definidos na compilação.
  const ApiConfig.fromEnvironment()
    : baseUrl = const String.fromEnvironment('API_BASE_URL'),
      apiKey = const String.fromEnvironment('API_KEY');

  /// URL base já com o prefixo `/api/v1`.
  final String baseUrl;
  final String apiKey;

  bool get hasBaseUrl => baseUrl.trim().isNotEmpty;
  bool get hasApiKey => apiKey.trim().isNotEmpty;
  bool get isConfigured => hasBaseUrl && hasApiKey;

  @override
  String toString() =>
      'ApiConfig(baseUrl: $baseUrl, apiKey: ${hasApiKey ? '***' : '(vazia)'})';
}

/// Configuração da API; sobrescreva nos testes.
final apiConfigProvider = Provider<ApiConfig>(
  (ref) => const ApiConfig.fromEnvironment(),
);

/// Fornece a API key atual para o interceptor.
///
/// Fase 1: lê direto do `.env`. Fase 2: passa a ler do secure storage,
/// para onde a chave é copiada no primeiro uso.
typedef ApiKeyReader = Future<String?> Function();

final apiKeyReaderProvider = Provider<ApiKeyReader>((ref) {
  final config = ref.watch(apiConfigProvider);
  return () async => config.hasApiKey ? config.apiKey.trim() : null;
});
