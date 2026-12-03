import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/account/presentation/account_screen.dart';
import '../../features/addresses/domain/address.dart';
import '../../features/addresses/presentation/address_form_screen.dart';
import '../../features/addresses/presentation/addresses_screen.dart';
import '../../features/auth/application/session.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/auth/presentation/session_screens.dart';
import '../../features/auth/presentation/sign_in_screen.dart';
import '../../features/cart/presentation/cart_screen.dart';
import '../../features/cart/presentation/checkout_screen.dart';
import '../../features/catalog/presentation/home_screen.dart';
import '../../features/catalog/presentation/product_detail_screen.dart';
import '../../features/catalog/presentation/search_screen.dart';
import '../../features/merchant/presentation/dashboard_screen.dart';
import '../../features/merchant/presentation/merchant_orders_screen.dart';
import '../../features/merchant/presentation/merchant_products_screen.dart';
import '../../features/merchant/presentation/product_form_screen.dart';
import '../../features/notifications/presentation/notifications_screen.dart';
import '../../features/orders/presentation/order_detail_screen.dart';
import '../../features/orders/presentation/orders_screen.dart';
import '../../features/wishlist/wishlist_screen.dart';
import 'redirect.dart';
import 'shells.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  // Re-run redirects whenever the session changes (sign-in, sign-out, role loaded).
  final refresh = ValueNotifier<int>(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) => appRedirect(ref.read(sessionProvider), state.matchedLocation),
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(path: '/session-error', builder: (_, _) => const SessionErrorScreen()),
      GoRoute(path: '/sign-in', builder: (_, _) => const SignInScreen()),
      GoRoute(path: '/register', builder: (_, _) => const RegisterScreen()),

      // ---- Customer app ----
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => CustomerShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/home', builder: (_, _) => const HomeScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/search', builder: (_, _) => const SearchScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/orders', builder: (_, _) => const OrdersScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/account', builder: (_, _) => const AccountScreen())],
          ),
        ],
      ),

      // Full-screen customer pages (pushed above the bottom navigation).
      GoRoute(
        path: '/product/:id',
        builder: (_, s) => ProductDetailScreen(productId: s.pathParameters['id']!),
      ),
      GoRoute(path: '/cart', builder: (_, _) => const CartScreen()),
      GoRoute(path: '/checkout', builder: (_, _) => const CheckoutScreen()),
      GoRoute(
        path: '/orders/:id',
        builder: (_, s) => OrderDetailScreen(orderId: s.pathParameters['id']!, justPaid: s.extra == true),
      ),
      GoRoute(path: '/addresses', builder: (_, _) => const AddressesScreen()),
      GoRoute(path: '/addresses/new', builder: (_, _) => const AddressFormScreen()),
      GoRoute(
        path: '/addresses/:id/edit',
        builder: (_, s) => AddressFormScreen(initial: s.extra as Address?),
      ),
      GoRoute(path: '/wishlist', builder: (_, _) => const WishlistScreen()),
      GoRoute(path: '/notifications', builder: (_, _) => const NotificationsScreen()),
      GoRoute(path: '/merchant/notifications', builder: (_, _) => const NotificationsScreen()),
      GoRoute(
        path: '/merchant/orders/:id',
        builder: (_, s) => MerchantOrderDetailScreen(orderId: s.pathParameters['id']!),
      ),
      GoRoute(path: '/merchant/products/new', builder: (_, _) => const ProductFormScreen()),
      GoRoute(
        path: '/merchant/products/:id/edit',
        builder: (_, s) => ProductFormScreen(productId: s.pathParameters['id']),
      ),

      // ---- Merchant console ----
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => MerchantShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/merchant', builder: (_, _) => const DashboardScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/merchant/orders', builder: (_, _) => const MerchantOrdersScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/merchant/products', builder: (_, _) => const MerchantProductsScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/merchant/store', builder: (_, _) => const AccountScreen())],
          ),
        ],
      ),
    ],
  );
});
