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
import '../../../core/sync/connectivity.dart';
import '../domain/conflict_reason.dart';
import '../domain/order_conflict.dart';
import '../domain/order_status.dart';
import 'order_conflict_notifier.dart';
import 'order_error_messages.dart';
import 'saved_snack_bar.dart';
import 'widgets/conflict_table.dart';
import 'widgets/list_state_view.dart';

class OrderConflictPage extends ConsumerWidget {
  const OrderConflictPage({super.key, required this.localId});

  final String localId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conflict = ref.watch(orderConflictProvider(localId));
    final actions = ref.watch(conflictActionsProvider(localId));

    ref.listen(conflictActionsProvider(localId), (_, next) {
      final error = next.error;
      if (error != null) {
        _show(ScaffoldMessenger.of(context), orderErrorMessage(error));
      }
    });

    final value = conflict.value;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Resolver conflito', style: text.screenTitle),
            if (value != null)
              Text(
                value.mine.customer.name,
                style: text.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(color: context.palette.border),
        ),
      ),
      body: switch (conflict) {
        AsyncValue(value: final OrderConflict value) => _ConflictBody(
          conflict: value,
        ),
        AsyncValue(hasError: true) => ScrollableCenter(
          child: ListStateView(
            icon: Icons.error_outline,
            tone: context.palette.syncConflict,
            title: 'Não foi possível abrir o conflito',
            message: 'Houve um erro ao ler o pedido salvo no aparelho.',
            action: OutlinedButton.icon(
              onPressed: () => ref.invalidate(orderConflictProvider(localId)),
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar de novo'),
            ),
          ),
        ),
        _ when conflict.isLoading || actions.isBusy || actions.resolved =>
          const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Carregando conflito',
            ),
          ),
        _ => ScrollableCenter(
          child: ListStateView(
            icon: Icons.check_circle_outline,
            tone: context.palette.syncSynced,
            title: 'Nada para resolver',
            message: 'Este pedido não está mais em conflito.',
            action: FilledButton(
              onPressed: () => _leave(context),
              child: const Text('Voltar'),
            ),
          ),
        ),
      },
      bottomNavigationBar: value == null
          ? null
          : _ActionBar(
              conflict: value,
              running: actions.running,
              onKeepMine: () => _keepMine(context, ref),
              onSaveAsDraft: () => _saveAsDraft(context, ref),
              onFix: () =>
                  context.pushReplacement(AppRoutes.editOrderPath(localId)),
              onUseServer: () => value.server == null
                  ? _discard(context, ref)
                  : _useServer(context, ref),
            ),
    );
  }

  static void _leave(BuildContext context) =>
      context.canPop() ? context.pop() : context.go(AppRoutes.home);

  static void _show(ScaffoldMessengerState messenger, String message) =>
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _keepMine(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref
        .read(conflictActionsProvider(localId).notifier)
        .keepMine();
    if (!ok || !context.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        savedSnackBar(
          context,
          online: ref.read(onlineProvider),
          onlineMessage: 'Enviando a sua versão.',
          offlineMessage:
              'Escolha salva no aparelho. Será enviada quando houver internet.',
        ),
      );
    _leave(context);
  }

  Future<void> _useServer(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref
        .read(conflictActionsProvider(localId).notifier)
        .useServer();
    if (!ok || !context.mounted) return;
    _show(messenger, 'Pedido atualizado com a versão do servidor.');
    _leave(context);
  }

  Future<void> _discard(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Descartar pedido?'),
        content: const Text(
          'A sua versão será apagada do aparelho e não poderá ser recuperada.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: context.palette.noticeError.foreground,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref
        .read(conflictActionsProvider(localId).notifier)
        .useServer();
    if (!ok || !context.mounted) return;
    _show(messenger, 'Pedido descartado.');
    context.go(AppRoutes.home);
  }

  Future<void> _saveAsDraft(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final newId = await ref
        .read(conflictActionsProvider(localId).notifier)
        .saveAsDraft();
    if (newId == null || !context.mounted) return;
    _show(messenger, 'Novo rascunho criado com a sua versão.');
    router.go(AppRoutes.home);
    router.push(AppRoutes.orderDetailPath(newId));
  }
}

({String title, String message}) _explain(OrderConflict conflict) =>
    switch (conflict.reason) {
      ConflictReason.stale => (
        title: 'Este pedido mudou no servidor',
        message: conflict.isDelete
            ? 'Ele foi alterado antes de a sua exclusão chegar. Confira a '
                  'versão atual antes de excluir.'
            : 'Ele foi alterado antes de a sua mudança chegar. Escolha qual '
                  'versão vale.',
      ),
      ConflictReason.statusBlocked => (
        title: switch (conflict.server?.status) {
          OrderStatus.sent => 'Este pedido já foi enviado',
          OrderStatus.invoiced => 'Este pedido já foi faturado',
          _ => 'O servidor não aceitou a sua mudança',
        },
        message: conflict.isDelete
            ? 'Ele não pode mais ser excluído.'
            : 'A sua mudança não pode mais ser aplicada nele. Salve a sua '
                  'versão como um novo rascunho ou fique com a do servidor.',
      ),
      ConflictReason.deleted => (
        title: 'Este pedido foi excluído no servidor',
        message: conflict.canSaveAsDraft
            ? 'A sua versão continua salva no aparelho. Salve como um novo '
                  'rascunho ou descarte.'
            : 'Os itens dele não estão no aparelho, então só dá para '
                  'descartar.',
      ),
      ConflictReason.invalid => (
        title: 'O servidor recusou este pedido',
        message: _validationMessages(conflict).join('\n'),
      ),
    };

List<String> _validationMessages(OrderConflict conflict) {
  final validation = conflict.validation;
  final items = conflict.mine.items;
  final messages = [
    ...validation.customer,
    for (final MapEntry(:key, :value) in validation.items.entries)
      for (final message in value)
        key < items.length ? '${items[key].productName}: $message' : message,
    ...validation.notes,
    ...validation.general,
  ];
  return messages.isEmpty
      ? [validation.message ?? 'Confira os dados do pedido.']
      : messages;
}

class _ConflictBody extends StatelessWidget {
  const _ConflictBody({required this.conflict});

  final OrderConflict conflict;

  @override
  Widget build(BuildContext context) {
    final explanation = _explain(conflict);
    final compare = conflict.server != null && !conflict.canFix;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.screen),
      children: [
        NoticeBanner(
          type: NoticeType.error,
          icon: Icons.warning_amber_rounded,
          title: explanation.title,
          message: explanation.message,
        ),
        const SizedBox(height: AppSpacing.md),
        if (compare) ...[
          const _DiffLegend(),
          const SizedBox(height: AppSpacing.md),
        ],
        MinuteTicker(
          builder: (context, now) =>
              ConflictTable(conflict: conflict, now: now, compare: compare),
        ),
      ],
    );
  }
}

class _DiffLegend extends StatelessWidget {
  const _DiffLegend();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: [
        Container(
          width: AppSpacing.lg,
          height: AppSpacing.lg,
          decoration: BoxDecoration(
            color: palette.diff,
            border: Border.all(
              color: palette.noticeWarning.border ?? palette.border,
            ),
            borderRadius: BorderRadius.circular(AppRadius.brandMark),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            'Campos diferentes entre as versões',
            style: Theme.of(context).textTheme.caption,
          ),
        ),
      ],
    );
  }
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.conflict,
    required this.running,
    required this.onKeepMine,
    required this.onSaveAsDraft,
    required this.onFix,
    required this.onUseServer,
  });

  final OrderConflict conflict;
  final ConflictAction? running;
  final VoidCallback onKeepMine;
  final VoidCallback onSaveAsDraft;
  final VoidCallback onFix;
  final VoidCallback onUseServer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final busy = running != null;
    final discards = conflict.server == null;

    Widget icon(ConflictAction action, IconData data, {Color? color}) =>
        running == action
        ? SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: color),
          )
        : Icon(data);

    final primary = conflict.canKeepMine
        ? FilledButton.icon(
            onPressed: busy ? null : onKeepMine,
            icon: icon(
              ConflictAction.keepMine,
              conflict.isDelete
                  ? Icons.delete_outline
                  : Icons.smartphone_outlined,
              color: scheme.onPrimary,
            ),
            label: Text(
              conflict.isDelete ? 'Excluir mesmo assim' : 'Manter a minha',
            ),
          )
        : conflict.canSaveAsDraft
        ? FilledButton.icon(
            onPressed: busy ? null : onSaveAsDraft,
            icon: icon(
              ConflictAction.saveAsDraft,
              Icons.note_add_outlined,
              color: scheme.onPrimary,
            ),
            label: const Text('Salvar como novo rascunho'),
          )
        : conflict.canFix
        ? FilledButton.icon(
            onPressed: busy ? null : onFix,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Corrigir pedido'),
          )
        : null;

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: context.palette.border)),
        boxShadow: AppShadows.raised(scheme.shadow),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.screen,
            vertical: AppSpacing.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (primary != null) ...[
                primary,
                const SizedBox(height: AppSpacing.md),
              ],
              OutlinedButton.icon(
                onPressed: busy ? null : onUseServer,
                icon: icon(
                  ConflictAction.useServer,
                  discards ? Icons.delete_outline : Icons.dns_outlined,
                ),
                label: Text(
                  discards ? 'Descartar pedido' : 'Usar a do servidor',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                _hint(conflict),
                style: Theme.of(context).textTheme.caption,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _hint(OrderConflict conflict) {
    if (conflict.server == null) {
      return 'Descartar apaga a sua versão deste aparelho.';
    }
    if (conflict.isDelete) {
      return conflict.canKeepMine
          ? 'Excluir mesmo assim apaga o pedido também no servidor. Usar a do '
                'servidor mantém o pedido.'
          : 'Usar a do servidor mantém o pedido.';
    }
    if (conflict.canSaveAsDraft) {
      return 'O novo rascunho leva cliente, itens e observação da sua versão. '
          'O pedido original fica como está no servidor.';
    }
    if (conflict.canKeepMine && conflict.statusOnly) {
      return 'Manter a minha envia só o novo status. Cliente, itens e '
          'observação ficam como estão no servidor.';
    }
    const useServer =
        'Usar a do servidor descarta suas alterações neste pedido.';
    return conflict.canKeepMine
        ? 'Manter a minha envia sua versão por cima da do servidor. $useServer'
        : useServer;
  }
}
