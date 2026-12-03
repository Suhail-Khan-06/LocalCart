import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/states.dart';
import '../../addresses/application/address_providers.dart';
import '../../addresses/presentation/address_picker.dart';
import '../../catalog/application/catalog_providers.dart';
import '../../orders/application/order_providers.dart';
import '../../orders/data/order_repository.dart';
import '../../orders/presentation/payment_flow.dart';
import '../application/cart_controller.dart';
import 'cart_screen.dart';

class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  /// One key per checkout attempt. If "Place order" is retried after a timeout, the
  /// server sees the same key and returns the original order instead of a duplicate.
  String _idempotencyKey = const Uuid().v4();
  final _note = TextEditingController();
  bool _placing = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// Replaces cart/checkout with Orders tab → order detail, so Back leads to order history.
  void _showOrder(String orderId, {bool justPaid = false}) {
    ref.invalidate(customerOrdersProvider);
    final router = GoRouter.of(context);
    router.go('/orders');
    unawaited(router.push('/orders/$orderId', extra: justPaid));
  }

  Future<void> _placeOrder() async {
    final address = ref.read(defaultAddressProvider);
    if (address == null) {
      await context.push('/addresses/new');
      return;
    }
    setState(() => _placing = true);
    try {
      final result = await ref.read(orderRepositoryProvider).create(addressId: address.id!, idempotencyKey: _idempotencyKey, note: _note.text);
      // The order exists and the server emptied the cart in the same transaction.
      ref.read(cartProvider.notifier).markCheckedOut();
      ref.invalidate(productListProvider);
      if (!mounted) return;

      final orderId = result.order.id;
      if (result.payment == null) {
        // Payment session could not be opened (e.g. gateway timeout); stock is still held.
        // Snack first: the messenger is app-level, so it survives the route change.
        showAppSnack(context, 'Order created. Complete payment from the order page.');
        _showOrder(orderId);
        return;
      }
      final payment = await runPayment(context, ref, result.payment!);
      if (!mounted) return;
      switch (payment.outcome) {
        case PaymentOutcome.paid:
          break;
        case PaymentOutcome.failed:
          showAppSnack(context, payment.message ?? 'Payment failed. You can retry from the order page.', error: true);
        case PaymentOutcome.dismissed:
          showAppSnack(context, 'Payment not completed. Your items are held for 15 minutes.');
      }
      _showOrder(orderId, justPaid: payment.outcome == PaymentOutcome.paid);
    } on ApiException catch (e) {
      if (!mounted) return;
      // Validation/stock errors are final for this attempt: refresh the cart so the
      // customer sees what changed, and use a fresh key for the next attempt.
      if (!e.isNetwork) _idempotencyKey = const Uuid().v4();
      await ref.read(cartProvider.notifier).refresh().catchError((_) {});
      if (!mounted) return;
      showAppSnack(context, e.message, error: true);
      if (e.code == 'INSUFFICIENT_STOCK' || e.code == 'PRODUCT_UNAVAILABLE' || e.code == 'CART_EMPTY') context.pop();
    } finally {
      if (mounted) setState(() => _placing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider).value;
    final addresses = ref.watch(addressesProvider);
    final address = ref.watch(defaultAddressProvider);

    if (cart == null || cart.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Checkout')),
        body: EmptyState(icon: Icons.shopping_bag_outlined, title: 'Your cart is empty', actionLabel: 'Go shopping', action: () => context.go('/home')),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: ListView(
        padding: const EdgeInsets.all(Space.md),
        children: [
          // ---- Delivery address ----
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xs),
              leading: const Icon(Icons.location_on_rounded, color: AppColors.brand),
              title: Text(address == null ? 'Add a delivery address' : 'Deliver to ${address.label}', style: AppText.bodyStrong),
              subtitle: addresses.isLoading
                  ? const Text('Loading…')
                  : address == null
                      ? const Text('Required to place the order')
                      : Text('${address.fullLine}\n${address.recipientName} · ${address.phone}'),
              isThreeLine: address != null,
              trailing: TextButton(
                onPressed: () => address == null ? context.push('/addresses/new') : showAddressPicker(context, ref),
                child: Text(address == null ? 'Add' : 'Change'),
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          // ---- Items ----
          Card(
            child: Padding(
              padding: const EdgeInsets.all(Space.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${cart.itemCount} item${cart.itemCount == 1 ? '' : 's'} from ${cart.store?.name ?? ''}', style: AppText.headline),
                  const SizedBox(height: Space.xs),
                  for (final i in cart.items)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        Expanded(child: Text('${i.quantity} × ${i.product.name}', style: AppText.small, overflow: TextOverflow.ellipsis)),
                        Text(formatPaise(i.lineTotalPaise), style: AppText.small),
                      ]),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          TextField(
            controller: _note,
            maxLength: 200,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Note for the store (optional)', hintText: 'e.g. Ring the bell, ripe bananas please'),
          ),
          const SizedBox(height: Space.xs),
          BillSummary(subtotalPaise: cart.subtotalPaise, deliveryFeePaise: cart.deliveryFeePaise, totalPaise: cart.totalPaise),
          const SizedBox(height: Space.sm),
          Row(children: [
            const Icon(Icons.verified_user_outlined, size: 16, color: AppColors.inkSecondary),
            const SizedBox(width: 6),
            Expanded(
              child: Text('Prices and stock are confirmed by the store when you place the order. Payment is verified on our server.',
                  style: AppText.caption),
            ),
          ]),
          const SizedBox(height: Space.xl),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.md, Space.xs, Space.md, Space.sm),
          child: PrimaryButton(
            key: const Key('place-order'),
            label: address == null ? 'Add address to continue' : 'Place order & pay',
            loading: _placing,
            onPressed: cart.hasIssues ? null : _placeOrder,
            trailing: Text(formatPaise(cart.totalPaise)),
          ),
        ),
      ),
    );
  }
}
