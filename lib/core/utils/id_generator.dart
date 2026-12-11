import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

/// Gera ids locais (uuid v4). Nos testes, sobrescreva com uma sequência fixa.
typedef IdGenerator = String Function();

final idGeneratorProvider = Provider<IdGenerator>((ref) {
  const uuid = Uuid();
  return uuid.v4;
});
