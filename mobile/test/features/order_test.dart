import 'package:flutter_test/flutter_test.dart';
import 'package:localcart/core/utils/json.dart';
import 'package:localcart/features/orders/domain/order.dart';

import '../fixtures/fixtures.dart';

void main() {
  group('OrderDetail.fromJson (captured API response)', () {
    final order = OrderDetail.fromJson(fixtureData('order_detail'));

    test('parses status, totals, items and store', () {
      expect(order.orderNumber, 'LC261203-HNY8M');
      expect(order.status, OrderStatus.accepted);
      expect(order.totalPaise, order.subtotalPaise + order.deliveryFeePaise);
      expect(order.items.single.productName, 'Thick Curd');
      expect(order.storeName, 'FreshMart Koramangala');
      expect(order.awaitingPayment, isFalse);
      expect(order.canCancel, isFalse);
    });

    test('exposes the status history for the tracking timeline', () {
      expect(order.timeOf(OrderStatus.placed), isNotNull);
      expect(order.timeOf(OrderStatus.accepted), isNotNull);
      expect(order.timeOf(OrderStatus.delivered), isNull);
      expect(order.timeOf(OrderStatus.accepted)!.isAfter(order.timeOf(OrderStatus.placed)!), isTrue);
    });

    test('marks simulated payments so the UI can label them honestly', () {
      expect(order.payment, isNotNull);
      expect(order.payment!.isSimulated, isTrue);
      expect(order.payment!.status, 'captured');
      expect(order.payment!.amountPaise, order.totalPaise);
    });

    test('formats the delivery address snapshot', () {
      expect(order.addressText, contains('Koramangala'));
      expect(order.addressText, contains('560034'));
    });
  });

  test('parses the paginated order list', () {
    final page = Paged.fromJson(loadFixture('order_list'), OrderSummary.fromJson);
    expect(page.items, isNotEmpty);
    expect(page.items.map((o) => o.orderNumber), contains('LC261203-HNY8M'));
    expect(page.items.every((o) => !o.status.isTerminal), isTrue); // "active" filter
  });

  group('OrderStatus', () {
    test('round-trips every API value', () {
      for (final s in OrderStatus.values) {
        expect(OrderStatus.parse(s.api), s);
      }
    });

    test('only delivered, cancelled and expired are terminal', () {
      expect(OrderStatus.values.where((s) => s.isTerminal).toSet(), {OrderStatus.delivered, OrderStatus.cancelled, OrderStatus.expired});
    });

    test('fulfilment steps run placed → delivered in order', () {
      expect(OrderStatus.fulfilmentSteps.first, OrderStatus.placed);
      expect(OrderStatus.fulfilmentSteps.last, OrderStatus.delivered);
    });
  });

  test('allowed transitions from the server drive merchant actions', () {
    final json = fixtureData('order_detail')
      ..['status'] = 'placed'
      ..['allowed_transitions'] = <Object>['accepted', 'cancelled'];
    final order = OrderDetail.fromJson(json);
    expect(order.allowedTransitions.map((s) => s.merchantAction), ['Accept order', 'Reject order']);
  });
}
