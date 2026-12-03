import { randomUUID } from 'node:crypto';
import { afterAll, beforeEach, describe, expect, it } from 'vitest';
import {
  api,
  checkout,
  createAddress,
  createMerchant,
  createProduct,
  createTestContext,
  createUser,
  customerWithCart,
  resetDb,
  stockOf,
} from './helpers.js';

const ctx = createTestContext();
afterAll(() => ctx.db.end());
beforeEach(() => resetDb(ctx.db));

describe('checkout', () => {
  it('computes authoritative prices on the server, ignoring client-sent amounts', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, merchantId, { price: 4999 });
    const c = await customerWithCart(ctx, 'cust', [{ productId: p, quantity: 3 }]);

    const res = await api(ctx, 'cust')
      .post('/orders', { address_id: c.addressId, total_paise: 1, price_paise: 1, items: [{ product_id: p, price_paise: 1 }] })
      .set('Idempotency-Key', randomUUID());
    expect(res.status).toBe(201);
    const o = res.body.data.order;
    expect(o).toMatchObject({ status: 'pending_payment', subtotal_paise: 14997, delivery_fee_paise: 2500, total_paise: 17497 }); // below ₹199 → ₹25 fee
    expect(o.items[0]).toMatchObject({ unit_price_paise: 4999, quantity: 3, line_total_paise: 14997 });
    expect(res.body.data.payment.amount_paise).toBe(o.total_paise);
  });

  it('uses the current database price even if it changed after adding to cart', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, merchantId, { price: 1000 });
    const c = await customerWithCart(ctx, 'cust', [{ productId: p, quantity: 1 }]);
    await ctx.db.query('UPDATE products SET price_paise = 1500, mrp_paise = 1500 WHERE id = $1', [p]);
    const res = await checkout(ctx, 'cust', c.addressId);
    expect(res.body.data.order.subtotal_paise).toBe(1500);
  });

  it('reserves stock, records history and clears the cart', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, merchantId, { stock: 5 });
    const c = await customerWithCart(ctx, 'cust', [{ productId: p, quantity: 2 }]);
    const res = await checkout(ctx, 'cust', c.addressId);
    expect(await stockOf(ctx.db, p)).toBe(3);
    expect(res.body.data.order.status_history).toHaveLength(1);
    expect(res.body.data.order.payment_expires_at).toBeTruthy();
    expect((await api(ctx, 'cust').get('/cart')).body.data.items).toHaveLength(0);
  });

  it('rejects insufficient inventory and rolls back every reservation in the order', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    const plenty = await createProduct(ctx.db, merchantId, { name: 'Plenty', stock: 10 });
    const scarce = await createProduct(ctx.db, merchantId, { name: 'Scarce', stock: 1 });
    const c = await customerWithCart(ctx, 'cust', [
      { productId: plenty, quantity: 2 },
      { productId: scarce, quantity: 2 },
    ]);
    const res = await checkout(ctx, 'cust', c.addressId);
    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe('INSUFFICIENT_STOCK');
    expect(res.body.error.details.items).toEqual([expect.objectContaining({ name: 'Scarce', requested: 2, available: 1 })]);
    expect(await stockOf(ctx.db, plenty)).toBe(10); // the successful decrement was rolled back
    expect(await stockOf(ctx.db, scarce)).toBe(1);
    expect((await ctx.db.query('SELECT count(*)::int AS n FROM orders')).rows[0].n).toBe(0);
    expect((await api(ctx, 'cust').get('/cart')).body.data.items).toHaveLength(2); // cart kept for the user to fix
  });

  it('rejects empty carts, unknown addresses, closed stores and out-of-area addresses', async () => {
    const userId = await createUser(ctx.db, 'cust');
    const addressId = await createAddress(ctx.db, userId);
    expect((await checkout(ctx, 'cust', addressId)).body.error.code).toBe('CART_EMPTY');
    expect((await checkout(ctx, 'cust', randomUUID())).status).toBe(404);

    const closed = await createMerchant(ctx.db, 'closed', { isOpen: false });
    const p = await createProduct(ctx.db, closed.merchantId);
    await ctx.db.query('INSERT INTO cart_items (user_id, product_id, quantity) VALUES ($1, $2, 1)', [userId, p]);
    expect((await checkout(ctx, 'cust', addressId)).body.error.code).toBe('STORE_CLOSED');

    await ctx.db.query('UPDATE merchants SET is_open = true, latitude = 13.2, longitude = 77.7 WHERE id = $1', [closed.merchantId]);
    const far = await checkout(ctx, 'cust', addressId);
    expect(far.body.error.code).toBe('OUT_OF_DELIVERY_AREA');
  });

  it('requires a valid Idempotency-Key header', async () => {
    const userId = await createUser(ctx.db, 'cust');
    const addressId = await createAddress(ctx.db, userId);
    const res = await api(ctx, 'cust').post('/orders', { address_id: addressId });
    expect(res.status).toBe(400);
  });

  it('returns the original order when the same request is retried (idempotency)', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, merchantId, { stock: 5 });
    const c = await customerWithCart(ctx, 'cust', [{ productId: p, quantity: 1 }]);
    const key = randomUUID();
    const first = await checkout(ctx, 'cust', c.addressId, key);
    const second = await checkout(ctx, 'cust', c.addressId, key);
    expect(first.status).toBe(201);
    expect(second.status).toBe(200);
    expect(second.body.data.order.id).toBe(first.body.data.order.id);
    expect(second.body.data.payment.provider_order_id).toBe(first.body.data.payment.provider_order_id);
    expect(await stockOf(ctx.db, p)).toBe(4); // reserved once
  });
});

describe('concurrency', () => {
  it('sells the last unit to exactly one of many simultaneous buyers', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, merchantId, { stock: 1 });
    const buyers = await Promise.all(
      Array.from({ length: 8 }, (_, i) => customerWithCart(ctx, `buyer${i}`, [{ productId: p, quantity: 1 }])),
    );
    const results = await Promise.all(buyers.map((b) => checkout(ctx, b.uid, b.addressId)));
    const statuses = results.map((r) => r.status).sort();
    expect(statuses.filter((s) => s === 201)).toHaveLength(1);
    expect(statuses.filter((s) => s === 409)).toHaveLength(7);
    expect(await stockOf(ctx.db, p)).toBe(0);
    const { rows } = await ctx.db.query('SELECT count(*)::int AS n FROM orders');
    expect(rows[0].n).toBe(1);
  });

  it('never oversells when concurrent orders compete for limited stock', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, merchantId, { stock: 5, maxPerOrder: 5 });
    const buyers = await Promise.all(
      Array.from({ length: 6 }, (_, i) => customerWithCart(ctx, `b${i}`, [{ productId: p, quantity: 2 }])),
    );
    const results = await Promise.all(buyers.map((b) => checkout(ctx, b.uid, b.addressId)));
    const won = results.filter((r) => r.status === 201).length;
    expect(won).toBe(2); // 2 × 2 = 4 units; a third would need 6 > 5
    expect(await stockOf(ctx.db, p)).toBe(1);
  });

  it('creates a single order when the same checkout is submitted concurrently (double tap)', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, merchantId, { stock: 10 });
    const c = await customerWithCart(ctx, 'cust', [{ productId: p, quantity: 1 }]);
    const key = randomUUID();
    const results = await Promise.all(Array.from({ length: 5 }, () => checkout(ctx, 'cust', c.addressId, key)));
    const ids = new Set(results.map((r) => r.body.data.order.id));
    expect(ids.size).toBe(1);
    expect(await stockOf(ctx.db, p)).toBe(9);
  });
});
