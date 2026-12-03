import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/tokens.dart';
import '../../../../core/widgets/app_image.dart';
import '../../../../core/widgets/price.dart';
import '../../../../core/widgets/states.dart';
import '../../../cart/presentation/add_to_cart.dart';
import '../../domain/catalog_models.dart';

/// Grid card: square image, name, unit, price and add control.
class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.product});
  final Product product;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: Radii.card, side: const BorderSide(color: AppColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/product/${product.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1.15,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Opacity(opacity: product.inStock ? 1 : 0.45, child: Hero(tag: 'product-${product.id}', child: AppImage(url: product.imageUrl))),
                  if (product.discountPercent > 0) Positioned(left: Space.xs, top: Space.xs, child: DiscountBadge(percent: product.discountPercent)),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.sm, Space.xs, Space.sm, Space.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(product.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.label.copyWith(height: 1.3)),
                    const SizedBox(height: 2),
                    Text(product.unitLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.caption),
                    if (product.isLowStock)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text('Only ${product.stockQuantity} left', style: AppText.caption.copyWith(color: AppColors.warning, fontWeight: FontWeight.w600)),
                      ),
                    const Spacer(),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(child: PriceTag(pricePaise: product.pricePaise, mrpPaise: product.mrpPaise)),
                        AddToCartControl(product: product),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder card that mirrors [ProductCard]'s layout while loading.
class ProductCardSkeleton extends StatelessWidget {
  const ProductCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Pulse(
      child: Container(
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: Radii.card, border: Border.all(color: AppColors.line)),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(aspectRatio: 1.15, child: SkeletonBox(radius: 0)),
            Padding(
              padding: EdgeInsets.all(Space.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [SkeletonBox(width: 110), SizedBox(height: 6), SkeletonBox(width: 60, height: 10), SizedBox(height: 16), SkeletonBox(width: 50, height: 16)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Standard product grid delegate: 2 columns on phones, more on wider screens.
SliverGridDelegate productGridDelegate(double width) => SliverGridDelegateWithFixedCrossAxisCount(
  crossAxisCount: width >= 900 ? 5 : width >= 600 ? 3 : 2,
  mainAxisSpacing: Space.sm,
  crossAxisSpacing: Space.sm,
  mainAxisExtent: 268,
);
