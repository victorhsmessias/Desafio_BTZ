/// A busca roda em Dart porque o `lower()` do SQLite só trata ASCII: "ÓTICA"
/// não acharia "ótica".
abstract final class TextSearch {
  static const _accents = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  static const _plain = 'aaaaaeeeeiiiiooooouuuucn';

  static String fold(String value) {
    final lower = value.toLowerCase();
    final buffer = StringBuffer();
    for (final char in lower.split('')) {
      final index = _accents.indexOf(char);
      buffer.write(index < 0 ? char : _plain[index]);
    }
    return buffer.toString();
  }

  static String digits(String value) => value.replaceAll(RegExp(r'\D'), '');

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

  static bool Function(List<String> fields) anyField(String query) {
    final term = fold(query.trim());
    if (term.isEmpty) return (_) => true;
    return (fields) => fields.any((f) => fold(f).contains(term));
  }
}
