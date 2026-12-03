import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/states.dart';
import '../../catalog/domain/catalog_models.dart';
import '../application/cart_controller.dart';

/// Changes a product's cart quantity, handling the single-store rule and stock errors.
Future<void> updateCartQuantity(BuildContext context, WidgetRef ref, Product product, int quantity) async {
  final controller = ref.read(cartProvider.notifier);
  try {
    await controller.setQuantity(product.id, quantity);
    unawaited(HapticFeedback.selectionClick());
  } on ApiException catch (e) {
    if (!context.mounted) return;
    if (e.code == 'CART_STORE_CONFLICT') {
      final replace = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Start a new cart?'),
          content: Text('Your cart has items from another store. Clear it and add ${product.name} from ${product.store.name}?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep cart')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Start new cart')),
          ],
        ),
      );
      if (replace == true) {
        try {
          await controller.setQuantity(product.id, quantity, replaceCart: true);
        } on ApiException catch (e2) {
          if (context.mounted) showAppSnack(context, e2.message, error: true);
        }
      }
      return;
    }
    showAppSnack(context, e.message, error: true);
  }
}

/// Compact "− 2 +" stepper used on cards, product page and cart rows.
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({super.key, required this.quantity, required this.onChanged, this.max = 99, this.dense = false});

  final int quantity;
  final ValueChanged<int> onChanged;
  final int max;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final h = dense ? 32.0 : 40.0;
    final atMax = quantity >= max;
    return Container(
      height: h,
      decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(Radii.sm)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepButton(icon: quantity == 1 ? Icons.delete_outline_rounded : Icons.remove_rounded, size: h, tooltip: 'Decrease', onTap: () => onChanged(quantity - 1)),
          ConstrainedBox(
            constraints: BoxConstraints(minWidth: dense ? 20 : 28),
            child: Text(
              '$quantity',
              textAlign: TextAlign.center,
              style: AppText.label.copyWith(color: Colors.white, fontSize: dense ? 13 : 15, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          _StepButton(icon: Icons.add_rounded, size: h, tooltip: atMax ? 'Maximum reached' : 'Increase', onTap: atMax ? null : () => onChanged(quantity + 1)),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.size, required this.tooltip, this.onTap});
  final IconData icon;
  final double size;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.sm),
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: size * 0.45, color: onTap == null ? Colors.white54 : Colors.white),
        ),
      ),
    );
  }
}

/// "ADD" button that turns into a stepper once the product is in the cart.
class AddToCartControl extends ConsumerWidget {
  const AddToCartControl({super.key, required this.product, this.dense = true});
  final Product product;
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final qty = ref.watch(cartProvider.select((c) => c.value?.quantityOf(product.id) ?? 0));
    if (!product.inStock) {
      return Container(
        height: dense ? 32 : 40,
        padding: const EdgeInsets.symmetric(horizontal: Space.sm),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(Radii.sm)),
        child: Text('Sold out', style: AppText.caption.copyWith(fontWeight: FontWeight.w600)),
      );
    }
    if (qty == 0) {
      return SizedBox(
        height: dense ? 32 : 40,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: Size(dense ? 64 : 88, dense ? 32 : 40),
            padding: const EdgeInsets.symmetric(horizontal: Space.sm),
            foregroundColor: AppColors.brand,
            side: const BorderSide(color: AppColors.brand, width: 1.2),
            backgroundColor: AppColors.brandSoft,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
            textStyle: AppText.label.copyWith(fontWeight: FontWeight.w700),
          ),
          onPressed: () => updateCartQuantity(context, ref, product, 1),
          child: const Text('ADD'),
        ),
      );
    }
    return QuantityStepper(
      quantity: qty,
      dense: dense,
      max: product.purchasableLimit,
      onChanged: (q) => updateCartQuantity(context, ref, product, q),
    );
  }
}
