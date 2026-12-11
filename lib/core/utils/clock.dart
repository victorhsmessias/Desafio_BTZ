import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Relógio do app. Nos testes, sobrescreva com um horário fixo.
typedef Clock = DateTime Function();

final clockProvider = Provider<Clock>((ref) => DateTime.now);
