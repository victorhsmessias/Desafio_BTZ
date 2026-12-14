import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/network/api_exception.dart';
import 'package:pedidos_em_campo/features/auth/presentation/api_key_problem_notifier.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_failures.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_error_messages.dart';

ApiException _http(int status) =>
    ApiException(kind: ApiErrorKind.http, statusCode: status);

void main() {
  group('orderErrorMessage', () {
    test('422 com erros gerais mostra os erros da API', () {
      final error = OrderValidationException.fromFieldErrors({
        'items': ['O pedido precisa de ao menos um item.'],
        'version': ['A versão é obrigatória.'],
      });

      expect(
        orderErrorMessage(error),
        'O pedido precisa de ao menos um item.\nA versão é obrigatória.',
      );
    });

    test('422 só com erros por campo pede para conferir os campos', () {
      final error = OrderValidationException.fromFieldErrors({
        'customer_uuid': ['O cliente é obrigatório.'],
      });

      expect(
        orderErrorMessage(error),
        'O servidor recusou alguns dados. Confira os campos destacados.',
      );
    });

    test('transição recusada no aparelho fala do status', () {
      expect(
        orderErrorMessage(const OrderTransitionException('local-1')),
        'O status atual do pedido não permite essa ação.',
      );
    });

    test('mudança recusada pede para corrigir o pedido antes', () {
      expect(
        orderErrorMessage(const OrderSyncStoppedException('local-1')),
        'O servidor recusou a última mudança deste pedido. Corrija o pedido '
        'antes de continuar.',
      );
    });

    test('conflito pede para resolver antes, e o que mudou de novo pede para '
        'conferir', () {
      expect(
        orderErrorMessage(const OrderConflictException('local-1')),
        contains('Resolva o conflito antes de continuar.'),
      );
      expect(
        orderErrorMessage(const OrderConflictChangedException('local-1')),
        contains('mudou de novo no servidor'),
      );
    });

    test('404 diz que o pedido não existe mais', () {
      expect(
        orderErrorMessage(const OrderNotFoundException('local-1')),
        'Este pedido não existe mais. Ele pode ter sido excluído no servidor.',
      );
    });

    test('sem itens no aparelho orienta abrir com internet', () {
      expect(
        orderErrorMessage(
          const OrderNotEditableException('local-1', itemsMissing: true),
        ),
        'Os itens deste pedido ainda não estão no aparelho. Abra o pedido com '
        'internet para baixá-los.',
      );
    });

    test('pedido que não é rascunho não pode ser alterado', () {
      expect(
        orderErrorMessage(const OrderNotEditableException('local-1')),
        'Só pedidos em rascunho podem ser alterados.',
      );
    });

    test('429 pede para aguardar', () {
      expect(
        orderErrorMessage(_http(429)),
        'Muitas tentativas em pouco tempo. Aguarde um minuto e tente de novo.',
      );
    });

    test('sem rede e timeout falam de conexão', () {
      const message =
          'Sem conexão com o servidor. Confira a internet e tente de novo.';
      expect(
        orderErrorMessage(const ApiException(kind: ApiErrorKind.network)),
        message,
      );
      expect(
        orderErrorMessage(const ApiException(kind: ApiErrorKind.timeout)),
        message,
      );
    });

    test('401 diz que a sessão expirou', () {
      expect(
        orderErrorMessage(_http(401)),
        'Sua sessão expirou. Entre de novo para continuar.',
      );
    });

    test('5xx diz que o servidor está com problemas', () {
      expect(
        orderErrorMessage(_http(503)),
        'O servidor está com problemas. Tente de novo em instantes.',
      );
    });

    test('qualquer outro erro tem a mensagem genérica', () {
      const generic = 'Não foi possível concluir. Tente de novo.';
      expect(orderErrorMessage(_http(400)), generic);
      expect(
        orderErrorMessage(const ApiException(kind: ApiErrorKind.unknown)),
        generic,
      );
      expect(orderErrorMessage(StateError('x')), generic);
    });
  });

  group('catalogErrorMessage', () {
    test('401 diz que a chave da API é inválida ou venceu, não que a sessão '
        'expirou', () {
      expect(
        catalogErrorMessage(_http(401)),
        'Chave da API inválida ou vencida. $apiKeyProblemHint',
      );
    });

    test('os outros erros têm a mesma mensagem dos pedidos', () {
      for (final error in [
        _http(429),
        _http(500),
        const ApiException(kind: ApiErrorKind.network),
      ]) {
        expect(catalogErrorMessage(error), orderErrorMessage(error));
      }
    });
  });

  group('isOfflineError', () {
    test('só rede e timeout contam como offline', () {
      expect(
        isOfflineError(const ApiException(kind: ApiErrorKind.network)),
        isTrue,
      );
      expect(
        isOfflineError(const ApiException(kind: ApiErrorKind.timeout)),
        isTrue,
      );
      expect(isOfflineError(_http(500)), isFalse);
      expect(isOfflineError(const OrderNotFoundException('x')), isFalse);
    });
  });
}
