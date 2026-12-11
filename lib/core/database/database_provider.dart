import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

/// Banco local do app. Nos testes, sobrescreva com
/// `appDatabaseProvider.overrideWithValue(AppDatabase(NativeDatabase.memory()))`.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
