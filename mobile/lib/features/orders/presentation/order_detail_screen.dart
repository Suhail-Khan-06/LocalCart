import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/price.dart';
import '../../../core/widgets/states.dart';
import '../../cart/presentation/cart_screen.dart';
import '../application/order_providers.dart';
import '../data/order_repository.dart';
import '../domain/order.dart';
import 'payment_flow.dart';
import 'widgets/order_widgets.dart';

class OrderDetailScreen extends ConsumerWidget {
  const OrderDetailScreen({super.key, required this.orderId, this.justPaid = false});
  final String orderId;
  final bool justPaid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(orderDetailProvider(orderId));
    return Scaffold(
      appBar: AppBar(title: Text(async.value?.orderNumber ?? 'Order')),
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(orderDetailProvider(orderId))),
        data: (order) => RefreshIndicator(
          onRefresh: () => ref.read(orderDetailProvider(orderId).notifier).refresh(),
          child: _OrderBody(order: order, justPaid: justPaid),
        ),
      ),
    );
  }
}

class _OrderBody extends ConsumerStatefulWidget {
  const _OrderBody({required this.order, required this.justPaid});
  final OrderDetail order;
  final bool justPaid;

  @override
  ConsumerState<_OrderBody> createState() => _OrderBodyState();
}

class _OrderBodyState extends ConsumerState<_OrderBody> {
  bool _busy = false;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Re-render once a second while a payment countdown is visible.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.order.awaitingPayment) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  OrderDetail get order => widget.order;

  Future<void> _pay() async {
    setState(() => _busy = true);
    try {
      final session = await ref.read(orderRepositoryProvider).startPayment(order.id);
      if (!mounted) return;
      final result = await runPayment(context, ref, session);
      if (!mounted) return;
      if (result.order != null) {
        ref.read(orderDetailProvider(order.id).notifier).replace(result.order!);
      } else {
        await ref.read(orderDetailProvider(order.id).notifier).refresh();
      }
      if (!mounted) return;
      if (result.outcome == PaymentOutcome.paid) showAppSnack(context, 'Payment successful');
      if (result.outcome == PaymentOutcome.failed) showAppSnack(context, result.message ?? 'Payment failed', error: true);
    } on ApiException catch (e) {
      if (mounted) showAppSnack(context, e.message, error: true);
      await ref.read(orderDetailProvider(order.id).notifier).refresh().catchError((_) {});
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Cancel this order?'),
        content: Text(order.payment?.status == 'captured'
            ? 'The store hasn\'t started on it yet. Your payment will be refunded.'
            : 'The items will be released back to the store.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep order')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Cancel order')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final updated = await ref.read(orderRepositoryProvider).cancel(order.id, reason: 'Cancelled by customer');
      ref.read(orderDetailProvider(order.id).notifier).replace(updated);
      if (mounted) showAppSnack(context, 'Order cancelled');
    } on ApiException catch (e) {
      if (mounted) showAppSnack(context, e.message, error: true);
      await ref.read(orderDetailProvider(order.id).notifier).refresh().catchError((_) {});
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _headline => switch (order.status) {
    OrderStatus.pendingPayment => 'Complete payment to place your order',
    OrderStatus.placed => 'Waiting for ${order.storeName} to accept',
    OrderStatus.accepted => '${order.storeName} is preparing your order',
    OrderStatus.packed => 'Packed and ready to go',
    OrderStatus.outForDelivery => 'On the way to you',
    OrderStatus.delivered => 'Delivered',
    OrderStatus.cancelled => 'Order cancelled',
    OrderStatus.expired => 'Order expired',
  };

  @override
  Widget build(BuildContext context) {
    final expiresIn = order.paymentExpiresAt?.difference(DateTime.now());
    final payment = order.payment;

    return ListView(
      padding: const EdgeInsets.all(Space.md),
      children: [
        if (widget.justPaid && order.status == OrderStatus.placed)
          Container(
            margin: const EdgeInsets.only(bottom: Space.sm),
            padding: const EdgeInsets.all(Space.sm),
            decoration: BoxDecoration(color: AppColors.successSoft, borderRadius: BorderRadius.circular(Radii.sm)),
            child: Row(children: [
              const Icon(Icons.check_circle_rounded, color: AppColors.success),
              const SizedBox(width: Space.xs),
              Expanded(child: Text('Payment verified. Order placed!', style: AppText.label.copyWith(color: AppColors.success))),
            ]),
          ),
        // ---- Status ----
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [Expanded(child: Text(_headline, style: AppText.headline)), OrderStatusPill(status: order.status)]),
                const SizedBox(height: 4),
                Text('Ordered ${formatRelativeDateTime(order.createdAt)}', style: AppText.caption),
                if (order.awaitingPayment && expiresIn != null) ...[
                  const SizedBox(height: Space.md),
                  if (expiresIn.isNegative)
                    Text('Payment window has closed. Pull to refresh.', style: AppText.small.copyWith(color: AppColors.danger))
                  else
                    Text(
                      'Items held for ${expiresIn.inMinutes}:${(expiresIn.inSeconds % 60).toString().padLeft(2, '0')}',
                      style: AppText.label.copyWith(color: AppColors.warning, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  if (payment?.status == 'failed')
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Last payment attempt failed. You can try again.', style: AppText.caption.copyWith(color: AppColors.danger)),
                    ),
                  const SizedBox(height: Space.sm),
                  PrimaryButton(
                    key: const Key('pay-now'),
                    label: 'Pay ${formatPaise(order.totalPaise)}',
                    loading: _busy,
                    onPressed: expiresIn.isNegative ? null : _pay,
                  ),
                ],
                const SizedBox(height: Space.md),
                OrderTimeline(order: order),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
        // ---- Store / delivery ----
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.storefront_rounded, color: AppColors.brand),
                title: Text(order.storeName, style: AppText.bodyStrong),
                subtitle: order.store.addressLine == null ? null : Text(order.store.addressLine!),
                trailing: order.store.phone == null
                    ? null
                    : IconButton(
                        tooltip: 'Call store',
                        icon: const Icon(Icons.call_outlined),
                        onPressed: () => launchUrl(Uri(scheme: 'tel', path: order.store.phone!)),
                      ),
              ),
              const Divider(height: 1, indent: Space.md, endIndent: Space.md),
              ListTile(
                leading: const Icon(Icons.location_on_outlined),
                title: Text('Delivering to ${order.deliveryAddress['label'] ?? 'you'}', style: AppText.bodyStrong),
                subtitle: Text(order.addressText),
              ),
              if (order.customerNote != null) ...[
                const Divider(height: 1, indent: Space.md, endIndent: Space.md),
                ListTile(leading: const Icon(Icons.sticky_note_2_outlined), title: const Text('Your note'), subtitle: Text(order.customerNote!)),
              ],
            ],
          ),
        ),
        OrderDeliveryMap(order: order),
        const SizedBox(height: Space.sm),
        // ---- Items ----
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${order.itemCount} item${order.itemCount == 1 ? '' : 's'}', style: AppText.headline),
                const SizedBox(height: Space.xs),
                OrderItemsList(items: order.items),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.sm),
        BillSummary(subtotalPaise: order.subtotalPaise, deliveryFeePaise: order.deliveryFeePaise, totalPaise: order.totalPaise),
        if (payment != null) ...[
          const SizedBox(height: Space.sm),
          Card(
            child: ListTile(
              leading: const Icon(Icons.payments_outlined),
              title: Text('Payment · ${payment.statusLabel}', style: AppText.bodyStrong),
              subtitle: Text(payment.isSimulated ? 'Simulated gateway (demo — no real money)' : 'Razorpay (test mode)'),
              trailing: payment.isSimulated ? const Pill(label: 'SIMULATED', color: AppColors.onAccent, background: AppColors.accentSoft) : null,
            ),
          ),
        ],
        if (order.canCancel) ...[
          const SizedBox(height: Space.md),
          SecondaryButton(key: const Key('cancel-order'), label: 'Cancel order', onPressed: _busy ? null : _cancel),
        ],
        const SizedBox(height: Space.xl),
      ],
    );
  }
}
