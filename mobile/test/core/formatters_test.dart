import 'package:flutter_test/flutter_test.dart';
import 'package:localcart/core/utils/formatters.dart';

void main() {
  group('formatPaise', () {
    test('shows whole rupees without decimals', () {
      expect(formatPaise(4900), '₹49');
      expect(formatPaise(0), '₹0');
    });
    test('shows paise when present', () => expect(formatPaise(4950), '₹49.50'));
    test('uses Indian digit grouping', () => expect(formatPaise(12345600), '₹1,23,456'));
  });

  group('parseRupeesToPaise (no floating-point errors)', () {
    test('parses whole and fractional rupees exactly', () {
      expect(parseRupeesToPaise('49'), 4900);
      expect(parseRupeesToPaise('49.5'), 4950);
      expect(parseRupeesToPaise('0.29'), 29); // 0.29 * 100 = 28.999999999999996 in floating point
      expect(parseRupeesToPaise('₹1,299.99'), 129999);
    });
    test('rejects invalid input', () {
      expect(parseRupeesToPaise(''), isNull);
      expect(parseRupeesToPaise('abc'), isNull);
      expect(parseRupeesToPaise('1.234'), isNull);
      expect(parseRupeesToPaise('-5'), isNull);
    });
    test('round-trips with paiseToInput', () {
      for (final p in [100, 4950, 129999, 29]) {
        expect(parseRupeesToPaise(paiseToInput(p)), p);
      }
    });
  });

  group('formatRelativeDateTime', () {
    final now = DateTime(2026, 12, 3, 18);
    test('today and yesterday', () {
      expect(formatRelativeDateTime(DateTime(2026, 12, 3, 16, 5), now: now), 'Today, 4:05 PM');
      expect(formatRelativeDateTime(DateTime(2026, 12, 2, 9, 12), now: now), 'Yesterday, 9:12 AM');
    });
    test('earlier this year', () => expect(formatRelativeDateTime(DateTime(2026, 11, 20, 11), now: now), '20 Nov, 11:00 AM'));
  });
}
