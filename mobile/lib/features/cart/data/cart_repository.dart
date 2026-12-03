import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../../core/utils/json.dart';
import '../domain/cart.dart';

class CartRepository {
  CartRepository(this._api);
  final ApiClient _api;

  Future<Cart> get() async => Cart.fromJson(asJson((await _api.get<Json>('/cart'))['data']));

  Future<Cart> setQuantity(String productId, int quantity, {bool replaceCart = false}) async =>
      Cart.fromJson(asJson((await _api.put<Json>('/cart/items/$productId', body: {'quantity': quantity, 'replace_cart': replaceCart}))['data']));

  Future<Cart> remove(String productId) async => Cart.fromJson(asJson((await _api.delete<Json>('/cart/items/$productId'))['data']));

  Future<Cart> clear() async => Cart.fromJson(asJson((await _api.delete<Json>('/cart'))['data']));
}

final cartRepositoryProvider = Provider((ref) => CartRepository(ref.watch(apiClientProvider)));
