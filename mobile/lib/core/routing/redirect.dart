import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/domain/app_user.dart';

const _authRoutes = {'/sign-in', '/register'};

/// Pure routing policy (unit-tested): where should [location] go for this [session]?
/// Returns null to stay. Client-side guards are for UX only — the API enforces access.
String? appRedirect(AsyncValue<AppUser?> session, String location) {
  // First load: wait on the splash screen.
  if (session.isLoading && !session.hasValue && !session.hasError) {
    return location == '/splash' ? null : '/splash';
  }
  if (session.hasError && !session.isLoading) {
    return location == '/session-error' ? null : '/session-error';
  }

  final user = session.value;
  if (user == null) return _authRoutes.contains(location) ? null : '/sign-in';

  final home = user.isMerchant ? '/merchant' : '/home';
  if (_authRoutes.contains(location) || location == '/splash' || location == '/session-error') return home;

  final inMerchantArea = location == '/merchant' || location.startsWith('/merchant/');
  if (user.isMerchant != inMerchantArea) return home; // each role stays in its own area
  return null;
}
