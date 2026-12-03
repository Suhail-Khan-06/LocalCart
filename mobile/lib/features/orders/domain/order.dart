import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/utils/json.dart';

enum OrderStatus {
  pendingPayment('pending_payment', 'Awaiting payment', AppColors.warning, AppColors.warningSoft, Icons.schedule_rounded),
  placed('placed', 'Placed', AppColors.info, AppColors.infoSoft, Icons.receipt_long_rounded),
  accepted('accepted', 'Accepted', AppColors.info, AppColors.infoSoft, Icons.thumb_up_alt_outlined),
  packed('packed', 'Packed', AppColors.brand, AppColors.brandSoft, Icons.inventory_2_outlined),
  outForDelivery('out_for_delivery', 'Out for delivery', AppColors.brand, AppColors.brandSoft, Icons.delivery_dining_rounded),
  delivered('delivered', 'Delivered', AppColors.success, AppColors.successSoft, Icons.check_circle_rounded),
  cancelled('cancelled', 'Cancelled', AppColors.danger, AppColors.dangerSoft, Icons.cancel_outlined),
  expired('expired', 'Expired', AppColors.inkSecondary, AppColors.surfaceMuted, Icons.timer_off_outlined);

  const OrderStatus(this.api, this.label, this.color, this.background, this.icon);
  final String api;
  final String label;
  final Color color;
  final Color background;
  final IconData icon;

  static OrderStatus parse(String v) => values.firstWhere((s) => s.api == v);

  bool get isTerminal => this == delivered || this == cancelled || this == expired;

  /// The happy-path progression shown in the tracking timeline.
  static const fulfilmentSteps = [placed, accepted, packed, outForDelivery, delivered];

  /// Merchant-facing verb for moving an order *to* this status.
  String get merchantAction => switch (this) {
    accepted => 'Accept order',
    packed => 'Mark as packed',
    outForDelivery => 'Out for delivery',
    delivered => 'Mark delivered',
    cancelled => 'Reject order',
    _ => label,
  };
}

class OrderSummary {
  const OrderSummary({
    required this.id,
    required this.orderNumber,
    required this.status,
    required this.itemCount,
    required this.totalPaise,
    required this.createdAt,
    required this.storeName,
    required this.previewImages,
    this.placedAt,
    this.paymentExpiresAt,
    this.customerName,
  });

  final String id;
  final String orderNumber;
  final OrderStatus status;
  final int itemCount;
  final int totalPaise;
  final DateTime createdAt;
  final DateTime? placedAt;
  final DateTime? paymentExpiresAt;
  final String storeName;
  final String? customerName;
  final List<String> previewImages;

  factory OrderSummary.fromJson(Json j) => OrderSummary(
    id: j['id'] as String,
    orderNumber: j['order_number'] as String,
    status: OrderStatus.parse(j['status'] as String),
    itemCount: j['item_count'] as int,
    totalPaise: j['total_paise'] as int,
    createdAt: asDate(j['created_at'])!,
    placedAt: asDate(j['placed_at']),
    paymentExpiresAt: asDate(j['payment_expires_at']),
    storeName: asJson(j['merchant'])['name'] as String,
    customerName: j['customer_name'] as String?,
    previewImages: (j['preview_images'] as List? ?? const []).cast<String>(),
  );
}

class OrderItem {
  const OrderItem({required this.productName, required this.unitLabel, required this.unitPricePaise, required this.quantity, required this.lineTotalPaise, this.productId, this.imageUrl});
  final String? productId;
  final String productName;
  final String unitLabel;
  final String? imageUrl;
  final int unitPricePaise;
  final int quantity;
  final int lineTotalPaise;

  factory OrderItem.fromJson(Json j) => OrderItem(
    productId: j['product_id'] as String?,
    productName: j['product_name'] as String,
    unitLabel: j['unit_label'] as String,
    imageUrl: j['image_url'] as String?,
    unitPricePaise: j['unit_price_paise'] as int,
    quantity: j['quantity'] as int,
    lineTotalPaise: j['line_total_paise'] as int,
  );
}

class StatusEvent {
  const StatusEvent({required this.to, required this.at, required this.actor, this.from, this.note});
  final OrderStatus? from;
  final OrderStatus to;
  final DateTime at;
  final String actor; // customer | merchant | system
  final String? note;

  factory StatusEvent.fromJson(Json j) => StatusEvent(
    from: j['from_status'] == null ? null : OrderStatus.parse(j['from_status'] as String),
    to: OrderStatus.parse(j['to_status'] as String),
    at: asDate(j['created_at'])!,
    actor: j['actor'] as String? ?? 'system',
    note: j['note'] as String?,
  );
}

class PaymentInfo {
  const PaymentInfo({required this.provider, required this.status, required this.amountPaise, this.providerOrderId, this.failureReason});
  final String provider;
  final String status; // created | captured | failed | refund_pending | refunded
  final int amountPaise;
  final String? providerOrderId;
  final String? failureReason;

  bool get isSimulated => provider == 'simulated';
  String get statusLabel => switch (status) {
    'captured' => 'Paid',
    'failed' => 'Failed',
    'refund_pending' => 'Refund pending',
    'refunded' => isSimulated ? 'Refunded (simulated)' : 'Refunded',
    _ => 'Not paid',
  };

  factory PaymentInfo.fromJson(Json j) => PaymentInfo(
    provider: j['provider'] as String,
    status: j['status'] as String,
    amountPaise: j['amount_paise'] as int,
    providerOrderId: j['provider_order_id'] as String?,
    failureReason: j['failure_reason'] as String?,
  );
}

class OrderParty {
  const OrderParty({this.name, this.phone, this.addressLine, this.latitude, this.longitude});
  final String? name;
  final String? phone;
  final String? addressLine;
  final double? latitude;
  final double? longitude;

  factory OrderParty.fromJson(Json j) => OrderParty(
    name: j['name'] as String?,
    phone: j['phone'] as String?,
    addressLine: j['address_line'] as String?,
    latitude: asDouble(j['latitude']),
    longitude: asDouble(j['longitude']),
  );
}

class OrderDetail {
  const OrderDetail({
    required this.id,
    required this.orderNumber,
    required this.status,
    required this.itemCount,
    required this.subtotalPaise,
    required this.deliveryFeePaise,
    required this.totalPaise,
    required this.deliveryAddress,
    required this.items,
    required this.history,
    required this.store,
    required this.createdAt,
    required this.allowedTransitions,
    required this.canCancel,
    this.customer,
    this.customerNote,
    this.payment,
    this.paymentExpiresAt,
    this.placedAt,
    this.deliveredAt,
    this.cancelReason,
  });

  final String id;
  final String orderNumber;
  final OrderStatus status;
  final int itemCount;
  final int subtotalPaise;
  final int deliveryFeePaise;
  final int totalPaise;
  final Json deliveryAddress;
  final String? customerNote;
  final List<OrderItem> items;
  final List<StatusEvent> history;
  final OrderParty store;
  final OrderParty? customer;
  final PaymentInfo? payment;
  final DateTime createdAt;
  final DateTime? paymentExpiresAt;
  final DateTime? placedAt;
  final DateTime? deliveredAt;
  final String? cancelReason;
  final List<OrderStatus> allowedTransitions;
  final bool canCancel;

  bool get awaitingPayment => status == OrderStatus.pendingPayment;
  String get storeName => store.name ?? 'the store';

  DateTime? timeOf(OrderStatus s) => history.where((e) => e.to == s).firstOrNull?.at;

  String get addressText => [
    deliveryAddress['line1'],
    deliveryAddress['line2'],
    deliveryAddress['landmark'],
    '${deliveryAddress['city']} ${deliveryAddress['pincode']}',
  ].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');

  factory OrderDetail.fromJson(Json j) => OrderDetail(
    id: j['id'] as String,
    orderNumber: j['order_number'] as String,
    status: OrderStatus.parse(j['status'] as String),
    itemCount: j['item_count'] as int,
    subtotalPaise: j['subtotal_paise'] as int,
    deliveryFeePaise: j['delivery_fee_paise'] as int,
    totalPaise: j['total_paise'] as int,
    deliveryAddress: asJson(j['delivery_address']),
    customerNote: j['customer_note'] as String?,
    items: asJsonList(j['items']).map(OrderItem.fromJson).toList(),
    history: asJsonList(j['status_history']).map(StatusEvent.fromJson).toList(),
    store: OrderParty.fromJson(asJson(j['merchant'])),
    customer: j['customer'] == null ? null : OrderParty.fromJson(asJson(j['customer'])),
    payment: j['payment'] == null ? null : PaymentInfo.fromJson(asJson(j['payment'])),
    createdAt: asDate(j['created_at'])!,
    paymentExpiresAt: asDate(j['payment_expires_at']),
    placedAt: asDate(j['placed_at']),
    deliveredAt: asDate(j['delivered_at']),
    cancelReason: j['cancel_reason'] as String?,
    allowedTransitions: (j['allowed_transitions'] as List? ?? const []).map((s) => OrderStatus.parse(s as String)).toList(),
    canCancel: j['can_cancel'] as bool? ?? false,
  );
}

/// Everything the app needs to open checkout for an unpaid order.
class PaymentSession {
  const PaymentSession({
    required this.provider,
    required this.providerOrderId,
    required this.amountPaise,
    required this.isSimulated,
    required this.isTestMode,
    required this.orderNumber,
    this.keyId,
    this.expiresAt,
    this.prefillName,
    this.prefillEmail,
  });

  final String provider;
  final String providerOrderId;
  final int amountPaise;
  final String? keyId;
  final bool isSimulated;
  final bool isTestMode;
  final DateTime? expiresAt;
  final String orderNumber;
  final String? prefillName;
  final String? prefillEmail;

  factory PaymentSession.fromJson(Json j) {
    final prefill = j['prefill'] is Map ? asJson(j['prefill']) : const <String, dynamic>{};
    return PaymentSession(
      provider: j['provider'] as String,
      providerOrderId: j['provider_order_id'] as String,
      amountPaise: j['amount_paise'] as int,
      keyId: j['key_id'] as String?,
      isSimulated: j['is_simulated'] as bool? ?? false,
      isTestMode: j['is_test_mode'] as bool? ?? true,
      expiresAt: asDate(j['expires_at']),
      orderNumber: j['order_number'] as String,
      prefillName: prefill['name'] as String?,
      prefillEmail: prefill['email'] as String?,
    );
  }
}

class CheckoutResult {
  const CheckoutResult({required this.order, this.payment, required this.replayed});
  final OrderDetail order;
  final PaymentSession? payment;
  final bool replayed;
}

/// Signed result from the payment gateway (Razorpay or the simulated gateway).
class GatewayResult {
  const GatewayResult({required this.providerOrderId, required this.providerPaymentId, required this.signature});
  final String providerOrderId;
  final String providerPaymentId;
  final String signature;
}
