import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../../core/utils/json.dart';
import '../domain/order.dart';

class OrderRepository {
  OrderRepository(this._api);
  final ApiClient _api;

  /// Creates the order from the server-side cart. The same [idempotencyKey] is reused
  /// for retries of one checkout attempt, so a timeout never creates two orders.
  Future<CheckoutResult> create({required String addressId, required String idempotencyKey, String? note}) async {
    final res = await _api.post<Json>(
      '/orders',
      body: {'address_id': addressId, if (note != null && note.trim().isNotEmpty) 'note': note.trim()},
      headers: {'Idempotency-Key': idempotencyKey},
    );
    final data = asJson(res['data']);
    return CheckoutResult(
      order: OrderDetail.fromJson(asJson(data['order'])),
      payment: data['payment'] == null ? null : PaymentSession.fromJson(asJson(data['payment'])),
      replayed: data['replayed'] as bool? ?? false,
    );
  }

  Future<Paged<OrderSummary>> list({String? filter, int page = 1}) async =>
      Paged.fromJson(await _api.get<Json>('/orders', query: {'filter': filter, 'page': page, 'limit': 20}), OrderSummary.fromJson);

  Future<OrderDetail> get(String id) async => OrderDetail.fromJson(asJson((await _api.get<Json>('/orders/$id'))['data']));

  Future<OrderDetail> cancel(String id, {String? reason}) async =>
      OrderDetail.fromJson(asJson((await _api.post<Json>('/orders/$id/cancel', body: {'reason': ?reason}))['data']));

  Future<PaymentSession> startPayment(String orderId) async =>
      PaymentSession.fromJson(asJson((await _api.post<Json>('/orders/$orderId/payments'))['data']));

  /// Server verifies the gateway signature; returns the updated order.
  Future<({OrderDetail order, bool alreadyProcessed})> verify(GatewayResult r) async {
    final res = await _api.post<Json>('/payments/verify', body: {
      'provider_order_id': r.providerOrderId,
      'provider_payment_id': r.providerPaymentId,
      'signature': r.signature,
    });
    final data = asJson(res['data']);
    return (order: OrderDetail.fromJson(asJson(data['order'])), alreadyProcessed: data['already_processed'] as bool? ?? false);
  }

  Future<OrderDetail> reportFailure(String providerOrderId, String reason) async =>
      OrderDetail.fromJson(asJson((await _api.post<Json>('/payments/failure', body: {'provider_order_id': providerOrderId, 'reason': reason}))['data']));

  /// SIMULATED gateway only (PAYMENT_PROVIDER=simulated): asks the test gateway to
  /// approve or decline. A decline surfaces as ApiException code PAYMENT_DECLINED.
  Future<GatewayResult> simulatedPay(String providerOrderId, {required bool succeed}) async {
    final res = await _api.post<Json>('/simulated-gateway/pay', body: {'provider_order_id': providerOrderId, 'outcome': succeed ? 'success' : 'failure'});
    final data = asJson(res['data']);
    return GatewayResult(
      providerOrderId: data['provider_order_id'] as String,
      providerPaymentId: data['provider_payment_id'] as String,
      signature: data['signature'] as String,
    );
  }
}

final orderRepositoryProvider = Provider((ref) => OrderRepository(ref.watch(apiClientProvider)));
