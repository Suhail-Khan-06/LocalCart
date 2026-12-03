import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localcart/core/routing/redirect.dart';
import 'package:localcart/features/auth/domain/app_user.dart';

const customer = AppUser(id: 'u1', role: UserRole.customer, displayName: 'Priya Sharma');
const merchant = AppUser(
  id: 'u2',
  role: UserRole.merchant,
  merchant: MerchantSummary(id: 'm1', name: 'FreshMart', isOpen: true),
);

void main() {
  group('appRedirect (authentication states)', () {
    test('initial load waits on the splash screen', () {
      expect(appRedirect(const AsyncLoading(), '/home'), '/splash');
      expect(appRedirect(const AsyncLoading(), '/splash'), isNull);
    });

    test('signed-out users are sent to sign-in but may open register', () {
      expect(appRedirect(const AsyncData(null), '/home'), '/sign-in');
      expect(appRedirect(const AsyncData(null), '/merchant'), '/sign-in');
      expect(appRedirect(const AsyncData(null), '/register'), isNull);
      expect(appRedirect(const AsyncData(null), '/sign-in'), isNull);
    });

    test('backend errors after sign-in show the session error screen', () {
      final error = AsyncError<AppUser?>(Exception('down'), StackTrace.empty);
      expect(appRedirect(error, '/home'), '/session-error');
      expect(appRedirect(error, '/session-error'), isNull);
    });

    test('signed-in users leave auth screens for their role home', () {
      expect(appRedirect(const AsyncData(customer), '/sign-in'), '/home');
      expect(appRedirect(const AsyncData(merchant), '/sign-in'), '/merchant');
      expect(appRedirect(const AsyncData(customer), '/splash'), '/home');
    });
  });

  group('appRedirect (role areas)', () {
    test('customers cannot open merchant screens', () {
      expect(appRedirect(const AsyncData(customer), '/merchant'), '/home');
      expect(appRedirect(const AsyncData(customer), '/merchant/orders/1'), '/home');
      expect(appRedirect(const AsyncData(customer), '/cart'), isNull);
    });

    test('merchants stay inside the merchant console', () {
      expect(appRedirect(const AsyncData(merchant), '/home'), '/merchant');
      expect(appRedirect(const AsyncData(merchant), '/merchant/products'), isNull);
    });

    test('a path that merely starts with "merchant" is not the merchant area', () {
      expect(appRedirect(const AsyncData(customer), '/merchants-nearby'), isNull);
    });
  });
}
