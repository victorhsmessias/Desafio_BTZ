/// Como cada rota se autentica (ver `security` no `docs/openapi.json`).
enum ApiAuthMode {
  /// Só `X-Api-Key` (`/candidate/*`): 401 é sempre E16 (chave inválida).
  apiKey,

  /// `POST /auth/login`: 401 pode ser E16 (chave) ou E27 (e-mail/senha).
  login,

  /// Bearer (`/orders`, `/auth/me`, `/auth/logout`): 401 é sempre E29.
  bearer,
}

abstract final class ApiRoutes {
  static const login = '/auth/login';
  static const me = '/auth/me';
  static const logout = '/auth/logout';
  static const candidate = '/candidate';
  static const customers = '/candidate/customers';
  static const products = '/candidate/products';
  static const orders = '/orders';

  /// `/orders/{uuid}`.
  static String order(String uuid) => '$orders/${Uri.encodeComponent(uuid)}';

  /// `/orders/{uuid}/status`.
  static String orderStatus(String uuid) => '${order(uuid)}/status';

  /// Modo de autenticação da rota [path] (relativo à `baseUrl`).
  ///
  /// Exceções do contrato que o app não chama (só o seed, com Dio próprio):
  /// `DELETE /candidate/users/{uuid}` exige chave e bearer (401 pode ser E16
  /// ou E29) e `POST /candidate/key` não tem `security` (401 é E13). Se o
  /// app passar a usá-las, trate-as aqui antes da regra de `/candidate`.
  static ApiAuthMode authModeFor(String path) {
    final clean = Uri.parse(path).path;
    if (clean == login) return ApiAuthMode.login;
    if (clean == candidate || clean.startsWith('$candidate/')) {
      return ApiAuthMode.apiKey;
    }
    return ApiAuthMode.bearer;
  }
}
