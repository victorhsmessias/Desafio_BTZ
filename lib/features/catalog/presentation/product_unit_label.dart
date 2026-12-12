import '../domain/product.dart';

extension ProductUnitLabel on ProductUnit {
  /// Sufixo do preço unitário: `R$ 18,90/un`, `R$ 52,80/cx`, `R$ 9,90/kg`.
  String get short => switch (this) {
    ProductUnit.un => 'un',
    ProductUnit.box => 'cx',
    ProductUnit.kg => 'kg',
  };
}
