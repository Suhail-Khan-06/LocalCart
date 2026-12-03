import { afterAll, beforeEach, describe, expect, it } from 'vitest';
import { api, createCategory, createMerchant, createProduct, createTestContext, placedOrder, resetDb, stockOf } from './helpers.js';

const ctx = createTestContext();
afterAll(() => ctx.db.end());
beforeEach(() => resetDb(ctx.db));

const PNG_1x1 = Buffer.from(
  '89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000d49444154789c6360000002000154a24f5d0000000049454e44ae426082',
  'hex',
);

describe('merchant products', () => {
  it('creates a product with validation and defaults MRP to the price', async () => {
    await createMerchant(ctx.db, 'shop');
    const categoryId = await createCategory(ctx.db, 'fruits');
    const m = api(ctx, 'shop');

    const invalid = await m.post('/merchant/products', { category_id: categoryId, name: 'X', price_paise: 50 });
    expect(invalid.status).toBe(400);
    expect(invalid.body.error.code).toBe('VALIDATION_ERROR');

    const badMrp = await m.post('/merchant/products', { category_id: categoryId, name: 'Mango', price_paise: 10000, mrp_paise: 9000 });
    expect(badMrp.status).toBe(400);

    const ok = await m.post('/merchant/products', { category_id: categoryId, name: 'Mango', price_paise: 10000, stock_quantity: 7 });
    expect(ok.status).toBe(201);
    expect(ok.body.data).toMatchObject({ name: 'Mango', price_paise: 10000, mrp_paise: 10000, stock_quantity: 7, is_active: true });
  });

  it('updates its own product but cannot see or edit another merchant’s product (404)', async () => {
    const mine = await createMerchant(ctx.db, 'mine');
    const other = await createMerchant(ctx.db, 'other');
    const myProduct = await createProduct(ctx.db, mine.merchantId, { price: 5000 });
    const theirProduct = await createProduct(ctx.db, other.merchantId);

    const upd = await api(ctx, 'mine').patch(`/merchant/products/${myProduct}`, { price_paise: 6000, is_active: false });
    expect(upd.body.data).toMatchObject({ price_paise: 6000, mrp_paise: 6000, is_active: false });

    expect((await api(ctx, 'mine').get(`/merchant/products/${theirProduct}`)).status).toBe(404);
    expect((await api(ctx, 'mine').patch(`/merchant/products/${theirProduct}`, { price_paise: 1000 })).status).toBe(404);
    expect((await api(ctx, 'mine').post(`/merchant/products/${theirProduct}/stock`, { mode: 'set', quantity: 0 })).status).toBe(404);
    const list = await api(ctx, 'mine').get('/merchant/products');
    expect(list.body.data.map((p: { id: string }) => p.id)).toEqual([myProduct]);
  });

  it('never accepts stock_quantity through PATCH (only via the atomic stock endpoint)', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId, { stock: 5 });
    const res = await api(ctx, 'shop').patch(`/merchant/products/${p}`, { stock_quantity: 999 });
    expect(res.status).toBe(400);
    expect(await stockOf(ctx.db, p)).toBe(5);
  });

  it('adjusts stock atomically and never below zero', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId, { stock: 5 });
    const s = api(ctx, 'shop');
    expect((await s.post(`/merchant/products/${p}/stock`, { mode: 'delta', quantity: 10 })).body.data.stock_quantity).toBe(15);
    const neg = await s.post(`/merchant/products/${p}/stock`, { mode: 'delta', quantity: -16 });
    expect(neg.status).toBe(409);
    expect(await stockOf(ctx.db, p)).toBe(15);
    // 20 concurrent +1 adjustments must all apply (no lost updates)
    await Promise.all(Array.from({ length: 20 }, () => s.post(`/merchant/products/${p}/stock`, { mode: 'delta', quantity: 1 })));
    expect(await stockOf(ctx.db, p)).toBe(35);
  });

  it('keeps historical order prices when the merchant changes the price', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId, { price: 5000 });
    const { orderId } = await placedOrder(ctx, 'cust', p, 2);
    await api(ctx, 'shop').patch(`/merchant/products/${p}`, { price_paise: 9900, name: 'Renamed' });
    const order = await api(ctx, 'cust').get(`/orders/${orderId}`);
    expect(order.body.data.items[0]).toMatchObject({ unit_price_paise: 5000, line_total_paise: 10000 });
    expect(order.body.data.items[0].product_name).toBe('Test Product');
  });
});

describe('merchant product images', () => {
  it('accepts a real PNG and rejects non-image bytes disguised as images', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId);
    const ok = await api(ctx, 'shop').post(`/merchant/products/${p}/images`).attach('image', PNG_1x1, { filename: 'a.png', contentType: 'image/png' });
    expect(ok.status).toBe(201);
    expect(ok.body.data.images).toHaveLength(1);
    expect(ok.body.data.images[0].url).toMatch(/^\/uploads\/.+\.png$/);

    const fake = await api(ctx, 'shop')
      .post(`/merchant/products/${p}/images`)
      .attach('image', Buffer.from('<?php echo "pwned"; ?>'), { filename: 'evil.png', contentType: 'image/png' });
    expect(fake.status).toBe(415);

    const del = await api(ctx, 'shop').delete(`/merchant/products/${p}/images/${ok.body.data.images[0].id}`);
    expect(del.body.data.images).toHaveLength(0);
  });
});

describe('merchant analytics', () => {
  it('reports revenue from paid orders only', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const p = await createProduct(ctx.db, m.merchantId, { price: 10000, stock: 10 });
    await placedOrder(ctx, 'c1', p, 1); // ₹100 + ₹25 delivery
    const res = await api(ctx, 'shop').get('/merchant/analytics?days=7');
    expect(res.status).toBe(200);
    expect(res.body.data.summary).toMatchObject({ orders: 1, revenue_paise: 12500 });
    expect(res.body.data.today.orders).toBe(1);
    expect(res.body.data.daily).toHaveLength(7);
    expect(res.body.data.open_orders.placed).toBe(1);
    expect(res.body.data.top_products[0]).toMatchObject({ units: 1 });
  });
});
