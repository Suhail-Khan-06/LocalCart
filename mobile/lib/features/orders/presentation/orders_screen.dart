import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/widgets/states.dart';
import '../application/order_providers.dart';
import 'widgets/order_widgets.dart';

class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Your orders'),
          bottom: const TabBar(tabs: [Tab(text: 'Active'), Tab(text: 'Past')]),
        ),
        body: const TabBarView(children: [_OrderList(filter: 'active'), _OrderList(filter: 'past')]),
      ),
    );
  }
}

class _OrderList extends ConsumerWidget {
  const _OrderList({required this.filter});
  final String filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(customerOrdersProvider(filter));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(customerOrdersProvider(filter))),
      data: (page) => RefreshIndicator(
        onRefresh: () => ref.refresh(customerOrdersProvider(filter).future),
        child: page.items.isEmpty
            ? ScrollableEmpty(
                child: EmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: filter == 'active' ? 'No active orders' : 'No past orders yet',
                  message: filter == 'active' ? 'Orders in progress appear here.' : 'Delivered and cancelled orders appear here.',
                  actionLabel: 'Start shopping',
                  action: () => context.go('/home'),
                ),
              )
            : NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.extentAfter < 400) ref.read(customerOrdersProvider(filter).notifier).loadMore();
                  return false;
                },
                child: ListView.separated(
                  padding: const EdgeInsets.all(Space.md),
                  itemCount: page.items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: Space.sm),
                  itemBuilder: (_, i) {
                    final o = page.items[i];
                    return OrderSummaryCard(
                      order: o,
                      onTap: () async {
                        await context.push('/orders/${o.id}');
                        ref.invalidate(customerOrdersProvider(filter));
                      },
                    );
                  },
                ),
              ),
            ),
    );
  }
}
