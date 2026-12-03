import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_image.dart';
import '../../../core/widgets/price.dart';
import '../../../core/widgets/states.dart';
import '../../cart/application/cart_controller.dart';
import '../../cart/presentation/add_to_cart.dart';
import '../../wishlist/wishlist.dart';
import '../application/catalog_providers.dart';
import '../domain/catalog_models.dart';
import 'widgets/catalog_widgets.dart';

class ProductDetailScreen extends ConsumerWidget {
  const ProductDetailScreen({super.key, required this.productId});
  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(productProvider(productId));
    return async.when(
      loading: () => Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(appBar: AppBar(), body: ErrorView(error: e, onRetry: () => ref.invalidate(productProvider(productId)))),
      data: (p) => _ProductView(product: p),
    );
  }
}

class _ProductView extends ConsumerStatefulWidget {
  const _ProductView({required this.product});
  final Product product;

  @override
  ConsumerState<_ProductView> createState() => _ProductViewState();
}

class _ProductViewState extends ConsumerState<_ProductView> {
  int _page = 0;

  Future<void> _toggleWishlist() async {
    try {
      await ref.read(wishlistProvider.notifier).toggle(widget.product);
    } catch (e) {
      if (mounted) showAppSnack(context, errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final wishlisted = ref.watch(isWishlistedProvider(p.id));
    final inCart = ref.watch(cartProvider.select((c) => c.value?.quantityOf(p.id) ?? 0));
    final images = p.images.isEmpty ? const <ProductImage?>[null] : p.images;

    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: wishlisted ? 'Remove from wishlist' : 'Add to wishlist',
            onPressed: _toggleWishlist,
            icon: Icon(wishlisted ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: wishlisted ? AppColors.danger : null),
          ),
          const CartIconButton(),
        ],
      ),
      body: ListView(
        children: [
          AspectRatio(
            aspectRatio: 1.2,
            child: Stack(
              children: [
                PageView.builder(
                  itemCount: images.length,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemBuilder: (_, i) {
                    final img = AppImage(url: images[i]?.url, fit: BoxFit.contain);
                    return Container(
                      color: AppColors.surface,
                      padding: const EdgeInsets.all(Space.md),
                      child: i == 0 ? Hero(tag: 'product-${p.id}', child: img) : img,
                    );
                  },
                ),
                if (images.length > 1)
                  Positioned(
                    bottom: Space.sm,
                    left: 0,
                    right: 0,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < images.length; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: i == _page ? 18 : 6,
                            height: 6,
                            decoration: BoxDecoration(color: i == _page ? AppColors.brand : AppColors.line, borderRadius: BorderRadius.circular(3)),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: () {
                    ref.read(selectedStoreIdProvider.notifier).select(p.store.id);
                    context.go('/home');
                  },
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.storefront_rounded, size: 16, color: AppColors.brand),
                    const SizedBox(width: 4),
                    Text(p.store.name, style: AppText.label.copyWith(color: AppColors.brand)),
                    const Icon(Icons.chevron_right_rounded, size: 16, color: AppColors.brand),
                  ]),
                ),
                const SizedBox(height: Space.xs),
                Text(p.name, style: AppText.title),
                const SizedBox(height: 4),
                Text('${p.unitLabel} · ${p.categoryName}', style: AppText.small),
                const SizedBox(height: Space.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    PriceTag(pricePaise: p.pricePaise, mrpPaise: p.mrpPaise, large: true),
                    if (p.discountPercent > 0) ...[const SizedBox(width: Space.xs), DiscountBadge(percent: p.discountPercent)],
                  ],
                ),
                if (p.mrpPaise > p.pricePaise)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('You save ${formatPaise(p.mrpPaise - p.pricePaise)} · Inclusive of all taxes',
                        style: AppText.caption.copyWith(color: AppColors.success)),
                  ),
                const SizedBox(height: Space.md),
                _StockLine(product: p),
                const SizedBox(height: Space.lg),
                if (p.description.isNotEmpty) ...[
                  const Text('About this item', style: AppText.headline),
                  const SizedBox(height: Space.xs),
                  Text(p.description, style: AppText.body.copyWith(color: AppColors.inkSecondary, height: 1.5)),
                  const SizedBox(height: Space.lg),
                ],
                Container(
                  padding: const EdgeInsets.all(Space.sm),
                  decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(Radii.sm)),
                  child: Row(children: [
                    const Icon(Icons.info_outline_rounded, size: 18, color: AppColors.inkSecondary),
                    const SizedBox(width: Space.xs),
                    Expanded(child: Text('Max ${p.maxPerOrder} per order. Stock is reserved for you only when you place the order.', style: AppText.caption)),
                  ]),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, Space.sm),
          decoration: const BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.line))),
          child: Row(
            children: [
              Expanded(
                child: inCart > 0
                    ? Text('$inCart in cart · ${formatPaise(p.pricePaise * inCart)}', style: AppText.bodyStrong)
                    : PriceTag(pricePaise: p.pricePaise, mrpPaise: p.mrpPaise),
              ),
              AddToCartControl(product: p, dense: false),
              if (inCart > 0) ...[
                const SizedBox(width: Space.xs),
                FilledButton(onPressed: () => context.push('/cart'), style: FilledButton.styleFrom(minimumSize: const Size(0, 40)), child: const Text('View cart')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StockLine extends StatelessWidget {
  const _StockLine({required this.product});
  final Product product;

  @override
  Widget build(BuildContext context) {
    final (icon, color, text) = !product.inStock
        ? (Icons.remove_shopping_cart_outlined, AppColors.danger, 'Out of stock')
        : product.isLowStock
            ? (Icons.warning_amber_rounded, AppColors.warning, 'Only ${product.stockQuantity} left — order soon')
            : (Icons.check_circle_outline_rounded, AppColors.success, 'In stock');
    return Row(children: [
      Icon(icon, size: 18, color: color),
      const SizedBox(width: 6),
      Text(text, style: AppText.label.copyWith(color: color)),
      if (!product.store.isOpen) ...[
        const SizedBox(width: Space.sm),
        const Pill(label: 'Store closed', color: AppColors.danger, background: AppColors.dangerSoft),
      ],
    ]);
  }
}
