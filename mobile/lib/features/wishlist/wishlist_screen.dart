import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_image.dart';
import '../../core/widgets/price.dart';
import '../../core/widgets/states.dart';
import '../cart/presentation/add_to_cart.dart';
import 'wishlist.dart';

class WishlistScreen extends ConsumerWidget {
  const WishlistScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(wishlistProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Wishlist')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(wishlistProvider)),
        data: (items) => items.isEmpty
            ? EmptyState(
                icon: Icons.favorite_border_rounded,
                title: 'Your wishlist is empty',
                message: 'Tap the heart on a product to save it for later.',
                actionLabel: 'Browse products',
                action: () => context.go('/home'),
              )
            : RefreshIndicator(
                onRefresh: () => ref.refresh(wishlistProvider.future),
                child: ListView.separated(
                  padding: const EdgeInsets.all(Space.md),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: Space.sm),
                  itemBuilder: (_, i) {
                    final p = items[i];
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => context.push('/product/${p.id}'),
                        child: Padding(
                          padding: const EdgeInsets.all(Space.sm),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(Radii.sm),
                                child: SizedBox(width: 72, height: 72, child: AppImage(url: p.imageUrl)),
                              ),
                              const SizedBox(width: Space.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(p.name, style: AppText.label, maxLines: 2, overflow: TextOverflow.ellipsis),
                                    Text('${p.unitLabel} · ${p.store.name}', style: AppText.caption),
                                    const SizedBox(height: 6),
                                    PriceTag(pricePaise: p.pricePaise, mrpPaise: p.mrpPaise),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  IconButton(
                                    tooltip: 'Remove from wishlist',
                                    icon: const Icon(Icons.favorite_rounded, color: AppColors.danger),
                                    onPressed: () => ref.read(wishlistProvider.notifier).toggle(p).catchError((Object e) {
                                      if (context.mounted) showAppSnack(context, errorMessage(e), error: true);
                                    }),
                                  ),
                                  AddToCartControl(product: p),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }
}
