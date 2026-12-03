import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/json.dart';
import '../data/order_repository.dart';
import '../domain/order.dart';

/// Paginated customer order list for a filter ("active" | "past").
class OrderListNotifier extends AsyncNotifier<Paged<OrderSummary>> {
  OrderListNotifier(this.filter);
  final String filter;
  bool _loadingMore = false;

  @override
  Future<Paged<OrderSummary>> build() => ref.watch(orderRepositoryProvider).list(filter: filter);

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || _loadingMore) return;
    _loadingMore = true;
    try {
      final next = await ref.read(orderRepositoryProvider).list(filter: filter, page: current.page + 1);
      state = AsyncData(Paged(items: [...current.items, ...next.items], page: next.page, limit: next.limit, total: next.total));
    } finally {
      _loadingMore = false;
    }
  }
}

final customerOrdersProvider = AsyncNotifierProvider.autoDispose.family<OrderListNotifier, Paged<OrderSummary>, String>(OrderListNotifier.new);

/// One order, refreshed every 15 s while it is still in progress so the tracking
/// timeline moves without push notifications. Polling stops once the order is final
/// or the screen is closed (autoDispose).
class OrderDetailNotifier extends AsyncNotifier<OrderDetail> {
  OrderDetailNotifier(this.orderId);
  final String orderId;
  Timer? _timer;

  @override
  Future<OrderDetail> build() async {
    ref.onDispose(() => _timer?.cancel());
    final order = await ref.watch(orderRepositoryProvider).get(orderId);
    _schedule(order);
    return order;
  }

  void _schedule(OrderDetail order) {
    _timer?.cancel();
    if (order.status.isTerminal) return;
    _timer = Timer(const Duration(seconds: 15), () async {
      try {
        replace(await ref.read(orderRepositoryProvider).get(orderId));
      } catch (_) {
        // Keep showing the last good data; try again on the next tick.
        if (state.value != null) _schedule(state.value!);
      }
    });
  }

  void replace(OrderDetail order) {
    final previous = state.value;
    state = AsyncData(order);
    // The Orders tab stays mounted in the shell, so tell its lists when a status moves.
    if (previous != null && (previous.status != order.status || previous.payment?.status != order.payment?.status)) {
      ref.invalidate(customerOrdersProvider);
    }
    _schedule(order);
  }

  Future<void> refresh() async => replace(await ref.read(orderRepositoryProvider).get(orderId));
}

final orderDetailProvider = AsyncNotifierProvider.autoDispose.family<OrderDetailNotifier, OrderDetail, String>(OrderDetailNotifier.new);
