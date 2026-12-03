/**
 * Test harness: the real Express app + real PostgreSQL, with two test doubles:
 *  - TestTokenVerifier replaces Firebase signature verification ("test:<uid>" tokens).
 *    Everything after verification — user provisioning, roles, ownership — is the real code.
 *  - Silent log-only push provider.
 * The full Firebase path is covered separately by scripts/smoke-e2e.mjs against the Auth Emulator.
 */
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { pino } from 'pino';
import request from 'supertest';
import { inject } from 'vitest';
import { createApp, createServices } from '../src/app.js';
import { loadEnv } from '../src/config/env.js';
import { createPool, type Db } from '../src/db/pool.js';
import type { AppDeps } from '../src/deps.js';
import type { TokenVerifier, VerifiedIdentity } from '../src/providers/auth/token-verifier.js';
import { SimulatedPaymentProvider } from '../src/providers/payments/simulated.js';
import { LogPushProvider } from '../src/providers/push/push.js';
import { LocalImageStorage } from '../src/providers/storage/storage.js';

export class TestTokenVerifier implements TokenVerifier {
  async verify(token: string): Promise<VerifiedIdentity> {
    if (!token.startsWith('test:')) throw new Error('invalid token');
    const uid = token.slice(5);
    // Like a fresh email/password account: the token carries no display name.
    return { uid, email: `${uid}@test.local`, emailVerified: true };
  }
}

export const SIM_SECRET = 'test-simulated-gateway-secret';

export function createTestContext(overrides: Partial<Record<string, string>> = {}) {
  const env = loadEnv({
    NODE_ENV: 'test',
    DATABASE_URL: inject('databaseUrl'),
    LOG_LEVEL: 'silent',
    SIMULATED_GATEWAY_SECRET: SIM_SECRET,
    PAYMENT_WINDOW_MINUTES: '15',
    ...overrides,
  });
  const db = createPool(env.DATABASE_URL);
  const logger = pino({ level: 'silent' });
  const payments = new SimulatedPaymentProvider(SIM_SECRET);
  const deps: AppDeps = {
    env,
    db,
    logger,
    tokenVerifier: new TestTokenVerifier(),
    payments,
    push: new LogPushProvider(logger),
    storage: new LocalImageStorage(mkdtempSync(path.join(tmpdir(), 'localcart-uploads-'))),
  };
  const services = createServices(deps);
  const app = createApp(deps, services);
  return { app, db, deps, services, payments };
}

export type TestContext = ReturnType<typeof createTestContext>;

export async function resetDb(db: Db) {
  await db.query(`TRUNCATE notifications, device_tokens, order_status_history, payments, order_items, orders,
    wishlist_items, cart_items, addresses, product_images, products, categories, merchants, users RESTART IDENTITY CASCADE`);
}

const withBody = (r: request.Test, body?: object) => (body === undefined ? r : r.send(body));

/** Supertest helpers that send "test:<uid>" bearer tokens. */
export function api(ctx: TestContext, uid?: string) {
  const auth = (r: request.Test) => (uid ? r.set('Authorization', `Bearer test:${uid}`) : r);
  return {
    get: (url: string) => auth(request(ctx.app).get(`/api/v1${url}`)),
    // Body is only sent when given, so multipart `.attach()` can be chained instead.
    post: (url: string, body?: object) => withBody(auth(request(ctx.app).post(`/api/v1${url}`)), body),
    put: (url: string, body?: object) => withBody(auth(request(ctx.app).put(`/api/v1${url}`)), body),
    patch: (url: string, body?: object) => withBody(auth(request(ctx.app).patch(`/api/v1${url}`)), body),
    delete: (url: string) => auth(request(ctx.app).delete(`/api/v1${url}`)),
  };
}

// ---------------------------------------------------------------------------
// Fixtures (direct SQL — fast and independent of the endpoints under test)
// ---------------------------------------------------------------------------

export async function createUser(db: Db, uid: string, role: 'customer' | 'merchant' = 'customer') {
  const { rows } = await db.query<{ id: string }>(
    `INSERT INTO users (firebase_uid, email, display_name, role) VALUES ($1, $2, $1, $3) RETURNING id`,
    [uid, `${uid}@test.local`, role],
  );
  return rows[0]!.id;
}

export async function createMerchant(db: Db, uid: string, opts: { isOpen?: boolean; lat?: number; lng?: number; radiusKm?: number } = {}) {
  const userId = await createUser(db, uid, 'merchant');
  const { rows } = await db.query<{ id: string }>(
    `INSERT INTO merchants (owner_user_id, name, slug, address_line, city, latitude, longitude, delivery_radius_km, is_open)
     VALUES ($1, $2, $3, 'Test Street', 'Bengaluru', $4, $5, $6, $7) RETURNING id`,
    [userId, `Store ${uid}`, `store-${uid}`, opts.lat ?? 12.9352, opts.lng ?? 77.6245, opts.radiusKm ?? 5, opts.isOpen ?? true],
  );
  return { userId, merchantId: rows[0]!.id, uid };
}

export async function createCategory(db: Db, slug = 'groceries') {
  const { rows } = await db.query<{ id: number }>(
    `INSERT INTO categories (slug, name) VALUES ($1, $1) ON CONFLICT (slug) DO UPDATE SET name = EXCLUDED.name RETURNING id`,
    [slug],
  );
  return rows[0]!.id;
}

export async function createProduct(
  db: Db,
  merchantId: string,
  opts: { name?: string; price?: number; mrp?: number; stock?: number; active?: boolean; maxPerOrder?: number; category?: string } = {},
) {
  const categoryId = await createCategory(db, opts.category);
  const price = opts.price ?? 5000;
  const { rows } = await db.query<{ id: string }>(
    `INSERT INTO products (merchant_id, category_id, name, price_paise, mrp_paise, stock_quantity, is_active, max_per_order)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING id`,
    [merchantId, categoryId, opts.name ?? 'Test Product', price, opts.mrp ?? price, opts.stock ?? 10, opts.active ?? true, opts.maxPerOrder ?? 10],
  );
  return rows[0]!.id;
}

export async function createAddress(db: Db, userId: string, opts: { lat?: number | null; lng?: number | null } = {}) {
  const { rows } = await db.query<{ id: string }>(
    `INSERT INTO addresses (user_id, recipient_name, phone, line1, city, pincode, latitude, longitude, is_default)
     VALUES ($1, 'Test User', '9999999999', '1 Test Road', 'Bengaluru', '560034', $2, $3, true) RETURNING id`,
    [userId, opts.lat === undefined ? 12.934 : opts.lat, opts.lng === undefined ? 77.63 : opts.lng],
  );
  return rows[0]!.id;
}

export async function stockOf(db: Db, productId: string) {
  const { rows } = await db.query<{ stock_quantity: number }>('SELECT stock_quantity FROM products WHERE id = $1', [productId]);
  return rows[0]!.stock_quantity;
}

/** A customer with an address and a cart; returns everything needed to check out. */
export async function customerWithCart(ctx: TestContext, uid: string, items: { productId: string; quantity: number }[]) {
  const userId = await createUser(ctx.db, uid);
  const addressId = await createAddress(ctx.db, userId);
  for (const item of items) {
    await ctx.db.query('INSERT INTO cart_items (user_id, product_id, quantity) VALUES ($1, $2, $3)', [userId, item.productId, item.quantity]);
  }
  return { uid, userId, addressId };
}

export async function checkout(ctx: TestContext, uid: string, addressId: string, key = crypto.randomUUID()) {
  return api(ctx, uid).post('/orders', { address_id: addressId }).set('Idempotency-Key', key);
}

/** Completes the simulated gateway step and returns the verify payload. */
export function signedPayment(ctx: TestContext, providerOrderId: string) {
  const providerPaymentId = ctx.payments.newPaymentId();
  return {
    provider_order_id: providerOrderId,
    provider_payment_id: providerPaymentId,
    signature: ctx.payments.sign(providerOrderId, providerPaymentId),
  };
}

/** Creates a paid (status=placed) order and returns its id. */
export async function placedOrder(ctx: TestContext, uid: string, productId: string, quantity = 1) {
  const c = await customerWithCart(ctx, uid, [{ productId, quantity }]);
  const res = await checkout(ctx, uid, c.addressId);
  const pay = signedPayment(ctx, res.body.data.payment.provider_order_id);
  const verified = await api(ctx, uid).post('/payments/verify', pay);
  if (verified.body.data?.order?.status !== 'placed') throw new Error(`setup failed: ${JSON.stringify(verified.body)}`);
  return { orderId: res.body.data.order.id as string, ...c, payment: pay };
}
