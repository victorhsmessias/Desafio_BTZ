import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../app/widgets/minute_ticker.dart';
import '../../../app/widgets/notice_banner.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/domain/auth_user.dart';
import '../../auth/presentation/api_key_problem_notifier.dart';
import '../../auth/presentation/session_notifier.dart';
import 'orders_list_entries.dart';
import 'orders_list_notifier.dart';
import 'widgets/list_state_view.dart';
import 'widgets/load_more_footer.dart';
import 'widgets/order_card.dart';
import 'widgets/orders_header.dart';
import 'widgets/orders_skeleton.dart';
import 'widgets/user_avatar_menu.dart';

/// Home: lista de pedidos (R3), lida do SQLite.
class OrdersPage extends ConsumerStatefulWidget {
  const OrdersPage({super.key});

  /// Espaço no fim da lista para o FAB não cobrir o último card.
  static const _fabClearance = 96.0;

  @override
  ConsumerState<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends ConsumerState<OrdersPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  bool _leaving = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  OrdersListNotifier get _notifier => ref.read(ordersListProvider.notifier);

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => _notifier.setQuery(value),
    );
  }

  Future<void> _logout() async {
    setState(() => _leaving = true);
    await ref.read(sessionProvider.notifier).logout();
    if (mounted) setState(() => _leaving = false);
  }

  // Fase 4: abre o formulário de novo pedido.
  void _createOrder() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Criação de pedidos em breve.')),
      );
  }

  /// Erro de refresh já avisado (o mesmo erro não gera dois snackbars).
  Object? _notifiedError;

  void _showRefreshFailed() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível atualizar. Mostrando os pedidos salvos no '
            'aparelho.',
          ),
        ),
      );
  }

  void _openOrder(String localId) =>
      context.push(AppRoutes.orderDetailPath(localId));

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final state = ref.watch(ordersListProvider);
    final apiKeyProblem = ref.watch(apiKeyProblemProvider);

    // Escuta o erro e a presença de pedidos juntos: a rede pode falhar antes
    // de o banco responder, e o aviso só vale quando há pedidos salvos.
    ref.listen(
      ordersListProvider.select(
        (s) => (error: s.refreshError, hasOrders: s.orders.isNotEmpty),
      ),
      (_, next) {
        final error = next.error;
        if (error == null) {
          _notifiedError = null; // novo refresh: pode avisar de novo
          return;
        }
        if (!next.hasOrders || identical(error, _notifiedError)) return;
        _notifiedError = error;
        _showRefreshFailed();
      },
    );

    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final showFab =
        !state.showSkeleton && !(state.showEmpty && !state.isFiltered);

    return Scaffold(
      body: Column(
        children: [
          OrdersHeader(
            title: user.isAdmin ? 'Pedidos' : 'Meus pedidos',
            trailing: UserAvatarMenu(
              user: user,
              enabled: !_leaving,
              onLogout: _logout,
            ),
            searchController: _search,
            onSearchChanged: _onSearchChanged,
            filter: state.filter,
            onFilterChanged: _notifier.setFilter,
            selectedCount: state.total,
          ),
          if (apiKeyProblem)
            const Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.screen,
                AppSpacing.lg,
                AppSpacing.screen,
                0,
              ),
              child: NoticeBanner(
                type: NoticeType.warning,
                title: 'Chave da API inválida ou vencida',
                message: apiKeyProblemHint,
              ),
            ),
          Expanded(child: _body(state, user)),
        ],
      ),
      floatingActionButton: showFab
          ? FloatingActionButton.extended(
              onPressed: _createOrder,
              icon: const Icon(Icons.add),
              label: const Text('Novo pedido'),
            )
          : null,
    );
  }

  Widget _body(OrdersListState state, AuthUser user) {
    if (state.showSkeleton) return const OrdersSkeleton();

    Future<void> onRefresh() => _notifier.refresh(includeCatalog: true);
    final palette = context.palette;

    if (state.showFullError) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ScrollableCenter(
          child: ListStateView(
            icon: Icons.wifi_off_rounded,
            tone: palette.syncConflict,
            title: 'Não foi possível carregar',
            message:
                'Ainda não há pedidos salvos no aparelho. Confira a conexão '
                'e tente de novo.',
            action: OutlinedButton.icon(
              onPressed: _notifier.refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar de novo'),
            ),
          ),
        ),
      );
    }

    if (state.showEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ScrollableCenter(
          child: state.isFiltered
              ? ListStateView(
                  icon: Icons.search_off_rounded,
                  tone: palette.statusSent,
                  title: 'Nenhum pedido encontrado',
                  message: 'Tente outro nome, CNPJ ou filtro.',
                )
              : ListStateView(
                  icon: Icons.inventory_2_outlined,
                  tone: palette.statusSent,
                  title: 'Nenhum pedido ainda',
                  message:
                      'Os pedidos que você criar aparecem aqui, mesmo sem '
                      'internet.',
                  action: FilledButton.icon(
                    onPressed: _createOrder,
                    icon: const Icon(Icons.add),
                    label: const Text('Criar primeiro pedido'),
                  ),
                ),
        ),
      );
    }

    return MinuteTicker(
      builder: (context, now) {
        final entries = groupOrdersByDay(state.orders, now);
        return RefreshIndicator(
          onRefresh: onRefresh,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screen,
              AppSpacing.sm,
              AppSpacing.screen,
              OrdersPage._fabClearance,
            ),
            itemCount: entries.length + 1,
            itemBuilder: (context, index) {
              if (index == entries.length) return _footer(state);
              return switch (entries[index]) {
                DayHeaderEntry(:final label, :final isFirst) => _DayHeader(
                  label: label,
                  updated: isFirst && state.lastUpdatedAt != null
                      ? Formatters.elapsed(state.lastUpdatedAt!, now)
                      : null,
                ),
                OrderEntry(:final order) => Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: OrderCard(
                    order: order,
                    now: now,
                    showSeller: user.isAdmin,
                    onTap: () => _openOrder(order.localId),
                  ),
                ),
              };
            },
          ),
        );
      },
    );
  }

  /// Rodapé da lista. Construí-lo quer dizer que o fim da lista está perto
  /// (o `ListView` só monta o que está na tela ou logo depois): é a hora de
  /// pedir a próxima página. Também cobre a lista curta que não rola.
  ///
  /// Com busca ativa, a próxima página só vem quando o vendedor pede: com
  /// poucos resultados o rodapé ficaria sempre visível e baixaria todas as
  /// páginas em sequência.
  Widget _footer(OrdersListState state) {
    if (state.loadMoreError != null) {
      return LoadMoreFooter.error(
        failedPage: state.page + 1,
        onRetry: _notifier.retryLoadMore,
      );
    }
    if (state.canLoadMore && state.query.trim().isNotEmpty) {
      return LoadMoreFooter.manual(onLoadMore: _notifier.loadMore);
    }
    if (state.canLoadMore) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_notifier.loadMore());
      });
    }
    if (state.isLoadingMore || state.canLoadMore) {
      return const LoadMoreFooter.loading();
    }
    return const SizedBox.shrink();
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.label, this.updated});

  final String label;
  final String? updated;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(label.toUpperCase(), style: text.sectionLabel),
            ),
          ),
          if (updated != null) Text('Atualizado $updated', style: text.caption),
        ],
      ),
    );
  }
}
