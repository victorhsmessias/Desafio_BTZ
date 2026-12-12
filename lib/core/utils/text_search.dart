/// Busca de texto em Dart, sem diferenciar maiúsculas nem acentos.
///
/// Roda sobre o resultado do banco porque o `lower()` do SQLite só trata
/// ASCII ("ÓTICA" não acharia "ótica"), e os conjuntos buscados (pedidos de
/// um usuário, catálogo) são pequenos.
abstract final class TextSearch {
  static const _accents = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  static const _plain = 'aaaaaeeeeiiiiooooouuuucn';

  /// Minúsculas e sem acentos: `"Ótica São João"` → `"otica sao joao"`.
  static String fold(String value) {
    final lower = value.toLowerCase();
    final buffer = StringBuffer();
    for (final char in lower.split('')) {
      final index = _accents.indexOf(char);
      buffer.write(index < 0 ? char : _plain[index]);
    }
    return buffer.toString();
  }

  /// Só os dígitos: `"11.222.333/0001-81"` → `"11222333000181"`.
  static String digits(String value) => value.replaceAll(RegExp(r'\D'), '');

  /// Filtro por nome (sem acentos nem maiúsculas) ou por documento
  /// (comparando só os dígitos, com ou sem máscara).
  static bool Function(String name, String? document) nameOrDocument(
    String query,
  ) {
    final term = fold(query.trim());
    if (term.isEmpty) return (_, _) => true;
    final queryDigits = digits(query);
    return (name, document) {
      if (fold(name).contains(term)) return true;
      if (queryDigits.isEmpty || document == null) return false;
      return digits(document).contains(queryDigits);
    };
  }

  /// Filtro por qualquer um dos [fields] (sem acentos nem maiúsculas).
  static bool Function(List<String> fields) anyField(String query) {
    final term = fold(query.trim());
    if (term.isEmpty) return (_) => true;
    return (fields) => fields.any((f) => fold(f).contains(term));
  }
}
