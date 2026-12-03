import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/utils/json.dart';
import '../auth/application/session.dart';
import '../catalog/domain/catalog_models.dart';

class WishlistRepository {
  WishlistRepository(this._api);
  final ApiClient _api;

  Future<List<Product>> list() async => asJsonList((await _api.get<Json>('/wishlist'))['data']).map(Product.fromJson).toList();
  Future<void> add(String productId) => _api.put<Object?>('/wishlist/$productId');
  Future<void> remove(String productId) => _api.delete<Object?>('/wishlist/$productId');
}

final wishlistRepositoryProvider = Provider((ref) => WishlistRepository(ref.watch(apiClientProvider)));

class WishlistNotifier extends AsyncNotifier<List<Product>> {
  @override
  Future<List<Product>> build() async {
    if (ref.watch(sessionUserIdProvider) == null) return const [];
    return ref.watch(wishlistRepositoryProvider).list();
  }

  bool contains(String productId) => state.value?.any((p) => p.id == productId) ?? false;

  /// Optimistic toggle; reverts if the request fails.
  Future<void> toggle(Product product) async {
    final previous = state.value ?? const <Product>[];
    final adding = !previous.any((p) => p.id == product.id);
    state = AsyncData(adding ? [product, ...previous] : previous.where((p) => p.id != product.id).toList());
    try {
      final repo = ref.read(wishlistRepositoryProvider);
      adding ? await repo.add(product.id) : await repo.remove(product.id);
    } catch (_) {
      state = AsyncData(previous);
      rethrow;
    }
  }
}

final wishlistProvider = AsyncNotifierProvider<WishlistNotifier, List<Product>>(WishlistNotifier.new);

final isWishlistedProvider = Provider.family<bool, String>(
  (ref, productId) => ref.watch(wishlistProvider).value?.any((p) => p.id == productId) ?? false,
);
