import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/utils/text_search.dart';

void main() {
  group('fold', () {
    test('passa para minúsculas e tira os acentos', () {
      expect(TextSearch.fold('Ótica São João'), 'otica sao joao');
      expect(TextSearch.fold('AÇÚCAR À VÊNUS'), 'acucar a venus');
      expect(TextSearch.fold('Ñandú Pão Ü'), 'nandu pao u');
    });

    test('mantém dígitos, pontuação e espaços', () {
      expect(TextSearch.fold('11.222.333/0001-81'), '11.222.333/0001-81');
      expect(TextSearch.fold('  Café 500g  '), '  cafe 500g  ');
    });

    test('texto vazio continua vazio', () {
      expect(TextSearch.fold(''), '');
    });
  });

  group('digits', () {
    test('deixa só os dígitos', () {
      expect(TextSearch.digits('11.222.333/0001-81'), '11222333000181');
      expect(TextSearch.digits('Mercado'), '');
    });
  });

  group('nameOrDocument', () {
    const name = 'Ótica São João Ltda';
    const document = '11.222.333/0001-81';

    test('busca vazia ou só com espaços aceita tudo', () {
      expect(TextSearch.nameOrDocument('')(name, document), isTrue);
      expect(TextSearch.nameOrDocument('   ')(name, null), isTrue);
    });

    test('acha pelo nome sem diferenciar acentos nem maiúsculas', () {
      expect(TextSearch.nameOrDocument('otica')(name, document), isTrue);
      expect(TextSearch.nameOrDocument('SÃO JOÃO')(name, document), isTrue);
      expect(TextSearch.nameOrDocument('  joao  ')(name, document), isTrue);
    });

    test('não acha um nome que não contém o termo', () {
      expect(TextSearch.nameOrDocument('mercado')(name, document), isFalse);
    });

    test('acha pelo CNPJ com ou sem máscara', () {
      expect(
        TextSearch.nameOrDocument('11.222.333/0001-81')(name, document),
        isTrue,
      );
      expect(TextSearch.nameOrDocument('11222333')(name, document), isTrue);
      expect(TextSearch.nameOrDocument('0001-81')(name, document), isTrue);
      expect(
        TextSearch.nameOrDocument('11.222')(name, '11222333000181'),
        isTrue,
      );
    });

    test('CNPJ diferente ou cliente sem documento não casa', () {
      expect(TextSearch.nameOrDocument('99999')(name, document), isFalse);
      expect(TextSearch.nameOrDocument('11222')(name, null), isFalse);
    });

    test('busca só com letras não casa pelos dígitos do documento', () {
      expect(TextSearch.nameOrDocument('xyz')(name, document), isFalse);
    });
  });

  group('anyField', () {
    test('busca vazia aceita tudo', () {
      expect(TextSearch.anyField('')(['Café']), isTrue);
      expect(TextSearch.anyField('  ')(const []), isTrue);
    });

    test('casa se qualquer campo contém o termo, sem acentos nem '
        'maiúsculas', () {
      final matches = TextSearch.anyField('cafe');
      expect(matches(['Café Torrado 500g', 'CAF-500']), isTrue);
      expect(TextSearch.anyField('caf-5')(['Café', 'CAF-500']), isTrue);
      expect(
        TextSearch.anyField('AÇÚ')(['Açúcar Refinado', 'ACU-1KG']),
        isTrue,
      );
    });

    test('nenhum campo contém o termo', () {
      expect(TextSearch.anyField('feijão')(['Café', 'CAF-500']), isFalse);
      expect(TextSearch.anyField('feijão')(const []), isFalse);
    });
  });
}
