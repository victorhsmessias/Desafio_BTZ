enum ApiAuthMode { apiKey, login, bearer }

abstract final class ApiRoutes {
  static const login = '/auth/login';
  static const me = '/auth/me';
  static const logout = '/auth/logout';
  static const candidate = '/candidate';
  static const customers = '/candidate/customers';
  static const products = '/candidate/products';
  static const orders = '/orders';

  static String order(String uuid) => '$orders/${Uri.encodeComponent(uuid)}';

  static String orderStatus(String uuid) => '${order(uuid)}/status';

  static ApiAuthMode authModeFor(String path) {
    final clean = Uri.parse(path).path;
    if (clean == login) return ApiAuthMode.login;
    if (clean == candidate || clean.startsWith('$candidate/')) {
      return ApiAuthMode.apiKey;
    }
    return ApiAuthMode.bearer;
  }
}
