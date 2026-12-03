import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/json.dart';
import '../../auth/application/session.dart';
import '../../catalog/domain/catalog_models.dart';
import '../../orders/domain/order.dart';
import '../data/merchant_repository.dart';
import '../domain/merchant_models.dart';

/// Dashboard analytics for 7, 14 or 30 days.
final merchantAnalyticsProvider = FutureProvider.autoDispose.family<MerchantAnalytics, int>((ref, days) {
  ref.watch(sessionUserIdProvider);
  return ref.watch(merchantRepositoryProvider).analytics(days: days);
});

class MerchantStoreNotifier extends AsyncNotifier<MerchantStore> {
  @override
  Future<MerchantStore> build() {
    ref.watch(sessionUserIdProvider);
    return ref.watch(merchantRepositoryProvider).store();
  }

  /// Optimistic open/closed toggle: closed stores disappear from customers' store lists.
  Future<void> setOpen(bool open) async {
    final previous = state.value;
    if (previous == null) return;
    state = AsyncData(previous.copyWith(isOpen: open));
    try {
      state = AsyncData(await ref.read(merchantRepositoryProvider).updateStore({'is_open': open}));
    } catch (_) {
      state = AsyncData(previous);
      rethrow;
    }
  }

  Future<void> save(Map<String, Object?> patch) async {
    state = AsyncData(await ref.read(merchantRepositoryProvider).updateStore(patch));
  }
}

final merchantStoreProvider = AsyncNotifierProvider<MerchantStoreNotifier, MerchantStore>(MerchantStoreNotifier.new);

/// Order queue for one tab. The "active" tab refreshes every 30 s so new orders appear
/// without push notifications.
class MerchantOrderListNotifier extends AsyncNotifier<Paged<OrderSummary>> {
  MerchantOrderListNotifier(this.status);
  final String status;
  bool _loadingMore = false;

  @override
  Future<Paged<OrderSummary>> build() {
    ref.watch(sessionUserIdProvider);
    if (status == 'active') {
      final timer = Timer.periodic(const Duration(seconds: 30), (_) => unawaited(_silentRefresh()));
      ref.onDispose(timer.cancel);
    }
    return ref.watch(merchantRepositoryProvider).orders(status: status);
  }

  Future<void> _silentRefresh() async {
    try {
      state = AsyncData(await ref.read(merchantRepositoryProvider).orders(status: status));
    } catch (_) {
      // Keep the current list; the next tick or a pull-to-refresh will retry.
    }
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || _loadingMore) return;
    _loadingMore = true;
    try {
      final next = await ref.read(merchantRepositoryProvider).orders(status: status, page: current.page + 1);
      state = AsyncData(
        Paged(items: [...current.items, ...next.items], page: next.page, limit: next.limit, total: next.total),
      );
    } finally {
      _loadingMore = false;
    }
  }
}

final merchantOrdersProvider = AsyncNotifierProvider.autoDispose
    .family<MerchantOrderListNotifier, Paged<OrderSummary>, String>(MerchantOrderListNotifier.new);

class MerchantOrderNotifier extends AsyncNotifier<OrderDetail> {
  MerchantOrderNotifier(this.orderId);
  final String orderId;

  @override
  Future<OrderDetail> build() => ref.watch(merchantRepositoryProvider).order(orderId);

  /// Moves the order on; lists and dashboard counts are refreshed afterwards.
  Future<void> transition(OrderStatus to, {String? note}) async {
    final updated = await ref.read(merchantRepositoryProvider).transition(orderId, to, note: note);
    state = AsyncData(updated);
    ref
      ..invalidate(merchantOrdersProvider)
      ..invalidate(merchantAnalyticsProvider);
  }

  Future<void> refresh() async => state = AsyncData(await ref.read(merchantRepositoryProvider).order(orderId));
}

final merchantOrderProvider = AsyncNotifierProvider.autoDispose.family<MerchantOrderNotifier, OrderDetail, String>(
  MerchantOrderNotifier.new,
);

/// Merchant catalogue list (search + stock filter) with pagination and in-place updates.
class MerchantProductListNotifier extends AsyncNotifier<Paged<Product>> {
  MerchantProductListNotifier(this.query);
  final MerchantProductQuery query;
  bool _loadingMore = false;

  @override
  Future<Paged<Product>> build() {
    ref.watch(sessionUserIdProvider);
    return ref.watch(merchantRepositoryProvider).products(query);
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || _loadingMore) return;
    _loadingMore = true;
    try {
      final next = await ref.read(merchantRepositoryProvider).products(query, page: current.page + 1);
      state = AsyncData(
        Paged(items: [...current.items, ...next.items], page: next.page, limit: next.limit, total: next.total),
      );
    } finally {
      _loadingMore = false;
    }
  }

  /// Swaps in the server's copy after a stock change, without reloading the whole list.
  void replace(Product p) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      Paged(
        items: [for (final x in current.items) x.id == p.id ? p : x],
        page: current.page,
        limit: current.limit,
        total: current.total,
      ),
    );
  }
}

final merchantProductsProvider = AsyncNotifierProvider.autoDispose
    .family<MerchantProductListNotifier, Paged<Product>, MerchantProductQuery>(MerchantProductListNotifier.new);

final merchantProductProvider = FutureProvider.autoDispose.family<Product, String>(
  (ref, id) => ref.watch(merchantRepositoryProvider).product(id),
);

/// Call after any catalogue change so lists, the edit screen and low-stock widgets agree.
void invalidateCatalogue(WidgetRef ref) {
  ref
    ..invalidate(merchantProductsProvider)
    ..invalidate(merchantProductProvider)
    ..invalidate(merchantAnalyticsProvider);
}
