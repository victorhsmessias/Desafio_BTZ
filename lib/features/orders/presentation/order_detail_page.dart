import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_shadows.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../app/widgets/minute_ticker.dart';
import '../../../app/widgets/notice_banner.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/presentation/session_notifier.dart';
import '../domain/order.dart';
import '../domain/order_detail.dart';
import '../domain/order_failures.dart';
import '../domain/order_item.dart';
import 'order_actions_notifier.dart';
import 'order_detail_notifier.dart';
import 'order_error_messages.dart';
import 'widgets/list_state_view.dart';
import 'widgets/orders_skeleton.dart';
import 'widgets/status_chip.dart';

/// Detalhe do pedido, lido do SQLite. Ao abrir, baixa o pedido com os itens
/// para o banco; depois disso ele abre offline.
class OrderDetailPage extends ConsumerWidget {
  const OrderDetailPage({super.key, required this.localId});

  final String localId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(orderDetailProvider(localId));
    final fetch = ref.watch(orderDetailFetchProvider(localId));
    final actions = ref.watch(orderActionsProvider(localId));
    final user = ref.watch(currentUserProvider);

    // Falha de enviar, faturar ou excluir: o repositório já gravou o estado
    // atual do servidor no banco (409/403); aqui só avisa.
    ref.listen(orderActionsProvider(localId), (previous, next) {
      if (!next.hasError || next.isLoading) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(orderErrorMessage(next.error!))));
    });

    // Com os itens em cache, a falha da rede não impede a tela: só avisa.
    ref.listen(detailRefreshFailedProvider(localId), (previous, next) {
      if (!next || previous == true) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Não foi possível atualizar. Mostrando o pedido salvo no '
              'aparelho.',
            ),
          ),
        );
    });

    final order = detail.value;
    final permissions = order == null || user == null
        ? null
        : OrderPermissions.of(order.order, user);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: MinuteTicker(
          builder: (context, now) =>
              _AppBarTitle(order: order?.order, now: now),
        ),
        actions: [
          if (permissions?.canDelete ?? false)
            PopupMenuButton<OrderAction>(
              tooltip: 'Mais opções',
              enabled: !actions.isLoading,
              onSelected: (_) => _delete(context, ref),
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: OrderAction.delete,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.delete_outline,
                      color: context.palette.noticeError.foreground,
                    ),
                    title: const Text('Excluir pedido'),
                  ),
                ),
              ],
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(color: context.palette.border),
        ),
      ),
      body: switch (detail) {
        AsyncValue(value: final OrderDetail value) => _DetailBody(
          detail: value,
          fetch: fetch,
          onRetry: ref.read(orderDetailFetchProvider(localId).notifier).retry,
        ),
        AsyncValue(hasError: true) => _CenteredState(
          icon: Icons.error_outline,
          tone: context.palette.syncConflict,
          title: 'Não foi possível abrir o pedido',
          message: 'Houve um erro ao ler o pedido salvo no aparelho.',
          action: OutlinedButton.icon(
            onPressed: () => ref.invalidate(orderDetailProvider(localId)),
            icon: const Icon(Icons.refresh),
            label: const Text('Tentar de novo'),
          ),
        ),
        AsyncValue(isLoading: true) => const _LoadingBody(),
        // Acabou de excluir: a tela está saindo.
        _ when actions.value == OrderAction.delete => const _LoadingBody(),
        // Não está no aparelho: espera a busca; se ela também não achar,
        // o pedido foi excluído.
        _ when fetch.isLoading => const _LoadingBody(),
        _ => _CenteredState(
          icon: Icons.search_off_rounded,
          tone: context.palette.statusSent,
          title: 'Pedido não encontrado',
          message:
              fetch.error is OrderNotFoundException ||
                  actions.error is OrderNotFoundException
              ? 'Ele pode ter sido excluído no servidor.'
              : 'Ele não está salvo no aparelho. Confira a conexão e tente '
                    'de novo.',
          action: FilledButton(
            onPressed: () =>
                context.canPop() ? context.pop() : context.go(AppRoutes.home),
            child: const Text('Voltar para a lista'),
          ),
        ),
      },
      bottomNavigationBar: order == null
          ? null
          : _ActionBar(
              order: order.order,
              permissions: permissions,
              busy: actions.isLoading,
              onEdit: () =>
                  context.push(AppRoutes.editOrderPath(order.order.localId)),
              onSend: () => _send(context, ref),
              onInvoice: () => _invoice(context, ref),
            ),
    );
  }

  Future<void> _send(BuildContext context, WidgetRef ref) async {
    final confirmed = await _confirm(
      context,
      title: 'Enviar pedido?',
      message:
          'Depois de enviado, o pedido não pode mais ser editado nem '
          'excluído.',
      action: 'Enviar',
    );
    if (!confirmed || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref.read(orderActionsProvider(localId).notifier).send();
    if (ok) _notify(messenger, 'Pedido enviado.');
  }

  Future<void> _invoice(BuildContext context, WidgetRef ref) async {
    final confirmed = await _confirm(
      context,
      title: 'Faturar pedido?',
      message: 'O pedido passa para faturado e não pode mais ser alterado.',
      action: 'Faturar',
    );
    if (!confirmed || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref.read(orderActionsProvider(localId).notifier).invoice();
    if (ok) _notify(messenger, 'Pedido faturado.');
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await _confirm(
      context,
      title: 'Excluir rascunho?',
      message: 'O pedido será excluído e não poderá ser recuperado.',
      action: 'Excluir',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref.read(orderActionsProvider(localId).notifier).delete();
    if (!ok || !context.mounted) return;
    _notify(messenger, 'Pedido excluído.');
    context.canPop() ? context.pop() : context.go(AppRoutes.home);
  }

  static void _notify(ScaffoldMessengerState messenger, String message) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String action,
    bool destructive = false,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            style: destructive
                ? TextButton.styleFrom(
                    foregroundColor: context.palette.noticeError.foreground,
                  )
                : null,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}

class _AppBarTitle extends StatelessWidget {
  const _AppBarTitle({required this.order, required this.now});

  final Order? order;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final order = this.order;
    final seller = order?.seller?.name;
    final subtitle = order == null
        ? null
        : [
            Formatters.created(order.createdAt, now),
            if (seller != null && seller.isNotEmpty) seller,
          ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Pedido', style: text.screenTitle),
        if (subtitle != null)
          Text(
            subtitle,
            style: text.caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({
    required this.detail,
    required this.fetch,
    required this.onRetry,
  });

  final OrderDetail detail;
  final AsyncValue<void> fetch;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final order = detail.order;
    final notes = order.notes?.trim() ?? '';
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.screen),
      children: [
        _CustomerCard(detail: detail),
        const SizedBox(height: AppSpacing.md),
        if (order.itemsLoaded)
          _ItemsCard(items: order.items, skuByProduct: detail.skuByProduct)
        else if (fetch.isLoading)
          const _ItemsLoading()
        else
          _ItemsError(onRetry: onRetry),
        if (notes.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          _NotesCard(notes: notes),
        ],
      ],
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({required this.detail});

  final OrderDetail detail;

  static const _iconBox = 48.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final palette = context.palette;
    final order = detail.order;
    final subtitle = [
      ?order.customer.document,
      ?detail.customerLocation,
    ].where((s) => s.isNotEmpty).join(' · ');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: _iconBox,
                    height: _iconBox,
                    decoration: BoxDecoration(
                      color: palette.statusSent.background,
                      borderRadius: BorderRadius.circular(AppRadius.button),
                    ),
                    child: Icon(
                      Icons.store_mall_directory_outlined,
                      color: palette.statusSent.foreground,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(order.customer.name, style: text.screenTitle),
                      if (subtitle.isNotEmpty)
                        Text(subtitle, style: text.caption),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            StatusChip(status: order.status),
          ],
        ),
      ),
    );
  }
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.items, required this.skuByProduct});

  final List<OrderItem> items;
  final Map<String, String> skuByProduct;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final units = items.fold<int>(0, (sum, i) => sum + i.quantity);
    final products = items.length == 1
        ? '1 produto'
        : '${items.length} produtos';

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text('Itens', style: text.screenTitle),
                  ),
                ),
                Text('$products · $units un.', style: text.caption),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Text('Pedido sem itens.', style: text.caption),
              ),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const Divider(),
              _ItemRow(item: items[i], sku: skuByProduct[items[i].productUuid]),
            ],
          ],
        ),
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, this.sku});

  final OrderItem item;
  final String? sku;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final quantity =
        '${item.quantity} × ${Formatters.cents(item.unitPriceCents)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.productName,
                  style: text.body.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  sku == null ? quantity : '$sku · $quantity',
                  style: text.caption,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Text(
            Formatters.cents(item.totalCents),
            style: text.body.copyWith(
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemsLoading extends StatelessWidget {
  const _ItemsLoading();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Carregando itens',
      excludeSemantics: true,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      SkeletonBar(
                        width: constraints.maxWidth * 0.5,
                        height: 14,
                      ),
                      const Spacer(),
                      SkeletonBar(
                        width: constraints.maxWidth * 0.2,
                        height: 14,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  SkeletonBar(width: constraints.maxWidth * 0.35, height: 10),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemsError extends StatelessWidget {
  const _ItemsError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const NoticeBanner(
          type: NoticeType.error,
          title: 'Não foi possível carregar os itens',
          message:
              'Os itens deste pedido ainda não estão salvos no aparelho. '
              'Confira a conexão e tente de novo.',
        ),
        const SizedBox(height: AppSpacing.md),
        OutlinedButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const Text('Tentar de novo'),
        ),
      ],
    );
  }
}

class _NotesCard extends StatelessWidget {
  const _NotesCard({required this.notes});

  final String notes;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text('OBSERVAÇÃO', style: text.sectionLabel),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(notes, style: text.body),
          ],
        ),
      ),
    );
  }
}

/// Rodapé fixo: total e as ações que o usuário pode fazer no pedido.
class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.order,
    required this.permissions,
    required this.busy,
    required this.onEdit,
    required this.onSend,
    required this.onInvoice,
  });

  final Order order;
  final OrderPermissions? permissions;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onSend;
  final VoidCallback onInvoice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final palette = context.palette;
    final permissions = this.permissions;
    final canEdit = permissions?.canEdit ?? false;
    final canSend = permissions?.canSend ?? false;
    final canInvoice = permissions?.canInvoice ?? false;

    Widget progressOr(IconData icon) => busy
        ? SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: scheme.onPrimary,
            ),
          )
        : Icon(icon);

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: palette.border)),
        boxShadow: AppShadows.raised(scheme.shadow),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.screen,
            vertical: AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Total',
                      style: text.body.copyWith(color: palette.textSecondary),
                    ),
                  ),
                  Text(Formatters.cents(order.totalCents), style: text.value),
                ],
              ),
              if (canEdit || canSend || canInvoice) ...[
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    if (canEdit)
                      Expanded(
                        flex: 2,
                        child: OutlinedButton.icon(
                          // Sem os itens no aparelho não dá para montar o
                          // formulário (eles chegam pela busca do detalhe).
                          onPressed: busy || !order.itemsLoaded ? null : onEdit,
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Editar'),
                        ),
                      ),
                    if (canEdit && (canSend || canInvoice))
                      const SizedBox(width: AppSpacing.md),
                    if (canSend)
                      Expanded(
                        flex: 3,
                        child: FilledButton.icon(
                          onPressed: busy ? null : onSend,
                          icon: progressOr(Icons.send_outlined),
                          label: const Text('Enviar pedido'),
                        ),
                      ),
                    if (canInvoice)
                      Expanded(
                        flex: 3,
                        child: FilledButton.icon(
                          onPressed: busy ? null : onInvoice,
                          icon: progressOr(Icons.receipt_long_outlined),
                          label: const Text('Faturar pedido'),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LoadingBody extends StatelessWidget {
  const _LoadingBody();

  @override
  Widget build(BuildContext context) => const Center(
    child: CircularProgressIndicator(semanticsLabel: 'Carregando pedido'),
  );
}

class _CenteredState extends StatelessWidget {
  const _CenteredState({
    required this.icon,
    required this.tone,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final ToneColors tone;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => ScrollableCenter(
    child: ListStateView(
      icon: icon,
      tone: tone,
      title: title,
      message: message,
      action: action,
    ),
  );
}
