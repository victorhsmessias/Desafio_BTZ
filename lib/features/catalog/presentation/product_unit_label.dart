import '../domain/product.dart';

extension ProductUnitLabel on ProductUnit {
  String get short => switch (this) {
    ProductUnit.un => 'un',
    ProductUnit.box => 'cx',
    ProductUnit.kg => 'kg',
  };
}
