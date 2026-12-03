import '../../../core/utils/json.dart';
import '../../catalog/domain/catalog_models.dart';

enum CartIssue {
  unavailable('No longer available'),
  outOfStock('Out of stock'),
  insufficientStock('Not enough stock'),
  exceedsMaxPerOrder('Over the per-order limit');

  const CartIssue(this.label);
  final String label;

  static CartIssue? parse(Object? v) => switch (v) {
    'unavailable' => unavailable,
    'out_of_stock' => outOfStock,
    'insufficient_stock' => insufficientStock,
    'exceeds_max_per_order' => exceedsMaxPerOrder,
    _ => null,
  };
}

class CartItem {
  const CartItem({required this.product, required this.quantity, required this.lineTotalPaise, this.issue});
  final Product product;
  final int quantity;
  final int lineTotalPaise;
  final CartIssue? issue;

  factory CartItem.fromJson(Json j) => CartItem(
    product: Product.fromJson(asJson(j['product'])),
    quantity: j['quantity'] as int,
    lineTotalPaise: j['line_total_paise'] as int,
    issue: CartIssue.parse(j['issue']),
  );
}

/// The server-computed cart. Totals are authoritative — the app never adds prices itself.
class Cart {
  const Cart({
    required this.items,
    required this.itemCount,
    required this.subtotalPaise,
    required this.deliveryFeePaise,
    required this.totalPaise,
    required this.freeDeliveryThresholdPaise,
    required this.freeDeliveryRemainingPaise,
    required this.hasIssues,
    this.store,
  });

  static const empty = Cart(
    items: [],
    itemCount: 0,
    subtotalPaise: 0,
    deliveryFeePaise: 0,
    totalPaise: 0,
    freeDeliveryThresholdPaise: 0,
    freeDeliveryRemainingPaise: 0,
    hasIssues: false,
  );

  final StoreRef? store;
  final List<CartItem> items;
  final int itemCount;
  final int subtotalPaise;
  final int deliveryFeePaise;
  final int totalPaise;
  final int freeDeliveryThresholdPaise;
  final int freeDeliveryRemainingPaise;
  final bool hasIssues;

  bool get isEmpty => items.isEmpty;
  int quantityOf(String productId) => items.where((i) => i.product.id == productId).firstOrNull?.quantity ?? 0;

  factory Cart.fromJson(Json j) => Cart(
    store: j['merchant'] == null ? null : StoreRef.fromJson(asJson(j['merchant'])),
    items: asJsonList(j['items']).map(CartItem.fromJson).toList(),
    itemCount: j['item_count'] as int,
    subtotalPaise: j['subtotal_paise'] as int,
    deliveryFeePaise: j['delivery_fee_paise'] as int,
    totalPaise: j['total_paise'] as int,
    freeDeliveryThresholdPaise: j['free_delivery_threshold_paise'] as int? ?? 0,
    freeDeliveryRemainingPaise: j['free_delivery_remaining_paise'] as int? ?? 0,
    hasIssues: j['has_issues'] as bool? ?? false,
  );

  /// Optimistic local copy with one quantity changed (server response replaces it moments later).
  Cart withQuantity(String productId, int quantity) {
    final updated = [
      for (final i in items)
        if (i.product.id != productId) i else if (quantity > 0) CartItem(product: i.product, quantity: quantity, lineTotalPaise: i.product.pricePaise * quantity, issue: i.issue),
    ];
    final subtotal = updated.fold<int>(0, (s, i) => s + i.lineTotalPaise);
    return Cart(
      store: updated.isEmpty ? null : store,
      items: updated,
      itemCount: updated.fold<int>(0, (s, i) => s + i.quantity),
      subtotalPaise: subtotal,
      deliveryFeePaise: deliveryFeePaise,
      totalPaise: subtotal + deliveryFeePaise,
      freeDeliveryThresholdPaise: freeDeliveryThresholdPaise,
      freeDeliveryRemainingPaise: freeDeliveryRemainingPaise,
      hasIssues: hasIssues,
    );
  }
}
