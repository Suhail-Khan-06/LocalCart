import { afterAll, beforeEach, describe, expect, it } from 'vitest';
import { api, createMerchant, createTestContext, createUser, resetDb } from './helpers.js';

const ctx = createTestContext();
afterAll(() => ctx.db.end());
beforeEach(() => resetDb(ctx.db));

describe('authentication', () => {
  it('rejects protected routes without a token (401)', async () => {
    const res = await api(ctx).get('/me');
    expect(res.status).toBe(401);
    expect(res.body.error.code).toBe('UNAUTHENTICATED');
  });

  it('rejects an invalid or forged token (401)', async () => {
    const res = await api(ctx).get('/me').set('Authorization', 'Bearer forged.jwt.token');
    expect(res.status).toBe(401);
    expect(res.body.error.code).toBe('INVALID_TOKEN');
  });

  it('rejects a malformed Authorization header', async () => {
    const res = await api(ctx).get('/me').set('Authorization', 'Basic abc');
    expect(res.status).toBe(401);
  });

  it('provisions a new user as a customer on first valid sign-in', async () => {
    const res = await api(ctx, 'new-user').post('/auth/session', { display_name: 'Asha' });
    expect(res.status).toBe(200);
    expect(res.body.data).toMatchObject({ role: 'customer', display_name: 'Asha', email: 'new-user@test.local', merchant: null });
    const again = await api(ctx, 'new-user').get('/me');
    expect(again.body.data.id).toBe(res.body.data.id); // same user, not duplicated
  });

  it('ignores any attempt to self-assign a role', async () => {
    const res = await api(ctx, 'sneaky').post('/auth/session', { role: 'merchant', display_name: 'X' });
    expect(res.body.data.role).toBe('customer');
    const patch = await api(ctx, 'sneaky').patch('/me', { role: 'admin' });
    expect(patch.status).toBe(400); // strict schema: unknown fields rejected
    expect((await api(ctx, 'sneaky').get('/me')).body.data.role).toBe('customer');
  });

  it('allows the public catalogue without authentication', async () => {
    expect((await api(ctx).get('/categories')).status).toBe(200);
    expect((await api(ctx).get('/products')).status).toBe(200);
  });
});

describe('role-based authorization', () => {
  it('forbids customers from merchant APIs (403)', async () => {
    await createUser(ctx.db, 'cust');
    for (const url of ['/merchant/store', '/merchant/products', '/merchant/orders', '/merchant/analytics']) {
      const res = await api(ctx, 'cust').get(url);
      expect(res.status, url).toBe(403);
    }
    expect((await api(ctx, 'cust').post('/merchant/products', { name: 'x' })).status).toBe(403);
  });

  it('forbids merchants from customer-only APIs (403)', async () => {
    await createMerchant(ctx.db, 'shop');
    for (const url of ['/cart', '/orders', '/addresses', '/wishlist']) {
      expect((await api(ctx, 'shop').get(url)).status, url).toBe(403);
    }
  });

  it('lets a merchant read its own store', async () => {
    const m = await createMerchant(ctx.db, 'shop');
    const res = await api(ctx, 'shop').get('/merchant/store');
    expect(res.status).toBe(200);
    expect(res.body.data.id).toBe(m.merchantId);
  });

  it('returns a consistent error envelope for unknown routes', async () => {
    const res = await api(ctx).get('/does-not-exist').set('Authorization', 'Bearer test:x');
    expect(res.status).toBe(404);
    expect(res.body.error.code).toBe('ROUTE_NOT_FOUND');
  });
});
