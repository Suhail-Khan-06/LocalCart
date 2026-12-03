import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/tokens.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/price.dart';
import '../../../cart/application/cart_controller.dart';
import '../../application/catalog_providers.dart';
import '../../domain/catalog_models.dart';

IconData categoryIcon(String name) => switch (name) {
  'eco' => Icons.eco_outlined,
  'egg' => Icons.egg_outlined,
  'bakery' => Icons.bakery_dining_outlined,
  'grain' => Icons.rice_bowl_outlined,
  'cookie' => Icons.cookie_outlined,
  'coffee' => Icons.local_cafe_outlined,
  'cleaning' => Icons.cleaning_services_outlined,
  'spa' => Icons.spa_outlined,
  _ => Icons.category_outlined,
};

/// Horizontal category filter chips ("All" + each category).
class CategoryChips extends ConsumerWidget {
  const CategoryChips({super.key, required this.selected, required this.onSelected});
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.md),
        children: [
          _chip(label: 'All', icon: Icons.apps_rounded, isSelected: selected == null, onTap: () => onSelected(null)),
          for (final c in categories)
            _chip(label: c.name, icon: categoryIcon(c.icon), isSelected: selected == c.slug, onTap: () => onSelected(c.slug)),
        ],
      ),
    );
  }

  Widget _chip({required String label, required IconData icon, required bool isSelected, required VoidCallback onTap}) {
    return Padding(
      padding: const EdgeInsets.only(right: Space.xs),
      child: ChoiceChip(
        selected: isSelected,
        onSelected: (_) => onTap(),
        avatar: Icon(icon, size: 16, color: isSelected ? Colors.white : AppColors.inkSecondary),
        label: Text(label),
        labelStyle: AppText.label.copyWith(color: isSelected ? Colors.white : AppColors.ink),
      ),
    );
  }
}

/// Store header card on the home screen.
class StoreHeader extends StatelessWidget {
  const StoreHeader({super.key, required this.store, required this.onChange});
  final Store store;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (store.distanceKm != null) '${store.distanceKm!.toStringAsFixed(1)} km',
      '~${store.etaMinutes} min',
      '${store.productCount} items',
    ].join(' · ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.sm),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: AppColors.brandSoft, borderRadius: BorderRadius.circular(Radii.sm)),
              child: const Icon(Icons.storefront_rounded, color: AppColors.brand),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text(store.name, style: AppText.headline, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: Space.xs),
                      store.isOpen
                          ? const Pill(label: 'Open', color: AppColors.success, background: AppColors.successSoft)
                          : const Pill(label: 'Closed', color: AppColors.danger, background: AppColors.dangerSoft),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(meta, style: AppText.caption),
                  if (store.deliversToLocation == false)
                    Text('Outside delivery area for your address', style: AppText.caption.copyWith(color: AppColors.warning)),
                ],
              ),
            ),
            TextButton(onPressed: onChange, child: const Text('Change')),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet listing nearby stores.
Future<void> showStorePicker(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => Consumer(
      builder: (context, ref, _) {
        final stores = ref.watch(storesProvider).value ?? const <Store>[];
        final current = ref.watch(currentStoreProvider).value;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.xs),
                child: Text('Stores near you', style: AppText.title),
              ),
              for (final s in stores)
                ListTile(
                  leading: Icon(Icons.storefront_rounded, color: s.isOpen ? AppColors.brand : AppColors.inkTertiary),
                  title: Text(s.name),
                  subtitle: Text(
                    [
                      if (s.distanceKm != null) '${s.distanceKm!.toStringAsFixed(1)} km away',
                      s.isOpen ? 'Open' : 'Closed',
                      if (s.deliversToLocation == false) 'Doesn\'t deliver to you',
                    ].join(' · '),
                  ),
                  trailing: s.id == current?.id ? const Icon(Icons.check_circle_rounded, color: AppColors.brand) : null,
                  onTap: () {
                    ref.read(selectedStoreIdProvider.notifier).select(s.id);
                    Navigator.pop(context);
                  },
                ),
              const SizedBox(height: Space.md),
            ],
          ),
        );
      },
    ),
  );
}

/// Persistent "View cart" bar shown at the bottom of shopping screens.
class CartBar extends ConsumerWidget {
  const CartBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider).value;
    if (cart == null || cart.isEmpty) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.sm),
        child: Material(
          color: AppColors.brand,
          borderRadius: BorderRadius.circular(Radii.md),
          elevation: 3,
          shadowColor: AppColors.brandDark.withValues(alpha: 0.4),
          child: InkWell(
            key: const Key('cart-bar'),
            borderRadius: BorderRadius.circular(Radii.md),
            onTap: () => context.push('/cart'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
              child: Row(
                children: [
                  const Icon(Icons.shopping_bag_outlined, color: Colors.white),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${cart.itemCount} item${cart.itemCount == 1 ? '' : 's'} · ${formatPaise(cart.subtotalPaise)}',
                            style: AppText.label.copyWith(color: Colors.white)),
                        if (cart.store != null)
                          Text(cart.store!.name, style: AppText.caption.copyWith(color: Colors.white70), overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  Text('View cart', style: AppText.label.copyWith(color: Colors.white)),
                  const Icon(Icons.chevron_right_rounded, color: Colors.white),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// App bar action: cart icon with item-count badge.
class CartIconButton extends ConsumerWidget {
  const CartIconButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(cartProvider.select((c) => c.value?.itemCount ?? 0));
    return IconButton(
      tooltip: 'Cart',
      onPressed: () => context.push('/cart'),
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text('$count'),
        backgroundColor: AppColors.accent,
        textColor: AppColors.onAccent,
        child: const Icon(Icons.shopping_bag_outlined),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.sm),
      child: Row(children: [Expanded(child: Text(title, style: AppText.headline.copyWith(fontSize: 17))), ?trailing]),
    );
  }
}
