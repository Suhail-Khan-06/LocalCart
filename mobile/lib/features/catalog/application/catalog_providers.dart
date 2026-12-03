import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../addresses/application/address_providers.dart';
import '../data/catalog_repository.dart';
import '../domain/catalog_models.dart';

/// Overridden in main() with the loaded instance.
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('override in main'));

/// Categories rarely change: cached for the app's lifetime (server also sends Cache-Control).
final categoriesProvider = FutureProvider<List<Category>>((ref) => ref.watch(catalogRepositoryProvider).categories());

/// Stores sorted by distance from the default delivery address (if it has coordinates).
final storesProvider = FutureProvider<List<Store>>((ref) async {
  final addresses = await ref.watch(addressesProvider.future);
  final origin = addresses.where((a) => a.isDefault && a.hasLocation).firstOrNull;
  return ref.watch(catalogRepositoryProvider).stores(lat: origin?.latitude, lng: origin?.longitude);
});

/// The store the customer is shopping from; remembered across launches.
class SelectedStoreNotifier extends Notifier<String?> {
  static const _key = 'selected_store_id';

  @override
  String? build() => ref.watch(sharedPreferencesProvider).getString(_key);

  Future<void> select(String storeId) async {
    state = storeId;
    await ref.read(sharedPreferencesProvider).setString(_key, storeId);
  }
}

final selectedStoreIdProvider = NotifierProvider<SelectedStoreNotifier, String?>(SelectedStoreNotifier.new);

/// The selected store, falling back to the nearest deliverable (then nearest) store.
final currentStoreProvider = FutureProvider<Store?>((ref) async {
  final stores = await ref.watch(storesProvider.future);
  if (stores.isEmpty) return null;
  final selectedId = ref.watch(selectedStoreIdProvider);
  return stores.where((s) => s.id == selectedId).firstOrNull ??
      stores.where((s) => s.deliversToLocation ?? false).firstOrNull ??
      stores.first;
});

final productProvider = FutureProvider.autoDispose.family<Product, String>((ref, id) => ref.watch(catalogRepositoryProvider).product(id));

/// Paginated product list for a query, with "load more" support.
class ProductListState {
  const ProductListState({required this.items, required this.total, required this.page, this.loadingMore = false, this.loadMoreError});
  final List<Product> items;
  final int total;
  final int page;
  final bool loadingMore;
  final Object? loadMoreError;
  bool get hasMore => items.length < total;

  ProductListState copyWith({List<Product>? items, int? total, int? page, bool? loadingMore, Object? Function()? loadMoreError}) => ProductListState(
    items: items ?? this.items,
    total: total ?? this.total,
    page: page ?? this.page,
    loadingMore: loadingMore ?? this.loadingMore,
    loadMoreError: loadMoreError != null ? loadMoreError() : this.loadMoreError,
  );
}

class ProductListNotifier extends AsyncNotifier<ProductListState> {
  ProductListNotifier(this.query);
  final ProductQuery query;
  static const pageSize = 20;

  @override
  Future<ProductListState> build() async {
    final page = await ref.watch(catalogRepositoryProvider).products(query, limit: pageSize);
    return ProductListState(items: page.items, total: page.total, page: 1);
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.loadingMore || !current.hasMore) return;
    state = AsyncData(current.copyWith(loadingMore: true, loadMoreError: () => null));
    try {
      final next = await ref.read(catalogRepositoryProvider).products(query, page: current.page + 1, limit: pageSize);
      state = AsyncData(current.copyWith(items: [...current.items, ...next.items], total: next.total, page: current.page + 1, loadingMore: false));
    } catch (e) {
      state = AsyncData(current.copyWith(loadingMore: false, loadMoreError: () => e));
    }
  }
}

final productListProvider = AsyncNotifierProvider.autoDispose.family<ProductListNotifier, ProductListState, ProductQuery>(ProductListNotifier.new);
