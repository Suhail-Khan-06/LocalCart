import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_image.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/states.dart';
import '../application/cart_controller.dart';
import '../domain/cart.dart';
import 'add_to_cart.dart';

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  @override
  void initState() {
    super.initState();
    // Re-validate prices and stock every time the cart opens.
    Future.microtask(() => ref.read(cartProvider.notifier).refresh().catchError((_) {}));
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Clear cart?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Clear')),
        ],
      ),
    );
    if (ok == true) await ref.read(cartProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(cartProvider);
    final cart = async.value;

    return Scaffold(
      appBar: AppBar(
        title: Text(cart?.store == null ? 'Cart' : 'Cart · ${cart!.store!.name}'),
        actions: [if (cart != null && !cart.isEmpty) TextButton(onPressed: _clear, child: const Text('Clear'))],
      ),
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(cartProvider)),
        data: (cart) => cart.isEmpty
            ? EmptyState(
                icon: Icons.shopping_bag_outlined,
                title: 'Your cart is empty',
                message: 'Add items from a store near you.',
                actionLabel: 'Start shopping',
                action: () => context.go('/home'),
              )
            : ListView(
                padding: const EdgeInsets.all(Space.md),
                children: [
                  if (cart.hasIssues)
                    _Banner(
                      color: AppColors.danger,
                      background: AppColors.dangerSoft,
                      icon: Icons.error_outline_rounded,
                      text: 'Some items changed since you added them. Update or remove them to continue.',
                    ),
                  if (cart.freeDeliveryRemainingPaise > 0)
                    _Banner(
                      color: AppColors.brandDark,
                      background: AppColors.brandSoft,
                      icon: Icons.local_shipping_outlined,
                      text: 'Add ${formatPaise(cart.freeDeliveryRemainingPaise)} more for free delivery',
                    )
                  else if (cart.freeDeliveryThresholdPaise > 0)
                    const _Banner(
                      color: AppColors.success,
                      background: AppColors.successSoft,
                      icon: Icons.celebration_outlined,
                      text: 'Yay! You get free delivery',
                    ),
                  Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < cart.items.length; i++) ...[
                          if (i > 0) const Divider(height: 1, indent: Space.md, endIndent: Space.md),
                          _CartRow(item: cart.items[i]),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.md),
                  BillSummary(subtotalPaise: cart.subtotalPaise, deliveryFeePaise: cart.deliveryFeePaise, totalPaise: cart.totalPaise),
                  const SizedBox(height: Space.xl),
                ],
              ),
      ),
      bottomNavigationBar: cart == null || cart.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.md, Space.xs, Space.md, Space.sm),
                child: PrimaryButton(
                  key: const Key('proceed-to-checkout'),
                  label: 'Proceed to checkout',
                  onPressed: cart.hasIssues ? null : () => context.push('/checkout'),
                  trailing: Text(formatPaise(cart.totalPaise)),
                ),
              ),
            ),
    );
  }
}

class _CartRow extends ConsumerWidget {
  const _CartRow({required this.item});
  final CartItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = item.product;
    return Padding(
      padding: const EdgeInsets.all(Space.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => context.push('/product/${p.id}'),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Radii.sm),
              child: SizedBox(width: 60, height: 60, child: AppImage(url: p.imageUrl)),
            ),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name, style: AppText.label, maxLines: 2, overflow: TextOverflow.ellipsis),
                Text('${p.unitLabel} · ${formatPaise(p.pricePaise)} each', style: AppText.caption),
                if (item.issue != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      item.issue == CartIssue.insufficientStock ? 'Only ${p.stockQuantity} available' : item.issue!.label,
                      style: AppText.caption.copyWith(color: AppColors.danger, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: Space.xs),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (item.issue == CartIssue.unavailable || item.issue == CartIssue.outOfStock)
                TextButton(onPressed: () => updateCartQuantity(context, ref, p, 0), child: const Text('Remove'))
              else
                QuantityStepper(
                  quantity: item.quantity,
                  dense: true,
                  max: p.purchasableLimit < item.quantity ? item.quantity : p.purchasableLimit,
                  onChanged: (q) => updateCartQuantity(context, ref, p, q),
                ),
              const SizedBox(height: 6),
              Text(formatPaise(item.lineTotalPaise), style: AppText.price.copyWith(fontSize: 14)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.color, required this.background, required this.icon, required this.text});
  final Color color;
  final Color background;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: Space.sm),
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xs + 2),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(Radii.sm)),
      child: Row(children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: Space.xs),
        Expanded(child: Text(text, style: AppText.label.copyWith(color: color))),
      ]),
    );
  }
}

/// Item total / delivery / grand total card (cart, checkout and order detail).
class BillSummary extends StatelessWidget {
  const BillSummary({super.key, required this.subtotalPaise, required this.deliveryFeePaise, required this.totalPaise, this.title = 'Bill details'});
  final int subtotalPaise;
  final int deliveryFeePaise;
  final int totalPaise;
  final String title;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String value, {TextStyle? style}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [Expanded(child: Text(label, style: style ?? AppText.small)), Text(value, style: style ?? AppText.small)]),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppText.headline),
            const SizedBox(height: Space.xs),
            row('Item total', formatPaise(subtotalPaise)),
            row('Delivery fee', deliveryFeePaise == 0 ? 'FREE' : formatPaise(deliveryFeePaise)),
            const Divider(height: Space.lg),
            row('To pay', formatPaise(totalPaise), style: AppText.bodyStrong),
          ],
        ),
      ),
    );
  }
}
