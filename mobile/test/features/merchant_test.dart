import 'package:flutter_test/flutter_test.dart';
import 'package:localcart/core/utils/json.dart';
import 'package:localcart/features/merchant/domain/merchant_models.dart';
import 'package:localcart/features/merchant/presentation/product_form_screen.dart';
import 'package:localcart/features/orders/domain/order.dart';

import '../fixtures/fixtures.dart';

void main() {
  group('MerchantAnalytics.fromJson (captured API response)', () {
    final a = MerchantAnalytics.fromJson(fixtureData('merchant_analytics'));

    test('parses summary, today and one point per day', () {
      expect(a.rangeDays, 7);
      expect(a.daily, hasLength(7));
      expect(a.revenuePaise, a.daily.fold<int>(0, (s, d) => s + d.revenuePaise));
      expect(a.todayRevenuePaise, a.daily.last.revenuePaise);
      expect(a.peakRevenuePaise, greaterThanOrEqualTo(a.todayRevenuePaise));
    });

    test('maps open orders onto order statuses in fulfilment order', () {
      expect(a.openOrders.keys, [
        OrderStatus.placed,
        OrderStatus.accepted,
        OrderStatus.packed,
        OrderStatus.outForDelivery,
      ]);
      expect(a.openOrderCount, a.openOrders.values.reduce((x, y) => x + y));
    });

    test('lists low stock and top sellers', () {
      expect(a.lowStock, isNotEmpty);
      expect(a.lowStock.every((i) => i.stock <= i.threshold), isTrue);
      expect(a.lowStock.where((i) => i.isOut).map((i) => i.name), contains('Lemons'));
      expect(a.topProducts.first.units, greaterThanOrEqualTo(a.topProducts.last.units));
    });
  });

  test('MerchantStore.fromJson parses settings used on the Store tab', () {
    final s = MerchantStore.fromJson(fixtureData('merchant_store'));
    expect(s.name, 'FreshMart Koramangala');
    expect(s.isOpen, isTrue);
    expect(s.deliveryRadiusKm, 6.0);
    expect(s.avgPrepMinutes, 15);
    expect(s.copyWith(isOpen: false).isOpen, isFalse);
    expect(s.copyWith(isOpen: false).name, s.name);
  });

  test('merchant order list includes the customer name and parses with the shared model', () {
    final page = Paged.fromJson(loadFixture('merchant_order_list'), OrderSummary.fromJson);
    expect(page.items, isNotEmpty);
    expect(page.items.first.customerName, isNotNull);
  });

  test('merchant order detail exposes customer contact and allowed next steps', () {
    final o = OrderDetail.fromJson(fixtureData('merchant_order_detail'));
    expect(o.customer?.phone, isNotNull);
    expect(o.status, OrderStatus.placed);
    expect(o.allowedTransitions, containsAll([OrderStatus.accepted, OrderStatus.cancelled]));
  });

  group('MerchantProductQuery', () {
    test('is a value type (safe as a provider family key)', () {
      expect(
        const MerchantProductQuery(search: 'milk', filter: StockFilter.lowStock),
        const MerchantProductQuery(search: 'milk', filter: StockFilter.lowStock),
      );
      expect(const MerchantProductQuery(search: 'milk').hashCode, const MerchantProductQuery(search: 'milk').hashCode);
      expect(const MerchantProductQuery() == const MerchantProductQuery(filter: StockFilter.outOfStock), isFalse);
    });

    test('sends the API filter values and omits an empty search', () {
      expect(const MerchantProductQuery(filter: StockFilter.outOfStock).toQuery(), {
        'status': 'out_of_stock',
        'page': 1,
        'limit': 30,
      });
      expect(const MerchantProductQuery(search: 'dal').toQuery()['q'], 'dal');
    });
  });

  group('ProductValidators (mirror the backend zod schema)', () {
    test('name length', () {
      expect(ProductValidators.name('Thick Curd'), isNull);
      expect(ProductValidators.name(' A '), isNotNull);
      expect(ProductValidators.name('x' * 121), isNotNull);
    });

    test('price must parse to at least ₹1', () {
      expect(ProductValidators.price('45'), isNull);
      expect(ProductValidators.price('45.50'), isNull);
      expect(ProductValidators.price('0.99'), isNotNull);
      expect(ProductValidators.price('abc'), isNotNull);
      expect(ProductValidators.price(''), isNotNull);
    });

    test('MRP is optional but cannot be below the price', () {
      expect(ProductValidators.mrp('', '45'), isNull);
      expect(ProductValidators.mrp('50', '45'), isNull);
      expect(ProductValidators.mrp('40', '45'), isNotNull);
    });

    test('whole numbers within range', () {
      expect(ProductValidators.wholeNumber('0'), isNull);
      expect(ProductValidators.wholeNumber('0', min: 1, max: 100), isNotNull);
      expect(ProductValidators.wholeNumber('101', min: 1, max: 100), isNotNull);
      expect(ProductValidators.wholeNumber('2.5'), isNotNull);
    });
  });
}
