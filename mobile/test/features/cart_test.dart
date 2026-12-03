import 'package:flutter_test/flutter_test.dart';
import 'package:localcart/core/utils/json.dart';
import 'package:localcart/features/cart/domain/cart.dart';

import '../fixtures/fixtures.dart';

/// A cart response shaped like GET /cart, built around the captured product.
Json cartJson() {
  final curd = fixtureData('product');
  final milk = fixtureData('product')
    ..['id'] = 'milk-id'
    ..['name'] = 'Toned Milk'
    ..['price_paise'] = 2900
    ..['mrp_paise'] = 2900
    ..['stock_quantity'] = 1;
  return {
    'merchant': curd['merchant'],
    'items': [
      {'product': curd, 'quantity': 2, 'line_total_paise': 9000, 'issue': null},
      {'product': milk, 'quantity': 3, 'line_total_paise': 8700, 'issue': 'insufficient_stock'},
    ],
    'item_count': 5,
    'subtotal_paise': 17700,
    'delivery_fee_paise': 2500,
    'total_paise': 20200,
    'free_delivery_threshold_paise': 19900,
    'free_delivery_remaining_paise': 2200,
    'has_issues': true,
  };
}

void main() {
  test('parses the empty cart returned by the API', () {
    final cart = Cart.fromJson(fixtureData('cart'));
    expect(cart.isEmpty, isTrue);
    expect(cart.store, isNull);
    expect(cart.freeDeliveryThresholdPaise, 19900);
  });

  test('parses items, server totals and per-line issues', () {
    final cart = Cart.fromJson(cartJson());
    expect(cart.items, hasLength(2));
    expect(cart.store?.name, 'FreshMart Koramangala');
    expect(cart.totalPaise, 20200);
    expect(cart.hasIssues, isTrue);
    expect(cart.items[1].issue, CartIssue.insufficientStock);
    expect(cart.quantityOf('milk-id'), 3);
    expect(cart.quantityOf('missing'), 0);
  });

  test('unknown issue codes are ignored rather than crashing', () {
    expect(CartIssue.parse('something_new'), isNull);
    expect(CartIssue.parse(null), isNull);
  });

  group('withQuantity (optimistic update)', () {
    final cart = Cart.fromJson(cartJson());
    final curdId = cart.items.first.product.id;

    test('recomputes the line, count and totals for a changed quantity', () {
      final next = cart.withQuantity(curdId, 3);
      expect(next.quantityOf(curdId), 3);
      expect(next.items.first.lineTotalPaise, 13500);
      expect(next.itemCount, 6);
      expect(next.subtotalPaise, 13500 + 8700);
      expect(next.totalPaise, 13500 + 8700 + 2500);
    });

    test('quantity 0 removes the line; removing the last line clears the store', () {
      final withoutCurd = cart.withQuantity(curdId, 0);
      expect(withoutCurd.items, hasLength(1));
      expect(withoutCurd.store, isNotNull);

      final emptied = withoutCurd.withQuantity('milk-id', 0);
      expect(emptied.isEmpty, isTrue);
      expect(emptied.store, isNull);
      expect(emptied.subtotalPaise, 0);
    });

    test('does not mutate the original cart', () {
      cart.withQuantity(curdId, 9);
      expect(cart.quantityOf(curdId), 2);
    });
  });
}
