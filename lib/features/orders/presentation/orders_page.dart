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
import '../../../app/widgets/offline_bar.dart';
import '../../../core/sync/connectivity.dart';
import '../../../core/sync/sync_notifier.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/domain/auth_user.dart';
import '../../auth/presentation/api_key_problem_notifier.dart';
import '../../auth/presentation/session_notifier.dart';
import '../domain/order.dart';
import 'order_conflict_notifier.dart';
import 'order_error_messages.dart';
import 'orders_list_entries.dart';
import 'orders_list_notifier.dart';
import 'pending_count_provider.dart';
import 'widgets/list_state_view.dart';
import 'widgets/load_more_footer.dart';
import 'widgets/order_card.dart';
import 'widgets/orders_header.dart';
import 'widgets/orders_skeleton.dart';
import 'widgets/sync_button.dart';
import 'widgets/user_avatar_menu.dart';

class OrdersPage extends ConsumerStatefulWidget {
  const OrdersPage({super.key});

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
    final conflicts = ref.read(conflictIdsProvider).value?.length ?? 0;
    final pending = (ref.read(pendingCountProvider).value ?? 0) + conflicts;
    if (pending > 0 && !await _confirmLogout(pending)) return;
    if (!mounted) return;
    setState(() => _leaving = true);
    await ref.read(sessionProvider.notifier).logout();
    if (mounted) setState(() => _leaving = false);
  }

  Future<bool> _confirmLogout(int pending) async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sair com pedidos pendentes?'),
        content: Text(
          '${pending == 1 ? '1 pedido ainda não foi enviado' : '$pending pedidos ainda não foram enviados'}. '
          'As mudanças ficam salvas neste aparelho e serão enviadas quando '
          'você entrar de novo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sair mesmo assim'),
          ),
        ],
      ),
    );
    return leave ?? false;
  }

  Future<void> _refresh() {
    if (!ref.read(onlineProvider)) ref.read(onlineProvider.notifier).recheck();
    return Future.wait([
      ref.read(syncProvider.notifier).syncNow(),
      _notifier.refresh(includeCatalog: true),
    ]);
  }

  void _syncPressed() {
    if (ref.read(onlineProvider)) {
      unawaited(_refresh());
      return;
    }
    ref.read(onlineProvider.notifier).recheck();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Sem conexão. A sincronização começa sozinha quando a internet '
            'voltar.',
          ),
        ),
      );
  }

  void _createOrder() => context.push(AppRoutes.newOrder);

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

  void _openOrder(Order order) => context.push(
    order.hasConflict
        ? AppRoutes.orderConflictPath(order.localId)
        : AppRoutes.orderDetailPath(order.localId),
  );

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final state = ref.watch(ordersListProvider);
    final apiKeyProblem = ref.watch(apiKeyProblemProvider);
    final online = ref.watch(onlineProvider);
    final pending = ref.watch(pendingCountProvider).value ?? 0;
    final conflicts = ref.watch(conflictIdsProvider).value ?? const <String>[];

    ref.listen(
      ordersListProvider.select(
        (s) => (error: s.refreshError, hasOrders: s.orders.isNotEmpty),
      ),
      (_, next) {
        final error = next.error;
        if (error == null) {
          _notifiedError = null;
          return;
        }
        if (!next.hasOrders || identical(error, _notifiedError)) return;
        _notifiedError = error;
        if (ref.read(onlineProvider)) _showRefreshFailed();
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
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SyncButton(
                  pending: pending,
                  syncing: ref.watch(syncProvider),
                  onPressed: _syncPressed,
                ),
                const SizedBox(width: AppSpacing.md),
                UserAvatarMenu(
                  user: user,
                  enabled: !_leaving,
                  onLogout: _logout,
                ),
              ],
            ),
            searchController: _search,
            onSearchChanged: _onSearchChanged,
            filter: state.filter,
            onFilterChanged: _notifier.setFilter,
            selectedCount: state.selectedCount,
          ),
          if (!online) OfflineBar.orders(pending: pending),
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
                message: 'O envio dos pedidos está pausado. $apiKeyProblemHint',
              ),
            ),
          if (conflicts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screen,
                AppSpacing.lg,
                AppSpacing.screen,
                0,
              ),
              child: NoticeBanner(
                type: NoticeType.error,
                icon: Icons.warning_amber_rounded,
                title: conflicts.length == 1
                    ? '1 pedido com conflito'
                    : '${conflicts.length} pedidos com conflito',
                message: 'Escolha qual versão manter para sincronizar',
                actionLabel: 'Resolver',
                onAction: () =>
                    context.push(AppRoutes.orderConflictPath(conflicts.first)),
              ),
            ),
          Expanded(child: _body(state, user, online: online)),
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

  Widget _body(OrdersListState state, AuthUser user, {required bool online}) {
    if (state.showSkeleton) return const OrdersSkeleton();

    final palette = context.palette;

    if (state.showFullError) {
      final error = state.refreshError!;
      final offline = isOfflineError(error);
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ScrollableCenter(
          child: ListStateView(
            icon: offline ? Icons.wifi_off_rounded : Icons.error_outline,
            tone: palette.syncConflict,
            title: 'Não foi possível carregar',
            message: offline
                ? 'Ainda não há pedidos salvos no aparelho. Confira a conexão '
                      'e tente de novo.'
                : orderErrorMessage(error),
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
        onRefresh: _refresh,
        child: ScrollableCenter(
          child: state.isFiltered
              ? ListStateView(
                  icon: Icons.search_off_rounded,
                  tone: palette.statusSent,
                  title: 'Nenhum pedido encontrado',
                  message: 'Tente outro nome, CNPJ ou filtro.',
                  action: state.query.trim().isEmpty
                      ? null
                      : _footer(state, online: online),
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
          onRefresh: _refresh,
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
              if (index == entries.length) {
                return _footer(state, online: online);
              }
              return switch (entries[index]) {
                DayHeaderEntry(:final label, :final isFirst) => _DayHeader(
                  label: label,
                  updated: isFirst && state.lastUpdatedAt != null
                      ? '${online ? 'Atualizado' : 'Última sincronização'} '
                            '${Formatters.elapsed(state.lastUpdatedAt!, now)}'
                      : null,
                ),
                OrderEntry(:final order) => Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: OrderCard(
                    order: order,
                    now: now,
                    showSeller: user.isAdmin,
                    onTap: () => _openOrder(order),
                  ),
                ),
              };
            },
          ),
        );
      },
    );
  }

  /// Montar o rodapé pede a próxima página. Com busca ativa o pedido é manual:
  /// com poucos resultados ele ficaria sempre visível e baixaria tudo.
  Widget _footer(OrdersListState state, {required bool online}) {
    if (!online) return const _OfflineFooter();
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

class _OfflineFooter extends StatelessWidget {
  const _OfflineFooter();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.lg,
      vertical: AppSpacing.sm,
    ),
    child: Text(
      'Mostrando os pedidos salvos no aparelho. Conecte-se para carregar mais.',
      style: Theme.of(context).textTheme.caption,
      textAlign: TextAlign.center,
    ),
  );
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
          if (updated != null)
            Flexible(
              flex: 3,
              child: Text(
                updated!,
                style: text.caption,
                textAlign: TextAlign.end,
              ),
            ),
        ],
      ),
    );
  }
}
