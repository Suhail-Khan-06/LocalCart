import { afterAll, beforeEach, describe, expect, it } from 'vitest';
import { api, checkout, createMerchant, createProduct, createTestContext, createUser, customerWithCart, placedOrder, resetDb, stockOf } from './helpers.js';

const ctx = createTestContext();
afterAll(() => ctx.db.end());
beforeEach(() => resetDb(ctx.db));

describe('order status transitions', () => {
  it('walks the full merchant flow and records a timeline', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId);
    const { orderId } = await placedOrder(ctx, 'cust', p);
    for (const status of ['accepted', 'packed', 'out_for_delivery', 'delivered']) {
      const res = await api(ctx, 'shop').post(`/merchant/orders/${orderId}/status`, { status });
      expect(res.status, status).toBe(200);
      expect(res.body.data.status).toBe(status);
    }
    const order = await api(ctx, 'cust').get(`/orders/${orderId}`);
    expect(order.body.data.status_history.map((h: { to_status: string }) => h.to_status)).toEqual([
      'pending_payment', 'placed', 'accepted', 'packed', 'out_for_delivery', 'delivered',
    ]);
    expect(order.body.data.delivered_at).toBeTruthy();
    expect(order.body.data.can_cancel).toBe(false);
  });

  it('rejects invalid transitions with 409 and lists the allowed ones', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId);
    const { orderId } = await placedOrder(ctx, 'cust', p);
    const skip = await api(ctx, 'shop').post(`/merchant/orders/${orderId}/status`, { status: 'delivered' });
    expect(skip.status).toBe(409);
    expect(skip.body.error).toMatchObject({ code: 'INVALID_STATUS_TRANSITION', details: { allowed: ['accepted', 'cancelled'] } });
    // merchants cannot mark an order as paid
    expect((await api(ctx, 'shop').post(`/merchant/orders/${orderId}/status`, { status: 'placed' })).status).toBe(409);
  });

  it('hides unpaid orders from merchants', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId);
    const c = await customerWithCart(ctx, 'cust', [{ productId: p, quantity: 1 }]);
    const res = await checkout(ctx, 'cust', c.addressId);
    expect((await api(ctx, 'shop').get('/merchant/orders')).body.total).toBe(0);
    expect((await api(ctx, 'shop').post(`/merchant/orders/${res.body.data.order.id}/status`, { status: 'accepted' })).status).toBe(404);
  });

  it('isolates orders between merchants and between customers', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    await createMerchant(ctx.db, 'rival');
    const p = await createProduct(ctx.db, m.merchantId);
    const { orderId } = await placedOrder(ctx, 'cust', p);
    await createUser(ctx.db, 'other-cust');

    expect((await api(ctx, 'rival').get(`/merchant/orders/${orderId}`)).status).toBe(404);
    expect((await api(ctx, 'rival').post(`/merchant/orders/${orderId}/status`, { status: 'accepted' })).status).toBe(404);
    expect((await api(ctx, 'rival').get('/merchant/orders')).body.total).toBe(0);

    expect((await api(ctx, 'other-cust').get(`/orders/${orderId}`)).status).toBe(404);
    expect((await api(ctx, 'other-cust').post(`/orders/${orderId}/cancel`)).status).toBe(404);
    expect((await api(ctx, 'other-cust').get('/orders')).body.total).toBe(0);
  });

  it('lets a customer cancel a placed order: stock restored, payment refunded, merchant notified', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId, { stock: 5 });
    const { orderId } = await placedOrder(ctx, 'cust', p, 2);
    expect(await stockOf(ctx.db, p)).toBe(3);
    const res = await api(ctx, 'cust').post(`/orders/${orderId}/cancel`, { reason: 'Ordered by mistake' });
    expect(res.body.data).toMatchObject({ status: 'cancelled', cancel_reason: 'Ordered by mistake', payment: { status: 'refunded' } });
    expect(await stockOf(ctx.db, p)).toBe(5);
    const note = await ctx.db.query(`SELECT title FROM notifications n JOIN users u ON u.id = n.user_id WHERE u.firebase_uid = 'shop'
                                     AND n.title LIKE '%cancelled%'`);
    expect(note.rowCount).toBe(1);
  });

  it('does not let a customer cancel once the merchant accepted', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId);
    const { orderId } = await placedOrder(ctx, 'cust', p);
    await api(ctx, 'shop').post(`/merchant/orders/${orderId}/status`, { status: 'accepted' });
    const res = await api(ctx, 'cust').post(`/orders/${orderId}/cancel`);
    expect(res.status).toBe(409);
  });

  it('merchant rejection restores stock exactly once even if requested concurrently', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId, { stock: 4 });
    const { orderId } = await placedOrder(ctx, 'cust', p, 3);
    const results = await Promise.all(
      Array.from({ length: 4 }, () => api(ctx, 'shop').post(`/merchant/orders/${orderId}/status`, { status: 'cancelled' })),
    );
    expect(results.filter((r) => r.status === 200)).toHaveLength(1);
    expect(results.filter((r) => r.status === 409)).toHaveLength(3);
    expect(await stockOf(ctx.db, p)).toBe(4); // +3 once, not +12
  });

  it('expires unpaid orders after the payment window and releases their stock', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId, { stock: 2 });
    const c = await customerWithCart(ctx, 'cust', [{ productId: p, quantity: 2 }]);
    const res = await checkout(ctx, 'cust', c.addressId);
    expect(await stockOf(ctx.db, p)).toBe(0);

    expect(await ctx.services.orders.expireStaleOrders()).toBe(0); // still within the window
    await ctx.db.query(`UPDATE orders SET payment_expires_at = now() - interval '1 second'`);
    expect(await ctx.services.orders.expireStaleOrders()).toBe(1);
    expect(await stockOf(ctx.db, p)).toBe(2);
    const order = await api(ctx, 'cust').get(`/orders/${res.body.data.order.id}`);
    expect(order.body.data).toMatchObject({ status: 'expired', payment: { status: 'failed', failure_reason: 'order_expired' } });
    expect(await ctx.services.orders.expireStaleOrders()).toBe(0); // idempotent
  });

  it('customer can cancel an unpaid order; reservation is released', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId, { stock: 3 });
    const c = await customerWithCart(ctx, 'cust', [{ productId: p, quantity: 3 }]);
    const res = await checkout(ctx, 'cust', c.addressId);
    const cancelled = await api(ctx, 'cust').post(`/orders/${res.body.data.order.id}/cancel`);
    expect(cancelled.body.data.status).toBe('cancelled');
    expect(await stockOf(ctx.db, p)).toBe(3);
  });

  it('lists customer orders filtered by active/past', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId, { stock: 10 });
    const first = await placedOrder(ctx, 'cust', p);
    await api(ctx, 'cust').post(`/orders/${first.orderId}/cancel`);
    await ctx.db.query('INSERT INTO cart_items (user_id, product_id, quantity) VALUES ($1, $2, 1)', [first.userId, p]);
    await checkout(ctx, 'cust', first.addressId);
    expect((await api(ctx, 'cust').get('/orders')).body.total).toBe(2);
    expect((await api(ctx, 'cust').get('/orders?filter=active')).body.data[0].status).toBe('pending_payment');
    expect((await api(ctx, 'cust').get('/orders?filter=past')).body.data[0].status).toBe('cancelled');
  });
});
