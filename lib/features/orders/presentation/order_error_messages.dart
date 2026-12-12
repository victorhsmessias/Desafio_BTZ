import '../../../core/network/api_exception.dart';
import '../domain/order_failures.dart';

/// Mensagem em pt-BR para a falha de uma operação de pedido.
///
/// Um só lugar para os textos de erro do formulário e das ações do detalhe.
String orderErrorMessage(Object error) => switch (error) {
  OrderValidationException(general: final general) when general.isNotEmpty =>
    general.join('\n'),
  OrderValidationException() =>
    'O servidor recusou alguns dados. Confira os campos destacados.',
  OrderConflictException(reloaded: false) =>
    'Este pedido foi alterado em outro lugar e não foi possível carregar a '
        'versão atual. Confira a conexão e abra o pedido de novo.',
  OrderConflictException(kind: OrderConflictKind.staleVersion) =>
    'Este pedido foi alterado em outro lugar. Carregamos a versão atual do '
        'servidor.',
  OrderConflictException(kind: OrderConflictKind.statusNotAllowed) =>
    'O status atual do pedido não permite essa ação. Carregamos a versão '
        'atual do servidor.',
  OrderForbiddenException() => 'Só o administrador pode faturar pedidos.',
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

/// Mensagem para a falha ao baixar o catálogo (`/candidate/*`, só
/// `X-Api-Key`): lá o 401 é sempre a chave (E16), nunca a sessão.
String catalogErrorMessage(Object error) =>
    error is ApiException && error.isUnauthorized
    ? 'A chave da API é inválida ou venceu. Ela vem da configuração do app '
          '(.env); fale com o administrador.'
    : orderErrorMessage(error);

/// `true` para falhas de rede (sem conexão ou tempo esgotado).
bool isOfflineError(Object error) =>
    error is ApiException &&
    (error.kind == ApiErrorKind.network || error.kind == ApiErrorKind.timeout);
