import '../../../core/network/api_exception.dart';
import '../../auth/presentation/api_key_problem_notifier.dart';
import '../domain/order_failures.dart';

String orderErrorMessage(Object error) => switch (error) {
  OrderValidationException(general: final general) when general.isNotEmpty =>
    general.join('\n'),
  OrderValidationException(hasFieldErrors: false, :final message?) => message,
  OrderValidationException() =>
    'O servidor recusou alguns dados. Confira os campos destacados.',
  OrderTransitionException() =>
    'O status atual do pedido não permite essa ação.',
  OrderSyncStoppedException() =>
    'O servidor recusou a última mudança deste pedido. Corrija o pedido antes '
        'de continuar.',
  OrderConflictException() =>
    'Este pedido está em conflito com o servidor. Resolva o conflito antes de '
        'continuar.',
  OrderConflictChangedException() =>
    'O pedido mudou de novo no servidor. Confira as diferenças antes de '
        'escolher.',
  OrderNotFoundException() =>
    'Este pedido não existe mais. Ele pode ter sido excluído no servidor.',
  OrderNotEditableException(itemsMissing: true) =>
    'Os itens deste pedido ainda não estão no aparelho. Abra o pedido com '
        'internet para baixá-los.',
  OrderNotEditableException() => 'Só pedidos em rascunho podem ser alterados.',
  ApiException(isRateLimited: true) =>
    'Muitas tentativas em pouco tempo. Aguarde um minuto e tente de novo.',
  ApiException(kind: ApiErrorKind.network || ApiErrorKind.timeout) =>
    'Sem conexão com o servidor. Confira a internet e tente de novo.',
  ApiException(isUnauthorized: true) =>
    'Sua sessão expirou. Entre de novo para continuar.',
  ApiException(isServerError: true) =>
    'O servidor está com problemas. Tente de novo em instantes.',
  _ => 'Não foi possível concluir. Tente de novo.',
};

String catalogErrorMessage(Object error) =>
    error is ApiException && error.isUnauthorized
    ? 'Chave da API inválida ou vencida. $apiKeyProblemHint'
    : orderErrorMessage(error);

bool isOfflineError(Object error) =>
    error is ApiException &&
    (error.kind == ApiErrorKind.network || error.kind == ApiErrorKind.timeout);
