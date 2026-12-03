import { afterAll, beforeEach, describe, expect, it } from 'vitest';
import { api, createMerchant, createProduct, createTestContext, createUser, resetDb } from './helpers.js';

const ctx = createTestContext();
afterAll(() => ctx.db.end());
beforeEach(() => resetDb(ctx.db));

describe('cart', () => {
  it('adds, updates and removes items with server-computed totals', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    const a = await createProduct(ctx.db, merchantId, { price: 5000 });
    const b = await createProduct(ctx.db, merchantId, { price: 2500 });
    await createUser(ctx.db, 'cust');
    const c = api(ctx, 'cust');

    await c.put(`/cart/items/${a}`, { quantity: 2 });
    let res = await c.put(`/cart/items/${b}`, { quantity: 1 });
    expect(res.body.data).toMatchObject({ item_count: 3, subtotal_paise: 12500, delivery_fee_paise: 2500, total_paise: 15000 });
    expect(res.body.data.free_delivery_remaining_paise).toBe(19900 - 12500);

    res = await c.put(`/cart/items/${a}`, { quantity: 4 }); // update, not add
    expect(res.body.data.subtotal_paise).toBe(22500);
    expect(res.body.data.delivery_fee_paise).toBe(0); // free above ₹199

    res = await c.delete(`/cart/items/${b}`);
    expect(res.body.data.items).toHaveLength(1);
  });

  it('rejects quantities above available stock (409) and above max_per_order (400)', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, merchantId, { stock: 3, maxPerOrder: 5 });
    const q = await createProduct(ctx.db, merchantId, { stock: 50, maxPerOrder: 5 });
    await createUser(ctx.db, 'cust');
    const over = await api(ctx, 'cust').put(`/cart/items/${p}`, { quantity: 4 });
    expect(over.status).toBe(409);
    expect(over.body.error).toMatchObject({ code: 'INSUFFICIENT_STOCK', details: { available: 3 } });
    const max = await api(ctx, 'cust').put(`/cart/items/${q}`, { quantity: 6 });
    expect(max.status).toBe(400);
    expect(max.body.error.code).toBe('EXCEEDS_MAX_PER_ORDER');
  });

  it('keeps a cart to one store unless the customer chooses to replace it', async () => {
    const s1 = await createMerchant(ctx.db, 's1');
    const s2 = await createMerchant(ctx.db, 's2');
    const p1 = await createProduct(ctx.db, s1.merchantId);
    const p2 = await createProduct(ctx.db, s2.merchantId);
    await createUser(ctx.db, 'cust');
    await api(ctx, 'cust').put(`/cart/items/${p1}`, { quantity: 1 });
    const conflict = await api(ctx, 'cust').put(`/cart/items/${p2}`, { quantity: 1 });
    expect(conflict.status).toBe(409);
    expect(conflict.body.error.code).toBe('CART_STORE_CONFLICT');
    const replaced = await api(ctx, 'cust').put(`/cart/items/${p2}`, { quantity: 1, replace_cart: true });
    expect(replaced.body.data.merchant.id).toBe(s2.merchantId);
    expect(replaced.body.data.items).toHaveLength(1);
  });

  it('flags items whose stock dropped after they were added', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, merchantId, { stock: 5 });
    await createUser(ctx.db, 'cust');
    await api(ctx, 'cust').put(`/cart/items/${p}`, { quantity: 4 });
    await ctx.db.query('UPDATE products SET stock_quantity = 2 WHERE id = $1', [p]);
    const res = await api(ctx, 'cust').get('/cart');
    expect(res.body.data.items[0].issue).toBe('insufficient_stock');
    expect(res.body.data.has_issues).toBe(true);
  });

  it('isolates carts between customers', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, merchantId);
    await createUser(ctx.db, 'alice');
    await createUser(ctx.db, 'bob');
    await api(ctx, 'alice').put(`/cart/items/${p}`, { quantity: 2 });
    expect((await api(ctx, 'bob').get('/cart')).body.data.items).toHaveLength(0);
  });
});
