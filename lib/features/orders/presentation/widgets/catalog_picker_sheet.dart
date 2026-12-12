import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_palette.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../../catalog/domain/customer.dart';
import '../../../catalog/domain/product.dart';
import '../../../catalog/presentation/catalog_search_providers.dart';
import '../../../catalog/presentation/product_unit_label.dart';
import '../order_error_messages.dart';
import 'list_state_view.dart';

/// Abre a busca de clientes no catálogo em cache e devolve o escolhido.
Future<Customer?> showCustomerPicker(
  BuildContext context, {
  String? selectedUuid,
}) {
  return _showPicker<Customer>(
    context,
    CatalogPickerSheet<Customer>(
      title: 'Escolher cliente',
      searchHint: 'Buscar por nome ou CNPJ',
      results: customerSearchProvider.call,
      onRetry: (ref, query) => ref.invalidate(customerSearchProvider(query)),
      emptySearchTitle: 'Nenhum cliente encontrado',
      emptyCatalogTitle: 'Nenhum cliente no aparelho',
      itemBuilder: (context, customer) => _CustomerTile(
        customer: customer,
        selected: customer.uuid == selectedUuid,
      ),
    ),
  );
}

/// Abre a busca de produtos ativos no catálogo em cache e devolve o
/// escolhido. [quantities] marca os que já estão no pedido.
Future<Product?> showProductPicker(
  BuildContext context, {
  Map<String, int> quantities = const {},
}) {
  return _showPicker<Product>(
    context,
    CatalogPickerSheet<Product>(
      title: 'Adicionar produto',
      searchHint: 'Buscar por nome ou SKU',
      results: activeProductSearchProvider.call,
      onRetry: (ref, query) =>
          ref.invalidate(activeProductSearchProvider(query)),
      emptySearchTitle: 'Nenhum produto encontrado',
      emptyCatalogTitle: 'Nenhum produto ativo no aparelho',
      itemBuilder: (context, product) =>
          _ProductTile(product: product, quantity: quantities[product.uuid]),
    ),
  );
}

Future<T?> _showPicker<T>(BuildContext context, Widget sheet) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => FractionallySizedBox(heightFactor: 0.9, child: sheet),
  );
}

/// Busca em uma lista do catálogo em cache, com os estados de carregando,
/// erro e vazio. Tocar em um item fecha a folha devolvendo o item.
class CatalogPickerSheet<T> extends ConsumerStatefulWidget {
  const CatalogPickerSheet({
    super.key,
    required this.title,
    required this.searchHint,
    required this.results,
    required this.onRetry,
    required this.emptySearchTitle,
    required this.emptyCatalogTitle,
    required this.itemBuilder,
  });

  final String title;
  final String searchHint;
  final ProviderListenable<AsyncValue<List<T>>> Function(String query) results;
  final void Function(WidgetRef ref, String query) onRetry;
  final String emptySearchTitle;
  final String emptyCatalogTitle;
  final Widget Function(BuildContext context, T item) itemBuilder;

  @override
  ConsumerState<CatalogPickerSheet<T>> createState() =>
      _CatalogPickerSheetState<T>();
}

class _CatalogPickerSheetState<T> extends ConsumerState<CatalogPickerSheet<T>> {
  final _search = TextEditingController();
  String _query = '';

  /// Último resultado, para a lista não piscar enquanto a nova busca roda.
  List<T>? _last;

  bool _downloading = false;
  String? _downloadError;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _download() async {
    setState(() {
      _downloading = true;
      _downloadError = null;
    });
    try {
      await ref.read(catalogRepositoryProvider).refresh();
    } catch (error) {
      if (mounted) setState(() => _downloadError = catalogErrorMessage(error));
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final results = ref.watch(widget.results(_query));
    final items = results.value ?? _last;
    if (results.hasValue) _last = results.value;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screen),
            child: Text(widget.title, style: text.screenTitle),
          ),
          const SizedBox(height: AppSpacing.md),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screen),
            child: TextField(
              controller: _search,
              autofocus: false,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: widget.searchHint,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Limpar busca',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Expanded(child: _body(results, items)),
        ],
      ),
    );
  }

  Widget _body(AsyncValue<List<T>> results, List<T>? items) {
    final palette = context.palette;
    if (items == null) {
      if (results.hasError) {
        return ScrollableCenter(
          child: ListStateView(
            icon: Icons.error_outline,
            tone: palette.syncConflict,
            title: 'Não foi possível ler o catálogo',
            message: 'Houve um erro ao ler os dados salvos no aparelho.',
            action: OutlinedButton.icon(
              onPressed: () => widget.onRetry(ref, _query),
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar de novo'),
            ),
          ),
        );
      }
      return const Center(
        child: CircularProgressIndicator(semanticsLabel: 'Carregando'),
      );
    }

    if (items.isEmpty) {
      final searching = _query.trim().isNotEmpty;
      return ScrollableCenter(
        child: ListStateView(
          icon: searching
              ? Icons.search_off_rounded
              : Icons.inventory_2_outlined,
          tone: palette.statusSent,
          title: searching ? widget.emptySearchTitle : widget.emptyCatalogTitle,
          message: searching
              ? 'Tente outro termo de busca.'
              : _downloadError ??
                    'O catálogo ainda não foi baixado. Conecte-se à internet '
                        'e baixe para escolher offline depois.',
          action: searching
              ? null
              : FilledButton.icon(
                  onPressed: _downloading ? null : _download,
                  icon: _downloading
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_rounded),
                  label: const Text('Baixar catálogo'),
                ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      itemCount: items.length,
      separatorBuilder: (_, _) => const Divider(indent: AppSpacing.screen),
      itemBuilder: (context, index) =>
          widget.itemBuilder(context, items[index]),
    );
  }
}

class _CustomerTile extends StatelessWidget {
  const _CustomerTile({required this.customer, required this.selected});

  final Customer customer;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final palette = context.palette;
    final scheme = Theme.of(context).colorScheme;
    final location = [
      customer.city,
      customer.state,
    ].where((s) => s.isNotEmpty).join(', ');
    return ListTile(
      selected: selected,
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.screen),
      title: Text(customer.name, style: text.item),
      subtitle: Text(
        [customer.document, location].where((s) => s.isNotEmpty).join(' · '),
        style: text.caption,
      ),
      trailing: selected
          ? Icon(Icons.check_circle, color: scheme.primary)
          : Icon(Icons.chevron_right, color: palette.textSecondary),
      onTap: () => Navigator.of(context).pop(customer),
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({required this.product, this.quantity});

  final Product product;

  /// Quantidade já no pedido, se houver.
  final int? quantity;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final price =
        '${Formatters.cents(product.priceCents)}/${product.unit.short}';
    final quantity = this.quantity;
    final tile = ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.screen),
      title: Text(product.name, style: text.item),
      subtitle: Text('${product.sku} · $price', style: text.caption),
      trailing: quantity == null
          ? Icon(Icons.add_circle_outline, color: scheme.primary)
          : Text(
              'No pedido: $quantity',
              style: text.caption.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
      onTap: () => Navigator.of(context).pop(product),
    );
    if (quantity == null) return tile;
    return Semantics(hint: 'Toque para somar 1 à quantidade', child: tile);
  }
}
