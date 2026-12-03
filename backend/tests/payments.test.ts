import { afterAll, beforeEach, describe, expect, it } from 'vitest';
import { api, checkout, createMerchant, createProduct, createTestContext, createUser, customerWithCart, resetDb, signedPayment, stockOf } from './helpers.js';

const ctx = createTestContext();
afterAll(() => ctx.db.end());
beforeEach(() => resetDb(ctx.db));

async function pendingOrder(uid = 'cust', stock = 5) {
  const { merchantId } = await createMerchant(ctx.db, `shop-${uid}`);
  const productId = await createProduct(ctx.db, merchantId, { stock });
  const c = await customerWithCart(ctx, uid, [{ productId, quantity: 1 }]);
  const res = await checkout(ctx, uid, c.addressId);
  return { productId, orderId: res.body.data.order.id as string, providerOrderId: res.body.data.payment.provider_order_id as string };
}

describe('payment confirmation', () => {
  it('confirms a correctly signed payment and places the order', async () => {
    const o = await pendingOrder();
    const res = await api(ctx, 'cust').post('/payments/verify', signedPayment(ctx, o.providerOrderId));
    expect(res.status).toBe(200);
    expect(res.body.data.already_processed).toBe(false);
    expect(res.body.data.order).toMatchObject({ status: 'placed', payment: { status: 'captured' } });
    expect(res.body.data.order.placed_at).toBeTruthy();
    const notes = await ctx.db.query(`SELECT type FROM notifications ORDER BY type`);
    expect(notes.rows.map((r) => r.type)).toEqual(['merchant_order', 'order_status']);
  });

  it('rejects a payment whose signature does not match (no state change)', async () => {
    const o = await pendingOrder();
    const pay = signedPayment(ctx, o.providerOrderId);
    const tampered = { ...pay, provider_payment_id: 'sim_pay_other' };
    const res = await api(ctx, 'cust').post('/payments/verify', tampered);
    expect(res.status).toBe(400);
    expect(res.body.error.code).toBe('INVALID_PAYMENT_SIGNATURE');
    expect((await api(ctx, 'cust').get(`/orders/${o.orderId}`)).body.data.status).toBe('pending_payment');
  });

  it('treats duplicate confirmations as idempotent — no duplicate effects', async () => {
    const o = await pendingOrder();
    const pay = signedPayment(ctx, o.providerOrderId);
    await api(ctx, 'cust').post('/payments/verify', pay);
    const again = await api(ctx, 'cust').post('/payments/verify', pay);
    expect(again.status).toBe(200);
    expect(again.body.data.already_processed).toBe(true);
    const counts = await ctx.db.query(
      `SELECT (SELECT count(*)::int FROM order_status_history WHERE to_status = 'placed') AS placed,
              (SELECT count(*)::int FROM notifications) AS notes,
              (SELECT count(*)::int FROM payments WHERE status = 'captured') AS captured`,
    );
    expect(counts.rows[0]).toEqual({ placed: 1, notes: 2, captured: 1 });
  });

  it('processes concurrent duplicate confirmations exactly once', async () => {
    const o = await pendingOrder();
    const pay = signedPayment(ctx, o.providerOrderId);
    const results = await Promise.all(Array.from({ length: 6 }, () => api(ctx, 'cust').post('/payments/verify', pay)));
    expect(results.every((r) => r.status === 200)).toBe(true);
    expect(results.filter((r) => r.body.data.already_processed === false)).toHaveLength(1);
    const placed = await ctx.db.query(`SELECT count(*)::int AS n FROM order_status_history WHERE to_status = 'placed'`);
    expect(placed.rows[0].n).toBe(1);
  });

  it('a second, different payment for an already-paid order is flagged for refund', async () => {
    const o = await pendingOrder();
    await api(ctx, 'cust').post('/payments/verify', signedPayment(ctx, o.providerOrderId));
    const second = await api(ctx, 'cust').post('/payments/verify', signedPayment(ctx, o.providerOrderId));
    expect(second.status).toBe(409);
    expect(second.body.error.code).toBe('PAYMENT_ALREADY_PROCESSED');
  });

  it('records a failed payment, keeps the order payable, and allows a successful retry', async () => {
    const o = await pendingOrder();
    const declined = await api(ctx, 'cust').post('/simulated-gateway/pay', { provider_order_id: o.providerOrderId, outcome: 'failure' });
    expect(declined.status).toBe(402);
    const failed = await api(ctx, 'cust').post('/payments/failure', { provider_order_id: o.providerOrderId, reason: 'card_declined' });
    expect(failed.body.data).toMatchObject({ status: 'pending_payment', payment: { status: 'failed', failure_reason: 'card_declined' } });

    const retry = await api(ctx, 'cust').post(`/orders/${o.orderId}/payments`);
    expect(retry.body.data.provider_order_id).toBe(o.providerOrderId);
    const gw = await api(ctx, 'cust').post('/simulated-gateway/pay', { provider_order_id: o.providerOrderId, outcome: 'success' });
    const ok = await api(ctx, 'cust').post('/payments/verify', {
      provider_order_id: gw.body.data.provider_order_id,
      provider_payment_id: gw.body.data.provider_payment_id,
      signature: gw.body.data.signature,
    });
    expect(ok.body.data.order.status).toBe('placed');
  });

  it('a late failure report cannot downgrade a captured payment', async () => {
    const o = await pendingOrder();
    await api(ctx, 'cust').post('/payments/verify', signedPayment(ctx, o.providerOrderId));
    const late = await api(ctx, 'cust').post('/payments/failure', { provider_order_id: o.providerOrderId, reason: 'late' });
    expect(late.body.data).toMatchObject({ status: 'placed', payment: { status: 'captured' } });
  });

  it('refunds a payment that arrives after the order expired and released its stock', async () => {
    const o = await pendingOrder('cust', 1);
    await ctx.db.query(`UPDATE orders SET payment_expires_at = now() - interval '1 minute' WHERE id = $1`, [o.orderId]);
    expect(await ctx.services.orders.expireStaleOrders()).toBe(1);
    expect(await stockOf(ctx.db, o.productId)).toBe(1);

    const late = await api(ctx, 'cust').post('/payments/verify', signedPayment(ctx, o.providerOrderId));
    expect(late.status).toBe(409);
    expect(late.body.error).toMatchObject({ code: 'ORDER_NOT_PAYABLE', details: { payment_status: 'refunded' } });
    const order = await api(ctx, 'cust').get(`/orders/${o.orderId}`);
    expect(order.body.data.status).toBe('expired');
    expect(await stockOf(ctx.db, o.productId)).toBe(1); // not re-reserved
  });

  it('prevents other customers from confirming, failing or paying someone else’s order', async () => {
    const o = await pendingOrder();
    await createUser(ctx.db, 'intruder');
    const pay = signedPayment(ctx, o.providerOrderId);
    expect((await api(ctx, 'intruder').post('/payments/verify', pay)).status).toBe(404);
    expect((await api(ctx, 'intruder').post('/payments/failure', { provider_order_id: o.providerOrderId })).status).toBe(404);
    expect((await api(ctx, 'intruder').post('/simulated-gateway/pay', { provider_order_id: o.providerOrderId, outcome: 'success' })).status).toBe(404);
    expect((await api(ctx, 'intruder').post(`/orders/${o.orderId}/payments`)).status).toBe(404);
  });
});
