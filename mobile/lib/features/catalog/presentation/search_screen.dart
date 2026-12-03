import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/widgets/states.dart';
import '../application/catalog_providers.dart';
import '../domain/catalog_models.dart';
import 'widgets/catalog_widgets.dart';
import 'widgets/product_card.dart';

/// Search within the current store with category filter, sort and in-stock toggle.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  String _term = '';
  String? _category;
  ProductSort? _sort; // null = automatic (relevance while searching, popular otherwise)
  bool _inStockOnly = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Debounced so we query the API once the user pauses typing, not on every keystroke.
  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _term = value.trim());
    });
  }

  Future<void> _pickSort() async {
    final effective = _sort ?? (_term.isEmpty ? ProductSort.popular : ProductSort.relevance);
    final options = [if (_term.isNotEmpty) ProductSort.relevance, ...ProductSort.values.where((s) => s != ProductSort.relevance)];
    final picked = await showModalBottomSheet<ProductSort>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(padding: EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.xs), child: Text('Sort by', style: AppText.title)),
            RadioGroup<ProductSort>(
              groupValue: effective,
              onChanged: (v) => Navigator.pop(c, v),
              child: Column(children: [for (final s in options) RadioListTile<ProductSort>(value: s, title: Text(s.label))]),
            ),
          ],
        ),
      ),
    );
    if (picked != null) setState(() => _sort = picked);
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(currentStoreProvider).value;
    final width = MediaQuery.sizeOf(context).width;
    final sort = _sort ?? (_term.isEmpty ? ProductSort.popular : ProductSort.relevance);
    final query = ProductQuery(
      storeId: store?.id,
      search: _term.length >= 2 ? _term : null,
      category: _category,
      sort: sort == ProductSort.relevance && _term.length < 2 ? ProductSort.popular : sort,
      inStockOnly: _inStockOnly,
    );
    final results = store == null ? null : ref.watch(productListProvider(query));

    return Scaffold(
      appBar: AppBar(
        titleSpacing: Space.md,
        title: TextField(
          key: const Key('search-field'),
          controller: _controller,
          focusNode: _focus,
          onChanged: _onChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: store == null ? 'Search products' : 'Search in ${store.name}',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _controller.clear();
                      setState(() => _term = '');
                    },
                  ),
            isDense: true,
          ),
        ),
        actions: const [CartIconButton()],
      ),
      bottomNavigationBar: const CartBar(),
      body: Column(
        children: [
          const SizedBox(height: Space.xs),
          CategoryChips(selected: _category, onSelected: (c) => setState(() => _category = c)),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.md, Space.xs, Space.xs, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    results?.value == null ? ' ' : '${results!.value!.total} result${results.value!.total == 1 ? '' : 's'}',
                    style: AppText.small,
                  ),
                ),
                FilterChip(
                  label: const Text('In stock'),
                  selected: _inStockOnly,
                  onSelected: (v) => setState(() => _inStockOnly = v),
                ),
                TextButton.icon(onPressed: _pickSort, icon: const Icon(Icons.swap_vert_rounded, size: 18), label: Text(sort.label)),
              ],
            ),
          ),
          Expanded(
            child: results == null
                ? const Center(child: CircularProgressIndicator())
                : results.when(
                    loading: () => GridView.builder(
                      padding: const EdgeInsets.all(Space.md),
                      gridDelegate: productGridDelegate(width),
                      itemCount: 4,
                      itemBuilder: (_, _) => const ProductCardSkeleton(),
                    ),
                    error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(productListProvider(query))),
                    data: (state) {
                      if (state.items.isEmpty) {
                        return EmptyState(
                          icon: Icons.search_off_rounded,
                          title: _term.isEmpty ? 'No products' : 'No results for "$_term"',
                          message: 'Try a different word or remove filters.',
                        );
                      }
                      return NotificationListener<ScrollNotification>(
                        onNotification: (n) {
                          if (n.metrics.extentAfter < 500) ref.read(productListProvider(query).notifier).loadMore();
                          return false;
                        },
                        child: CustomScrollView(
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          slivers: [
                            SliverPadding(
                              padding: const EdgeInsets.all(Space.md),
                              sliver: SliverGrid(
                                gridDelegate: productGridDelegate(width),
                                delegate: SliverChildBuilderDelegate((_, i) => ProductCard(product: state.items[i]), childCount: state.items.length),
                              ),
                            ),
                            if (state.loadingMore)
                              const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.only(bottom: Space.lg), child: Center(child: CircularProgressIndicator()))),
                            if (state.loadMoreError != null)
                              SliverToBoxAdapter(
                                child: ErrorView(error: state.loadMoreError!, compact: true, onRetry: () => ref.read(productListProvider(query).notifier).loadMore()),
                              ),
                          ],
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
