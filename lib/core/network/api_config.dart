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

/// Fornece a API key atual para o interceptor (ver `apiKeyReaderProvider`
/// em `core/storage/api_key_store.dart`).
typedef ApiKeyReader = Future<String?> Function();
