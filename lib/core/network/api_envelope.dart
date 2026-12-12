import 'package:flutter/foundation.dart' show immutable;

@immutable
class PageMeta {
  const PageMeta({
    required this.currentPage,
    required this.perPage,
    required this.total,
    required this.lastPage,
  });

  factory PageMeta.fromJson(Map<String, dynamic> json) => PageMeta(
    currentPage: json['current_page'] as int,
    perPage: json['per_page'] as int,
    total: json['total'] as int,
    lastPage: json['last_page'] as int,
  );

  final int currentPage;
  final int perPage;
  final int total;
  final int lastPage;

  bool get hasMore => currentPage < lastPage;

  @override
  bool operator ==(Object other) =>
      other is PageMeta &&
      other.currentPage == currentPage &&
      other.perPage == perPage &&
      other.total == total &&
      other.lastPage == lastPage;

  @override
  int get hashCode => Object.hash(currentPage, perPage, total, lastPage);
}

@immutable
class Paged<T> {
  const Paged({required this.items, required this.meta});

  final List<T> items;
  final PageMeta meta;
}

abstract final class ApiEnvelope {
  static Map<String, dynamic> dataObject(Object? body) {
    final data = _data(body);
    if (data is Map<String, dynamic>) return data;
    throw const FormatException('Resposta sem objeto em "data"');
  }

  static Paged<T> page<T>(
    Object? body,
    T Function(Map<String, dynamic> json) fromJson,
  ) {
    final data = _data(body);
    if (data is! List) {
      throw const FormatException('Resposta sem lista em "data"');
    }
    final meta = (body as Map)['meta'];
    if (meta is! Map<String, dynamic>) {
      throw const FormatException('Resposta sem "meta"');
    }
    return _guard(
      () => Paged(
        items: data
            .cast<Map<String, dynamic>>()
            .map(fromJson)
            .toList(growable: false),
        meta: PageMeta.fromJson(meta),
      ),
    );
  }

  static T _guard<T>(T Function() parse) {
    try {
      return parse();
    } on TypeError catch (error) {
      throw FormatException('Resposta da API em formato inesperado: $error');
    }
  }

  static Object? _data(Object? body) {
    if (body is Map) return body['data'];
    throw const FormatException('Resposta da API em formato inesperado');
  }
}
