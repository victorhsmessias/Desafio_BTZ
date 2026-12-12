import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

@immutable
class ApiConfig {
  const ApiConfig({required this.baseUrl, required this.apiKey});

  const ApiConfig.fromEnvironment()
    : baseUrl = const String.fromEnvironment('API_BASE_URL'),
      apiKey = const String.fromEnvironment('API_KEY');

  final String baseUrl;
  final String apiKey;

  bool get hasBaseUrl => baseUrl.trim().isNotEmpty;
  bool get hasApiKey => apiKey.trim().isNotEmpty;
  bool get isConfigured => hasBaseUrl && hasApiKey;

  @override
  String toString() =>
      'ApiConfig(baseUrl: $baseUrl, apiKey: ${hasApiKey ? '***' : '(vazia)'})';
}

final apiConfigProvider = Provider<ApiConfig>(
  (ref) => const ApiConfig.fromEnvironment(),
);

typedef ApiKeyReader = Future<String?> Function();
