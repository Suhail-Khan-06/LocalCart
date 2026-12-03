import { afterAll, beforeEach, describe, expect, it } from 'vitest';
import { api, createMerchant, createProduct, createTestContext, resetDb } from './helpers.js';

const ctx = createTestContext();
afterAll(() => ctx.db.end());
beforeEach(() => resetDb(ctx.db));

describe('catalogue', () => {
  it('lists active products only, with filters, sorting and pagination', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    await createProduct(ctx.db, merchantId, { name: 'Apple', price: 3000, category: 'fruits' });
    await createProduct(ctx.db, merchantId, { name: 'Banana', price: 1000, category: 'fruits' });
    await createProduct(ctx.db, merchantId, { name: 'Bread', price: 4500, category: 'bakery' });
    await createProduct(ctx.db, merchantId, { name: 'Hidden', price: 100, active: false });

    const all = await api(ctx).get('/products?sort=price_asc');
    expect(all.body.total).toBe(3);
    expect(all.body.data.map((p: { name: string }) => p.name)).toEqual(['Banana', 'Apple', 'Bread']);

    const fruits = await api(ctx).get('/products?category=fruits&sort=price_desc');
    expect(fruits.body.data.map((p: { name: string }) => p.name)).toEqual(['Apple', 'Banana']);

    const priced = await api(ctx).get('/products?min_price=2000&max_price=4000');
    expect(priced.body.data.map((p: { name: string }) => p.name)).toEqual(['Apple']);

    const page2 = await api(ctx).get('/products?sort=name&limit=2&page=2');
    expect(page2.body).toMatchObject({ page: 2, limit: 2, total: 3 });
    expect(page2.body.data).toHaveLength(1);
  });

  it('searches by name (case-insensitive, wildcard-safe)', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    await createProduct(ctx.db, merchantId, { name: 'Toned Milk' });
    await createProduct(ctx.db, merchantId, { name: 'Brown Bread' });
    expect((await api(ctx).get('/products?q=MILK')).body.data).toHaveLength(1);
    expect((await api(ctx).get('/products?q=%25')).body.data).toHaveLength(0); // "%" is literal, not a wildcard
  });

  it('shows sold-out products after in-stock ones and flags low stock', async () => {
    const { merchantId } = await createMerchant(ctx.db, 'shop');
    await createProduct(ctx.db, merchantId, { name: 'AAA Sold out', stock: 0 });
    await createProduct(ctx.db, merchantId, { name: 'ZZZ Low', stock: 2 });
    const res = await api(ctx).get('/products?sort=name');
    expect(res.body.data[0]).toMatchObject({ name: 'ZZZ Low', in_stock: true, is_low_stock: true });
    expect(res.body.data[1]).toMatchObject({ name: 'AAA Sold out', in_stock: false });
  });

  it('sorts nearby stores by distance and reports deliverability', async () => {
    await createMerchant(ctx.db, 'near', { lat: 12.935, lng: 77.6245, radiusKm: 3 });
    await createMerchant(ctx.db, 'far', { lat: 13.1, lng: 77.6, radiusKm: 3 });
    const res = await api(ctx).get('/merchants?lat=12.934&lng=77.625');
    expect(res.body.data.map((m: { slug: string }) => m.slug)).toEqual(['store-near', 'store-far']);
    expect(res.body.data[0].delivers_to_location).toBe(true);
    expect(res.body.data[1].delivers_to_location).toBe(false);
  });

  it('validates query parameters (400) and returns 404 for unknown products', async () => {
    const bad = await api(ctx).get('/products?limit=500');
    expect(bad.status).toBe(400);
    expect(bad.body.error.code).toBe('VALIDATION_ERROR');
    expect((await api(ctx).get('/products/00000000-0000-0000-0000-000000000000')).status).toBe(404);
  });
});
