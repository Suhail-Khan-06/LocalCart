import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/price.dart';
import '../../../core/widgets/states.dart';
import '../../cart/presentation/cart_screen.dart';
import '../../notifications/presentation/notification_bell.dart';
import '../../orders/domain/order.dart';
import '../../orders/presentation/widgets/order_widgets.dart';
import '../application/merchant_providers.dart';

/// Merchant order queue: Active (needs action) / Completed / Cancelled.
class MerchantOrdersScreen extends StatelessWidget {
  const MerchantOrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Orders'),
          actions: const [
            NotificationBell(route: '/merchant/notifications'),
            SizedBox(width: Space.xs),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Active'),
              Tab(text: 'Completed'),
              Tab(text: 'Cancelled'),
            ],
          ),
        ),
        body: const TabBarView(children: [_OrderList('active'), _OrderList('completed'), _OrderList('cancelled')]),
      ),
    );
  }
}

class _OrderList extends ConsumerWidget {
  const _OrderList(this.status);
  final String status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(merchantOrdersProvider(status));
    return async.when(
      skipLoadingOnRefresh: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(merchantOrdersProvider(status))),
      data: (page) => RefreshIndicator(
        onRefresh: () async {
          try {
            final _ = await ref.refresh(merchantOrdersProvider(status).future);
          } catch (_) {}
        },
        child: page.items.isEmpty
            ? ListView(
                children: [
                  EmptyState(
                    icon: status == 'active' ? Icons.inbox_outlined : Icons.receipt_long_outlined,
                    title: status == 'active' ? 'No orders waiting' : 'Nothing here yet',
                    message: status == 'active' ? 'New orders appear here automatically.' : null,
                  ),
                ],
              )
            : NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.extentAfter < 400) ref.read(merchantOrdersProvider(status).notifier).loadMore();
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
                      showCustomer: true,
                      onTap: () => context.push('/merchant/orders/${o.id}'),
                    );
                  },
                ),
              ),
      ),
    );
  }
}

class MerchantOrderDetailScreen extends ConsumerWidget {
  const MerchantOrderDetailScreen({super.key, required this.orderId});
  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(merchantOrderProvider(orderId));
    return Scaffold(
      appBar: AppBar(title: Text(async.value?.orderNumber ?? 'Order')),
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(merchantOrderProvider(orderId))),
        data: (order) => RefreshIndicator(
          onRefresh: () => ref.read(merchantOrderProvider(orderId).notifier).refresh(),
          child: _MerchantOrderBody(order: order),
        ),
      ),
    );
  }
}

class _MerchantOrderBody extends ConsumerStatefulWidget {
  const _MerchantOrderBody({required this.order});
  final OrderDetail order;

  @override
  ConsumerState<_MerchantOrderBody> createState() => _MerchantOrderBodyState();
}

class _MerchantOrderBodyState extends ConsumerState<_MerchantOrderBody> {
  OrderStatus? _busy;

  OrderDetail get order => widget.order;

  Future<void> _move(OrderStatus to) async {
    String? note;
    if (to == OrderStatus.cancelled) {
      note = await _askReason();
      if (note == null) return;
    }
    setState(() => _busy = to);
    try {
      await ref.read(merchantOrderProvider(order.id).notifier).transition(to, note: note);
      if (mounted) {
        showAppSnack(
          context,
          to == OrderStatus.cancelled ? 'Order rejected. Stock was released.' : 'Marked as ${to.label.toLowerCase()}',
        );
      }
    } on ApiException catch (e) {
      if (mounted) showAppSnack(context, e.message, error: true);
      await ref.read(merchantOrderProvider(order.id).notifier).refresh().catchError((_) {});
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<String?> _askReason() async {
    final controller = TextEditingController();
    const reasons = ['Item out of stock', 'Store closing', 'Unable to deliver to this address'];
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(order.status == OrderStatus.placed ? 'Reject this order?' : 'Cancel this order?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('The customer is notified, reserved stock is released and any payment is marked for refund.'),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.xs,
              runSpacing: Space.xs,
              children: [for (final r in reasons) ActionChip(label: Text(r), onPressed: () => controller.text = r)],
            ),
            const SizedBox(height: Space.sm),
            TextField(
              controller: controller,
              maxLength: 200,
              decoration: const InputDecoration(hintText: 'Reason (shown to the customer)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Keep order')),
          TextButton(
            onPressed: () =>
                Navigator.pop(c, controller.text.trim().isEmpty ? 'Rejected by store' : controller.text.trim()),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final forward = order.allowedTransitions.where((s) => s != OrderStatus.cancelled).toList();
    final canReject = order.allowedTransitions.contains(OrderStatus.cancelled);
    final customer = order.customer;
    final payment = order.payment;

    return ListView(
      padding: const EdgeInsets.all(Space.md),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${order.itemCount} items · ${formatPaise(order.totalPaise)}',
                        style: AppText.headline,
                      ),
                    ),
                    OrderStatusPill(status: order.status),
                  ],
                ),
                const SizedBox(height: 4),
                Text('Placed ${formatRelativeDateTime(order.placedAt ?? order.createdAt)}', style: AppText.caption),
                if (order.cancelReason != null) ...[
                  const SizedBox(height: Space.xs),
                  Text('Reason: ${order.cancelReason}', style: AppText.small.copyWith(color: AppColors.danger)),
                ],
                if (forward.isNotEmpty || canReject) const SizedBox(height: Space.md),
                for (final s in forward)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.xs),
                    child: PrimaryButton(
                      key: Key('action-${s.api}'),
                      label: s.merchantAction,
                      icon: s.icon,
                      loading: _busy == s,
                      onPressed: _busy == null ? () => _move(s) : null,
                    ),
                  ),
                if (canReject)
                  SecondaryButton(
                    key: const Key('action-cancelled'),
                    label: order.status == OrderStatus.placed ? 'Reject order' : 'Cancel order',
                    loading: _busy == OrderStatus.cancelled,
                    onPressed: _busy == null ? () => _move(OrderStatus.cancelled) : null,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.person_outline_rounded),
                title: Text(customer?.name ?? 'Customer', style: AppText.bodyStrong),
                subtitle: customer?.phone == null ? null : Text(customer!.phone!),
                trailing: customer?.phone == null
                    ? null
                    : IconButton(
                        tooltip: 'Call customer',
                        icon: const Icon(Icons.call_outlined),
                        onPressed: () => launchUrl(Uri(scheme: 'tel', path: customer!.phone!)),
                      ),
              ),
              const Divider(height: 1, indent: Space.md, endIndent: Space.md),
              ListTile(
                leading: const Icon(Icons.location_on_outlined),
                title: Text('Deliver to ${order.deliveryAddress['label'] ?? 'customer'}', style: AppText.bodyStrong),
                subtitle: Text(order.addressText),
              ),
              if (order.customerNote != null) ...[
                const Divider(height: 1, indent: Space.md, endIndent: Space.md),
                ListTile(
                  leading: const Icon(Icons.sticky_note_2_outlined, color: AppColors.warning),
                  title: const Text('Customer note'),
                  subtitle: Text(order.customerNote!),
                ),
              ],
            ],
          ),
        ),
        OrderDeliveryMap(order: order),
        const SizedBox(height: Space.sm),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Items to pack', style: AppText.headline),
                const SizedBox(height: Space.xs),
                OrderItemsList(items: order.items),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
        BillSummary(
          subtotalPaise: order.subtotalPaise,
          deliveryFeePaise: order.deliveryFeePaise,
          totalPaise: order.totalPaise,
          title: 'Payment',
        ),
        if (payment != null) ...[
          const SizedBox(height: Space.sm),
          Card(
            child: ListTile(
              leading: const Icon(Icons.payments_outlined),
              title: Text('Payment · ${payment.statusLabel}', style: AppText.bodyStrong),
              subtitle: Text(payment.isSimulated ? 'Simulated gateway (demo — no real money)' : 'Razorpay (test mode)'),
              trailing: payment.isSimulated
                  ? const Pill(label: 'SIMULATED', color: AppColors.onAccent, background: AppColors.accentSoft)
                  : null,
            ),
          ),
        ],
        const SizedBox(height: Space.sm),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Space.md),
            child: OrderTimeline(order: order),
          ),
        ),
        const SizedBox(height: Space.xl),
      ],
    );
  }
}
