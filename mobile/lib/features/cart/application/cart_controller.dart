import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/session.dart';
import '../data/cart_repository.dart';
import '../domain/cart.dart';

/// Server-backed cart with optimistic quantity updates: the UI changes instantly,
/// then the authoritative server cart (prices, stock issues, totals) replaces it.
/// On failure the previous cart is restored and the error is rethrown for the UI.
class CartController extends AsyncNotifier<Cart> {
  CartRepository get _repo => ref.read(cartRepositoryProvider);

  @override
  Future<Cart> build() async {
    if (ref.watch(sessionUserIdProvider) == null) return Cart.empty;
    return ref.watch(cartRepositoryProvider).get();
  }

  Future<void> setQuantity(String productId, int quantity, {bool replaceCart = false}) async {
    final previous = state.value ?? Cart.empty;
    if (previous.quantityOf(productId) > 0 && !replaceCart) {
      state = AsyncData(previous.withQuantity(productId, quantity));
    }
    try {
      final updated = quantity <= 0 ? await _repo.remove(productId) : await _repo.setQuantity(productId, quantity, replaceCart: replaceCart);
      state = AsyncData(updated);
    } catch (_) {
      state = AsyncData(previous);
      rethrow;
    }
  }

  Future<void> remove(String productId) => setQuantity(productId, 0);

  Future<void> clear() async => state = AsyncData(await _repo.clear());

  Future<void> refresh() async => state = AsyncData(await _repo.get());

  /// After checkout the server empties the cart; mirror that locally without a request.
  void markCheckedOut() => state = const AsyncData(Cart.empty);
}

final cartProvider = AsyncNotifierProvider<CartController, Cart>(CartController.new);
