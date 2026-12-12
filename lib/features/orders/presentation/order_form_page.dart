import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_shadows.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../app/widgets/notice_banner.dart';
import '../../../core/utils/formatters.dart';
import '../../catalog/presentation/product_unit_label.dart';
import '../domain/order.dart';
import '../domain/order_failures.dart';
import 'order_error_messages.dart';
import 'order_form_notifier.dart';
import 'order_form_state.dart';
import 'widgets/catalog_picker_sheet.dart';
import 'widgets/dashed_add_button.dart';
import 'widgets/list_state_view.dart';
import 'widgets/quantity_stepper.dart';

/// Novo pedido ([localId] `null`) ou edição de um rascunho.
class OrderFormPage extends ConsumerStatefulWidget {
  const OrderFormPage({super.key, this.localId});

  final String? localId;

  @override
  ConsumerState<OrderFormPage> createState() => _OrderFormPageState();
}

class _OrderFormPageState extends ConsumerState<OrderFormPage> {
  final _notes = TextEditingController();
  final _scroll = ScrollController();

  NotifierProvider<OrderFormNotifier, OrderFormState> get _provider =>
      orderFormProvider(widget.localId);

  OrderFormNotifier get _notifier => ref.read(_provider.notifier);

  @override
  void dispose() {
    _notes.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Ações

  Future<void> _pickCustomer(OrderFormState state) async {
    final customer = await showCustomerPicker(
      context,
      selectedUuid: state.customer?.uuid,
    );
    if (customer != null) _notifier.selectCustomer(customer);
  }

  Future<void> _pickProduct(OrderFormState state) async {
    final product = await showProductPicker(
      context,
      quantities: {for (final l in state.lines) l.productUuid: l.quantity},
    );
    if (product != null) _notifier.addProduct(product);
  }

  void _removeLine(String productUuid) {
    final removed = _notifier.removeLine(productUuid);
    if (removed == null) return;
    final (index, line) = removed;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${line.name} removido.'),
          action: SnackBarAction(
            label: 'Desfazer',
            onPressed: () => _notifier.restoreLine(index, line),
          ),
        ),
      );
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final messenger = ScaffoldMessenger.of(context);
    final savedId = await _notifier.submit();
    if (!mounted) return;
    if (savedId == null) {
      // Leva ao aviso de erro no topo.
      if (_scroll.hasClients) {
        await _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            widget.localId == null ? 'Pedido criado.' : 'Pedido atualizado.',
          ),
        ),
      );
    if (widget.localId == null) {
      context.pushReplacement(AppRoutes.orderDetailPath(savedId));
    } else {
      _leave();
    }
  }

  Future<void> _close() async {
    if (ref.read(_provider).dirty && !await _confirmDiscard()) return;
    if (mounted) _leave();
  }

  void _leave() =>
      context.canPop() ? context.pop() : context.go(AppRoutes.home);

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Descartar alterações?'),
        content: const Text('O que você preencheu neste pedido será perdido.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Continuar editando'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(_provider);

    // A observação vem do banco ao abrir (ou recarregar) a edição.
    ref.listen(_provider.select((s) => s.phase), (previous, next) {
      if (previous == OrderFormPhase.loading && next == OrderFormPhase.ready) {
        _notes.text = ref.read(_provider).notes;
      }
    });

    final editing = state.isEditing;
    final showForm =
        state.phase == OrderFormPhase.ready ||
        state.phase == OrderFormPhase.saving;

    return PopScope(
      canPop: !state.dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          leading: IconButton(
            tooltip: 'Fechar',
            icon: const Icon(Icons.close),
            onPressed: _close,
          ),
          title: _AppBarTitle(
            title: editing ? 'Editar pedido' : 'Novo pedido',
            subtitle: 'Rascunho',
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(color: context.palette.border),
          ),
        ),
        body: switch (state.phase) {
          OrderFormPhase.loading => const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Carregando pedido',
            ),
          ),
          OrderFormPhase.loadError => _StateBody(
            icon: Icons.error_outline,
            tone: context.palette.syncConflict,
            title: 'Não foi possível abrir o pedido',
            message: orderErrorMessage(state.loadError!),
            action: state.loadError is OrderNotFoundException
                ? FilledButton(
                    onPressed: () => context.go(AppRoutes.home),
                    child: const Text('Voltar para a lista'),
                  )
                : OutlinedButton.icon(
                    onPressed: _notifier.reload,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Tentar de novo'),
                  ),
          ),
          OrderFormPhase.notEditable => _StateBody(
            icon: Icons.lock_outline,
            tone: context.palette.statusSent,
            title: 'Este pedido não pode mais ser editado',
            message:
                'Só pedidos em rascunho podem ser editados. Ele já foi '
                'enviado ou faturado.',
            action: FilledButton(
              onPressed: _leave,
              child: const Text('Voltar ao pedido'),
            ),
          ),
          OrderFormPhase.ready || OrderFormPhase.saving => _FormBody(
            state: state,
            scroll: _scroll,
            notes: _notes,
            onPickCustomer: () => _pickCustomer(state),
            onPickProduct: () => _pickProduct(state),
            onQuantity: _notifier.setQuantity,
            onRemove: _removeLine,
            onNotes: _notifier.setNotes,
            onReload: _notifier.reload,
          ),
        },
        bottomNavigationBar: showForm
            ? _Footer(state: state, onSave: _save)
            : null,
      ),
    );
  }
}

class _AppBarTitle extends StatelessWidget {
  const _AppBarTitle({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: text.screenTitle),
        Text(subtitle, style: text.caption),
      ],
    );
  }
}

class _FormBody extends StatelessWidget {
  const _FormBody({
    required this.state,
    required this.scroll,
    required this.notes,
    required this.onPickCustomer,
    required this.onPickProduct,
    required this.onQuantity,
    required this.onRemove,
    required this.onNotes,
    required this.onReload,
  });

  final OrderFormState state;
  final ScrollController scroll;
  final TextEditingController notes;
  final VoidCallback onPickCustomer;
  final VoidCallback onPickProduct;
  final void Function(String productUuid, int quantity) onQuantity;
  final ValueChanged<String> onRemove;
  final ValueChanged<String> onNotes;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final errors = state.visibleErrors;
    final enabled = !state.isSaving;
    final submitError = state.submitError;

    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screen,
        AppSpacing.lg,
        AppSpacing.screen,
        AppSpacing.xl,
      ),
      children: [
        if (submitError != null) ...[
          _SubmitErrorNotice(error: submitError, onReload: onReload),
          const SizedBox(height: AppSpacing.lg),
        ],
        const _SectionLabel('Cliente'),
        _CustomerCard(
          customer: state.customer,
          location: state.customerLocation,
          hasError: errors.customer != null,
          onTap: enabled ? onPickCustomer : null,
        ),
        if (errors.customer != null) _FieldError(errors.customer!),
        const SizedBox(height: AppSpacing.xl),
        _SectionLabel(
          'Itens',
          trailing: Text(
            '${state.lines.length} de no máximo ${Order.maxItems}',
            style: text.caption,
          ),
        ),
        if (state.lines.isNotEmpty) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: Column(
                children: [
                  for (var i = 0; i < state.lines.length; i++) ...[
                    if (i > 0) const Divider(),
                    _LineRow(
                      line: state.lines[i],
                      error: errors.lines[state.lines[i].productUuid],
                      enabled: enabled,
                      onQuantity: (q) =>
                          onQuantity(state.lines[i].productUuid, q),
                      onRemove: () => onRemove(state.lines[i].productUuid),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        DashedAddButton(
          label: 'Adicionar produto',
          onPressed: enabled && state.canAddMore ? onPickProduct : null,
        ),
        if (errors.items != null) _FieldError(errors.items!),
        if (!state.canAddMore)
          _FieldHint(
            'O pedido chegou ao limite de ${Order.maxItems} produtos.',
          ),
        const SizedBox(height: AppSpacing.xl),
        const _SectionLabel('Observação'),
        TextField(
          controller: notes,
          enabled: enabled,
          minLines: 3,
          maxLines: 6,
          maxLength: Order.maxNotesLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: 'Ex.: entregar pela manhã',
            errorText: errors.notes,
          ),
          onChanged: onNotes,
        ),
      ],
    );
  }
}

class _SubmitErrorNotice extends StatelessWidget {
  const _SubmitErrorNotice({required this.error, required this.onReload});

  final Object error;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    // Só oferece recarregar se a versão do servidor já está no aparelho.
    final stale =
        error is OrderConflictException &&
        (error as OrderConflictException).kind ==
            OrderConflictKind.staleVersion &&
        (error as OrderConflictException).reloaded;
    final message = isOfflineError(error)
        ? 'Sem conexão. Nesta versão o pedido só é salvo com internet; o que '
              'você preencheu continua aqui.'
        : stale
        ? 'Este pedido foi alterado em outro lugar. Recarregue para ver a '
              'versão atual (suas alterações serão descartadas).'
        : orderErrorMessage(error);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NoticeBanner(
          type: NoticeType.error,
          title: 'Não foi possível salvar',
          message: message,
        ),
        if (stale) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: onReload,
            icon: const Icon(Icons.refresh),
            label: const Text('Recarregar pedido'),
          ),
        ],
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label, {this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.xs,
        bottom: AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(label.toUpperCase(), style: text.sectionLabel),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({
    required this.customer,
    required this.location,
    required this.hasError,
    required this.onTap,
  });

  final OrderCustomer? customer;
  final String? location;
  final bool hasError;
  final VoidCallback? onTap;

  static const _iconBox = 48.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final palette = context.palette;
    final customer = this.customer;
    final subtitle = customer == null
        ? 'Busque no catálogo salvo no aparelho'
        : [
            ?customer.document,
            ?location,
          ].where((s) => s.isNotEmpty).join(' · ');

    return Card(
      shape: hasError
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.card),
              side: BorderSide(color: scheme.error, width: 1.5),
            )
          : null,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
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
                    customer == null
                        ? Icons.person_search_outlined
                        : Icons.store_mall_directory_outlined,
                    color: palette.statusSent.foreground,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customer?.name ?? 'Escolher cliente',
                      style: text.item,
                    ),
                    if (subtitle.isNotEmpty)
                      Text(subtitle, style: text.caption),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              if (customer == null)
                Icon(Icons.chevron_right, color: palette.textSecondary)
              else
                ExcludeSemantics(
                  child: Text(
                    'Trocar',
                    style: text.labelLarge?.copyWith(color: scheme.primary),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.line,
    required this.error,
    required this.enabled,
    required this.onQuantity,
    required this.onRemove,
  });

  final OrderFormLine line;
  final String? error;
  final bool enabled;
  final ValueChanged<int> onQuantity;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final unit = line.unit;
    final price =
        '${Formatters.cents(line.unitPriceCents)}'
        '${unit == null ? '' : '/${unit.short}'}';
    final error = this.error;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  line.name,
                  style: text.body.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Text(
                Formatters.cents(line.totalCents),
                style: text.body.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  line.sku == null ? price : '${line.sku} · $price',
                  style: text.caption,
                ),
              ),
              QuantityStepper(
                value: line.quantity,
                productName: line.name,
                enabled: enabled,
                hasError: error != null,
                onChanged: onQuantity,
                onRemove: onRemove,
              ),
            ],
          ),
          if (error != null) _FieldError(error),
        ],
      ),
    );
  }
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm, left: AppSpacing.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, size: 16, color: scheme.error),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                message,
                style: text.caption.copyWith(color: scheme.error),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldHint extends StatelessWidget {
  const _FieldHint(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.sm, left: AppSpacing.xs),
    child: Text(message, style: Theme.of(context).textTheme.caption),
  );
}

class _Footer extends StatelessWidget {
  const _Footer({required this.state, required this.onSave});

  final OrderFormState state;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final palette = context.palette;
    final products = state.lines.length == 1
        ? '1 produto'
        : '${state.lines.length} produtos';
    final units = state.unitCount == 1
        ? '1 unidade'
        : '${state.unitCount} unidades';

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: palette.border)),
        boxShadow: AppShadows.raised(scheme.shadow),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screen,
            AppSpacing.lg,
            AppSpacing.screen,
            AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Total estimado',
                          style: text.body.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                        Text('$products · $units', style: text.caption),
                      ],
                    ),
                  ),
                  Text(Formatters.cents(state.totalCents), style: text.value),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                onPressed: state.isSaving ? null : onSave,
                icon: state.isSaving
                    ? SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.onPrimary,
                        ),
                      )
                    : const Icon(Icons.check),
                label: Text(state.isSaving ? 'Salvando…' : 'Salvar pedido'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StateBody extends StatelessWidget {
  const _StateBody({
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
