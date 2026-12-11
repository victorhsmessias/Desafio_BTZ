import 'package:drift/drift.dart';

/// Cache do catálogo de produtos (preço em centavos).
@DataClassName('ProductRow')
class Products extends Table {
  TextColumn get uuid => text()();
  TextColumn get sku => text()();
  TextColumn get name => text()();
  TextColumn get unit => text()();
  IntColumn get priceCents => integer()();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
  DateTimeColumn get cachedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {uuid};
}
