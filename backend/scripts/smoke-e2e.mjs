/**
 * End-to-end smoke test against a RUNNING stack (real HTTP, real PostgreSQL,
 * real Firebase Auth Emulator tokens — nothing mocked).
 *
 * Prerequisites: npm run db:start, firebase emulators:start --only auth,
 *                npm run db:seed && npm run auth:seed, npm run dev
 *
 *   node scripts/smoke-e2e.mjs
 */
import { randomUUID } from 'node:crypto';

const API = process.env.API_URL ?? 'http://127.0.0.1:8080';
const AUTH_EMULATOR = process.env.AUTH_EMULATOR_URL ?? 'http://127.0.0.1:9099';
const PASSWORD = 'Demo@1234';

let failures = 0;
function check(name, condition, extra) {
  if (condition) console.log(`  PASS  ${name}`);
  else {
    failures++;
    console.log(`  FAIL  ${name}`, extra === undefined ? '' : JSON.stringify(extra).slice(0, 400));
  }
}

async function signIn(email) {
  const res = await fetch(
    `${AUTH_EMULATOR}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key`,
    { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ email, password: PASSWORD, returnSecureToken: true }) },
  );
  const body = await res.json();
  if (!body.idToken) throw new Error(`sign-in failed for ${email}: ${JSON.stringify(body)}`);
  return body.idToken;
}

async function call(token, method, path, body, headers = {}) {
  const res = await fetch(`${API}/api/v1${path}`, {
    method,
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}), ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  return { status: res.status, body: text ? JSON.parse(text) : null };
}

console.log(`LocalCart E2E smoke test → ${API}`);
const health = await fetch(`${API}/health`).then((r) => r.json());
check('health endpoint reports ok', health.status === 'ok', health);

// 1. Customer authenticates
const priya = await signIn('priya@localcart.dev');
const session = await call(priya, 'POST', '/auth/session', {});
check('customer session created with role=customer', session.body?.data?.role === 'customer', session.body);

// 2. Browse a merchant's catalogue
const merchants = await call(null, 'GET', '/merchants?lat=12.9339&lng=77.6301');
const freshmart = merchants.body.data.find((m) => m.slug === 'freshmart-koramangala');
check('nearby stores sorted by distance, FreshMart first', merchants.body.data[0]?.slug === 'freshmart-koramangala', merchants.body.data.map((m) => m.slug));
const catalogue = await call(null, 'GET', `/products?merchant_id=${freshmart.id}&limit=50`);
const milk = catalogue.body.data.find((p) => p.name === 'Toned Milk');
const eggs = catalogue.body.data.find((p) => p.name === 'Farm Fresh Eggs');
check('catalogue lists products with integer paise prices', Number.isInteger(milk?.price_paise), milk);

// 3. Add to cart
await call(priya, 'DELETE', '/cart');
await call(priya, 'PUT', `/cart/items/${milk.id}`, { quantity: 2 });
const cart = await call(priya, 'PUT', `/cart/items/${eggs.id}`, { quantity: 1 });
const expectedSubtotal = milk.price_paise * 2 + eggs.price_paise;
check('cart subtotal computed by server', cart.body.data.subtotal_paise === expectedSubtotal, cart.body.data);

// 4. Select an address
const addresses = await call(priya, 'GET', '/addresses');
const address = addresses.body.data.find((a) => a.is_default);
check('default address available', !!address);

// 5. Checkout: server validates stock and prices
const key = randomUUID();
const created = await call(priya, 'POST', '/orders', { address_id: address.id }, { 'Idempotency-Key': key });
const order = created.body?.data?.order;
const payment = created.body?.data?.payment;
check('order created (201) in pending_payment', created.status === 201 && order?.status === 'pending_payment', created.body);
check('order total = server subtotal + delivery fee', order?.total_paise === order?.subtotal_paise + order?.delivery_fee_paise && order?.subtotal_paise === expectedSubtotal);
check('payment session issued by simulated provider', payment?.provider === 'simulated' && payment?.is_simulated === true, payment);
const replay = await call(priya, 'POST', '/orders', { address_id: address.id }, { 'Idempotency-Key': key });
check('retrying POST /orders with same Idempotency-Key returns the same order', replay.status === 200 && replay.body.data.order.id === order.id);

const milkAfterReserve = await call(null, 'GET', `/products/${milk.id}`);
check('stock reserved at checkout (milk -2)', milkAfterReserve.body.data.stock_quantity === milk.stock_quantity - 2, {
  before: milk.stock_quantity,
  after: milkAfterReserve.body.data.stock_quantity,
});

// 6. Payment: a declined attempt, then success
const declined = await call(priya, 'POST', '/simulated-gateway/pay', { provider_order_id: payment.provider_order_id, outcome: 'failure' });
check('simulated gateway can decline (402)', declined.status === 402);
const failed = await call(priya, 'POST', '/payments/failure', { provider_order_id: payment.provider_order_id, reason: 'simulated_decline' });
check('failed payment keeps order payable', failed.body.data.status === 'pending_payment' && failed.body.data.payment.status === 'failed', failed.body);
const retry = await call(priya, 'POST', `/orders/${order.id}/payments`);
check('retry reuses the same provider order', retry.body.data.provider_order_id === payment.provider_order_id, retry.body);

const forged = await call(priya, 'POST', '/payments/verify', {
  provider_order_id: payment.provider_order_id,
  provider_payment_id: 'sim_pay_forged',
  signature: 'deadbeef',
});
check('forged payment signature rejected (400)', forged.status === 400 && forged.body.error.code === 'INVALID_PAYMENT_SIGNATURE', forged.body);

const paid = await call(priya, 'POST', '/simulated-gateway/pay', { provider_order_id: payment.provider_order_id, outcome: 'success' });
const verifyBody = {
  provider_order_id: paid.body.data.provider_order_id,
  provider_payment_id: paid.body.data.provider_payment_id,
  signature: paid.body.data.signature,
};
const verified = await call(priya, 'POST', '/payments/verify', verifyBody);
check('verified payment moves order to placed', verified.body?.data?.order?.status === 'placed', verified.body);
const verifiedAgain = await call(priya, 'POST', '/payments/verify', verifyBody);
check('duplicate confirmation is idempotent (already_processed, no new effects)', verifiedAgain.body?.data?.already_processed === true && verifiedAgain.body.data.order.status_history.length === verified.body.data.order.status_history.length, verifiedAgain.body);

// 7. Isolation checks
const arjun = await signIn('arjun@localcart.dev');
const peek = await call(arjun, 'GET', `/orders/${order.id}`);
check("another customer cannot read the order (404)", peek.status === 404);
const dailybake = await signIn('dailybake@localcart.dev');
const hijack = await call(dailybake, 'POST', `/merchant/orders/${order.id}/status`, { status: 'accepted' });
check('another merchant cannot modify the order (404)', hijack.status === 404);
const custToMerchant = await call(priya, 'GET', '/merchant/products');
check('customer cannot call merchant APIs (403)', custToMerchant.status === 403);
const bad = await call('not-a-real-token', 'GET', '/me');
check('invalid token rejected (401)', bad.status === 401 && bad.body.error.code === 'INVALID_TOKEN');

// 8. Merchant sees and processes the order
const fm = await signIn('freshmart@localcart.dev');
const incoming = await call(fm, 'GET', '/merchant/orders?status=placed');
check('merchant sees the new order', incoming.body.data.some((o) => o.id === order.id));
const skip = await call(fm, 'POST', `/merchant/orders/${order.id}/status`, { status: 'delivered' });
check('invalid transition placed → delivered rejected (409)', skip.status === 409 && skip.body.error.code === 'INVALID_STATUS_TRANSITION');
for (const s of ['accepted', 'packed', 'out_for_delivery', 'delivered']) {
  const r = await call(fm, 'POST', `/merchant/orders/${order.id}/status`, { status: s });
  check(`merchant moves order to ${s}`, r.body?.data?.status === s, r.body);
}

// 9. Customer sees updated status and notifications
const final = await call(priya, 'GET', `/orders/${order.id}`);
check('customer sees delivered status with full timeline', final.body.data.status === 'delivered' && final.body.data.status_history.length === 6, final.body.data.status_history);
const notes = await call(priya, 'GET', '/notifications');
check('customer received status notifications', notes.body.data.filter((n) => n.data.order_id === order.id).length >= 5, notes.body.data.length);
const analytics = await call(fm, 'GET', '/merchant/analytics?days=7');
check('merchant analytics responds with daily series', analytics.body.data.daily.length === 7, analytics.body);

console.log(failures ? `\n${failures} check(s) FAILED` : '\nAll checks passed');
process.exit(failures ? 1 : 0);
