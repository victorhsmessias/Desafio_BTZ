import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/network/api_envelope.dart';

void main() {
  Map<String, dynamic> meta({int current = 1, int last = 3}) => {
    'current_page': current,
    'per_page': 15,
    'total': 40,
    'last_page': last,
  };

  String nameOf(Map<String, dynamic> json) => json['name'] as String;

  group('ApiEnvelope.dataObject', () {
    test('devolve o objeto em "data"', () {
      final data = ApiEnvelope.dataObject({
        'status': 200,
        'message': 'OK',
        'data': {'uuid': 'srv-1', 'version': 2},
      });

      expect(data, {'uuid': 'srv-1', 'version': 2});
    });

    test('lança FormatException quando "data" é lista, nulo ou ausente', () {
      for (final body in <Object?>[
        {'data': <dynamic>[]},
        {'data': null},
        {'status': 200},
      ]) {
        expect(
          () => ApiEnvelope.dataObject(body),
          throwsFormatException,
          reason: '$body',
        );
      }
    });

    test('lança FormatException quando o corpo não é um objeto', () {
      for (final body in <Object?>[null, 'Service Unavailable', <dynamic>[]]) {
        expect(
          () => ApiEnvelope.dataObject(body),
          throwsFormatException,
          reason: '$body',
        );
      }
    });
  });

  group('ApiEnvelope.page', () {
    test('converte cada item e lê o meta', () {
      final page = ApiEnvelope.page({
        'status': 200,
        'data': [
          {'name': 'Mercado Bom'},
          {'name': 'Padaria Central'},
        ],
        'meta': meta(current: 2, last: 3),
      }, nameOf);

      expect(page.items, ['Mercado Bom', 'Padaria Central']);
      expect(
        page.meta,
        const PageMeta(currentPage: 2, perPage: 15, total: 40, lastPage: 3),
      );
      expect(page.meta.hasMore, isTrue);
    });

    test('lista vazia é uma página válida sem mais itens', () {
      final page = ApiEnvelope.page({
        'data': <dynamic>[],
        'meta': {'current_page': 1, 'per_page': 15, 'total': 0, 'last_page': 1},
      }, nameOf);

      expect(page.items, isEmpty);
      expect(page.meta.hasMore, isFalse);
    });

    test('a lista devolvida não pode ser alterada', () {
      final page = ApiEnvelope.page({
        'data': [
          {'name': 'Mercado Bom'},
        ],
        'meta': meta(),
      }, nameOf);

      expect(() => page.items.add('outro'), throwsUnsupportedError);
    });

    test('lança FormatException quando "data" não é lista', () {
      for (final data in <Object?>[null, <String, dynamic>{}, 'x']) {
        expect(
          () => ApiEnvelope.page({'data': data, 'meta': meta()}, nameOf),
          throwsFormatException,
          reason: '$data',
        );
      }
    });

    test('lança FormatException quando falta o "meta"', () {
      expect(
        () => ApiEnvelope.page({'data': <dynamic>[]}, nameOf),
        throwsFormatException,
      );
      expect(
        () => ApiEnvelope.page({'data': <dynamic>[], 'meta': 'x'}, nameOf),
        throwsFormatException,
      );
    });

    test('lança FormatException quando o corpo não é um objeto', () {
      expect(() => ApiEnvelope.page(null, nameOf), throwsFormatException);
      expect(
        () => ApiEnvelope.page(<dynamic>[], nameOf),
        throwsFormatException,
      );
    });

    test('meta incompleto ou item que não é objeto vira FormatException', () {
      const meta = {'current_page': 1, 'per_page': 15, 'total': 1};
      expect(
        () => ApiEnvelope.page({'data': <dynamic>[], 'meta': meta}, nameOf),
        throwsFormatException,
      );
      expect(
        () => ApiEnvelope.page({
          'data': <dynamic>['texto'],
          'meta': {...meta, 'last_page': 1},
        }, nameOf),
        throwsFormatException,
      );
    });
  });

  group('PageMeta', () {
    test('hasMore só enquanto a página atual for menor que a última', () {
      PageMeta at(int current, int last) =>
          PageMeta(currentPage: current, perPage: 15, total: 0, lastPage: last);

      expect(at(1, 3).hasMore, isTrue);
      expect(at(2, 3).hasMore, isTrue);
      expect(at(3, 3).hasMore, isFalse);
      expect(at(1, 1).hasMore, isFalse);
    });

    test('fromJson lê os campos em snake_case', () {
      final parsed = PageMeta.fromJson(meta(current: 1, last: 3));

      expect(parsed.currentPage, 1);
      expect(parsed.perPage, 15);
      expect(parsed.total, 40);
      expect(parsed.lastPage, 3);
    });

    test('igualdade e hashCode por valor', () {
      const a = PageMeta(currentPage: 1, perPage: 15, total: 40, lastPage: 3);
      const b = PageMeta(currentPage: 1, perPage: 15, total: 40, lastPage: 3);
      const c = PageMeta(currentPage: 2, perPage: 15, total: 40, lastPage: 3);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });
  });
}
