import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_image.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/price.dart';
import '../../../core/widgets/states.dart';
import '../../catalog/domain/catalog_models.dart';
import '../application/merchant_providers.dart';
import '../data/merchant_repository.dart';
import '../domain/merchant_models.dart';

/// Merchant catalogue: search, stock filters, quick stock edits and "Add product".
class MerchantProductsScreen extends ConsumerStatefulWidget {
  const MerchantProductsScreen({super.key});

  @override
  ConsumerState<MerchantProductsScreen> createState() => _MerchantProductsScreenState();
}

class _MerchantProductsScreenState extends ConsumerState<MerchantProductsScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  MerchantProductQuery _query = const MerchantProductQuery();

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _query = MerchantProductQuery(search: v.trim(), filter: _query.filter));
    });
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(merchantProductsProvider(_query));
    return Scaffold(
      appBar: AppBar(
        titleSpacing: Space.md,
        title: TextField(
          controller: _search,
          onChanged: _onSearch,
          decoration: const InputDecoration(
            hintText: 'Search your catalogue',
            prefixIcon: Icon(Icons.search_rounded),
            isDense: true,
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('add-product'),
        onPressed: () => context.push('/merchant/products/new'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add product'),
      ),
      body: Column(
        children: [
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xxs),
              children: [
                for (final f in StockFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: Space.xs),
                    child: ChoiceChip(
                      label: Text(f.label),
                      selected: _query.filter == f,
                      onSelected: (_) =>
                          setState(() => _query = MerchantProductQuery(search: _query.search, filter: f)),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: async.when(
              skipLoadingOnRefresh: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(merchantProductsProvider(_query))),
              data: (page) {
                return RefreshIndicator(
                  onRefresh: () async {
                    try {
                      final _ = await ref.refresh(merchantProductsProvider(_query).future);
                    } catch (_) {}
                  },
                  child: page.items.isEmpty
                      ? ScrollableEmpty(
                          child: EmptyState(
                            icon: Icons.inventory_2_outlined,
                            title: _query.search.isEmpty && _query.filter == StockFilter.all
                                ? 'No products yet'
                                : 'No matching products',
                            message: _query.filter == StockFilter.all
                                ? 'Add your first product to start selling.'
                                : 'Try another filter.',
                          ),
                        )
                      : NotificationListener<ScrollNotification>(
                          onNotification: (n) {
                            if (n.metrics.extentAfter < 400) {
                              ref.read(merchantProductsProvider(_query).notifier).loadMore();
                            }
                            return false;
                          },
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(Space.md, Space.xs, Space.md, 96),
                            itemCount: page.items.length + 1,
                            separatorBuilder: (_, _) => const SizedBox(height: Space.xs),
                            itemBuilder: (_, i) => i == 0
                                ? Text('${page.total} product${page.total == 1 ? '' : 's'}', style: AppText.small)
                                : _ProductTile(product: page.items[i - 1], query: _query),
                          ),
                        ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductTile extends ConsumerWidget {
  const _ProductTile({required this.product, required this.query});
  final Product product;
  final MerchantProductQuery query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = product;
    return Card(
      child: InkWell(
        borderRadius: Radii.card,
        onTap: () => context.push('/merchant/products/${p.id}/edit'),
        child: Padding(
          padding: const EdgeInsets.all(Space.sm),
          child: Row(
            children: [
              SizedBox(
                width: 56,
                height: 56,
                child: AppImage(url: p.imageUrl, borderRadius: BorderRadius.circular(Radii.sm)),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      '${p.unitLabel} · ${p.categoryName}',
                      style: AppText.caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(formatPaise(p.pricePaise), style: AppText.label),
                        const SizedBox(width: Space.xs),
                        if (!p.isActive)
                          const Pill(
                            label: 'Hidden',
                            color: AppColors.inkSecondary,
                            background: AppColors.surfaceMuted,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              _StockButton(product: p, query: query),
            ],
          ),
        ),
      ),
    );
  }
}

class _StockButton extends ConsumerWidget {
  const _StockButton({required this.product, required this.query});
  final Product product;
  final MerchantProductQuery query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = product;
    final (label, fg, bg) = !p.inStock
        ? ('Out of stock', AppColors.danger, AppColors.dangerSoft)
        : p.isLowStock
        ? ('${p.stockQuantity} left', AppColors.warning, AppColors.warningSoft)
        : ('${p.stockQuantity} in stock', AppColors.success, AppColors.successSoft);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(Radii.pill),
      child: InkWell(
        key: Key('stock-${p.id}'),
        borderRadius: BorderRadius.circular(Radii.pill),
        onTap: () async {
          final updated = await showStockSheet(context, ref, p);
          if (updated != null) {
            ref.read(merchantProductsProvider(query).notifier).replace(updated);
            ref.invalidate(merchantAnalyticsProvider);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: AppText.caption.copyWith(color: fg, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 2),
              Icon(Icons.edit_outlined, size: 14, color: fg),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet to correct the stock count after a physical count or a delivery.
Future<Product?> showStockSheet(BuildContext context, WidgetRef ref, Product product) {
  return showModalBottomSheet<Product>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: _StockSheet(product: product),
    ),
  );
}

class _StockSheet extends ConsumerStatefulWidget {
  const _StockSheet({required this.product});
  final Product product;

  @override
  ConsumerState<_StockSheet> createState() => _StockSheetState();
}

class _StockSheetState extends ConsumerState<_StockSheet> {
  late final _controller = TextEditingController(text: '${widget.product.stockQuantity}');
  bool _saving = false;

  int get _value => int.tryParse(_controller.text) ?? 0;

  void _bump(int delta) {
    final next = (_value + delta).clamp(0, 100000);
    setState(() => _controller.text = '$next');
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final updated = await ref.read(merchantRepositoryProvider).setStock(widget.product.id, _value);
      if (mounted) Navigator.pop(context, updated);
    } on ApiException catch (e) {
      if (mounted) showAppSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Update stock', style: AppText.title),
            Text('${widget.product.name} · ${widget.product.unitLabel}', style: AppText.small),
            const SizedBox(height: Space.md),
            Row(
              children: [
                IconButton.outlined(onPressed: () => _bump(-1), icon: const Icon(Icons.remove_rounded)),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: TextField(
                    key: const Key('stock-field'),
                    controller: _controller,
                    textAlign: TextAlign.center,
                    style: AppText.title,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: Space.sm),
                IconButton.outlined(onPressed: () => _bump(1), icon: const Icon(Icons.add_rounded)),
              ],
            ),
            const SizedBox(height: Space.xs),
            Wrap(
              spacing: Space.xs,
              alignment: WrapAlignment.center,
              children: [
                for (final n in [5, 10, 25]) ActionChip(label: Text('+$n'), onPressed: () => _bump(n)),
              ],
            ),
            const SizedBox(height: Space.sm),
            const Text(
              'Customers\' pending orders already hold their stock, so this is the count available for new orders.',
              style: AppText.caption,
            ),
            const SizedBox(height: Space.md),
            PrimaryButton(
              key: const Key('save-stock'),
              label: 'Save stock',
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}
