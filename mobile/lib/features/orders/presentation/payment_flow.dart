import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/buttons.dart';
import '../data/order_repository.dart';
import '../domain/order.dart';

enum PaymentOutcome { paid, failed, dismissed }

class PaymentResult {
  const PaymentResult(this.outcome, {this.order, this.message});
  final PaymentOutcome outcome;
  final OrderDetail? order;
  final String? message;
}

/// Runs the checkout UI for a payment session and reports the verified result.
///
/// The app never decides that a payment succeeded: the gateway returns a signed
/// result and the server verifies the HMAC signature before marking the order paid.
Future<PaymentResult> runPayment(BuildContext context, WidgetRef ref, PaymentSession session) async {
  if (!session.isSimulated) {
    // The Razorpay test-mode checkout SDK is wired in a later phase; until then the
    // backend runs with PAYMENT_PROVIDER=simulated.
    return const PaymentResult(PaymentOutcome.failed, message: 'Razorpay checkout is not available in this build.');
  }
  final choice = await showModalBottomSheet<bool>(
    context: context,
    isDismissible: true,
    isScrollControlled: true,
    builder: (_) => SimulatedPaymentSheet(session: session),
  );
  if (choice == null) return const PaymentResult(PaymentOutcome.dismissed);

  final repo = ref.read(orderRepositoryProvider);
  try {
    final signed = await repo.simulatedPay(session.providerOrderId, succeed: choice);
    final verified = await repo.verify(signed);
    return PaymentResult(PaymentOutcome.paid, order: verified.order);
  } on ApiException catch (e) {
    if (e.code == 'PAYMENT_DECLINED') {
      // Record the failure so the order shows it; the customer can retry until the window closes.
      try {
        final order = await repo.reportFailure(session.providerOrderId, 'simulated_decline');
        return PaymentResult(PaymentOutcome.failed, order: order, message: 'Payment was declined (simulated).');
      } on ApiException catch (e2) {
        return PaymentResult(PaymentOutcome.failed, message: e2.message);
      }
    }
    return PaymentResult(PaymentOutcome.failed, message: e.message);
  }
}

/// Stand-in for a hosted payment page. Clearly labelled: no real money moves.
class SimulatedPaymentSheet extends StatelessWidget {
  const SimulatedPaymentSheet({super.key, required this.session});
  final PaymentSession session;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              key: const Key('simulated-payment-banner'),
              padding: const EdgeInsets.all(Space.sm),
              decoration: BoxDecoration(
                color: AppColors.accentSoft,
                borderRadius: BorderRadius.circular(Radii.sm),
                border: Border.all(color: AppColors.accent),
              ),
              child: Row(
                children: [
                  const Icon(Icons.science_outlined, color: AppColors.onAccent),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Text(
                      'SIMULATED PAYMENT — demo gateway, no real money is charged.',
                      style: AppText.label.copyWith(color: AppColors.onAccent),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.md),
            Text('Order ${session.orderNumber}', style: AppText.small),
            const SizedBox(height: 4),
            Text(formatPaise(session.amountPaise), style: AppText.display),
            if (session.expiresAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Stock is held for you until ${formatTime(session.expiresAt!)}', style: AppText.caption),
              ),
            const SizedBox(height: Space.lg),
            PrimaryButton(
              key: const Key('simulate-success'),
              label: 'Pay ${formatPaise(session.amountPaise)}',
              icon: Icons.lock_outline_rounded,
              onPressed: () => Navigator.pop(context, true),
            ),
            const SizedBox(height: Space.xs),
            TextButton(
              key: const Key('simulate-failure'),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Simulate a declined payment'),
            ),
            const SizedBox(height: Space.xs),
            Text(
              'The server signs the result with HMAC-SHA256 and verifies it exactly as it would a Razorpay signature.',
              style: AppText.caption.copyWith(color: AppColors.inkTertiary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
