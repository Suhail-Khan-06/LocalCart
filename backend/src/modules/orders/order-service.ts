import { randomInt } from 'node:crypto';
import type { Logger } from 'pino';
import type { Db, Queryable } from '../../db/pool.js';
import { withTransaction } from '../../db/tx.js';
import { AppError, conflict, notFound } from '../../lib/errors.js';
import type { Pagination } from '../../lib/pagination.js';
import type { AuthUser } from '../../middleware/auth.js';
import type { PaymentProvider } from '../../providers/payments/types.js';
import { deliveryFeeFor, type PricingRules } from '../cart/cart-service.js';
import type { NewNotification, NotificationService } from '../notifications/notification-service.js';
import { notificationsForTransition } from './order-notifications.js';
import {
  type Actor,
  ACTIVE_STATUSES,
  allowedTransitions,
  canTransition,
  type OrderStatus,
  RELEASES_STOCK,
} from './state-machine.js';

export interface OrderServiceDeps {
  db: Db;
  payments: PaymentProvider;
  notifications: NotificationService;
  pricing: PricingRules;
  paymentWindowMinutes: number;
  logger: Logger;
}

/** Minimal locked-order shape needed to perform a transition. */
export interface LockedOrder {
  id: string;
  order_number: string;
  status: OrderStatus;
  customer_id: string;
  merchant_id: string;
  merchant_name: string;
  merchant_owner_id: string;
  total_paise: number;
  item_count: number;
}

const LOCK_ORDER_SQL = `
  SELECT o.id, o.order_number, o.status, o.customer_id, o.merchant_id, o.total_paise, o.item_count,
         m.name AS merchant_name, m.owner_user_id AS merchant_owner_id
  FROM orders o JOIN merchants m ON m.id = o.merchant_id`;

const ORDER_DETAIL_SQL = `
  SELECT o.id, o.order_number, o.status, o.customer_id, o.merchant_id, o.item_count,
         o.subtotal_paise, o.delivery_fee_paise, o.total_paise, o.delivery_address, o.customer_note,
         o.payment_expires_at, o.placed_at, o.delivered_at, o.cancelled_at, o.cancel_reason, o.created_at, o.updated_at,
         json_build_object('id', m.id, 'name', m.name, 'phone', m.phone, 'address_line', m.address_line,
                           'latitude', m.latitude, 'longitude', m.longitude) AS merchant,
         json_build_object('name', u.display_name, 'phone', u.phone, 'email', u.email) AS customer,
         COALESCE((SELECT json_agg(json_build_object(
              'id', oi.id, 'product_id', oi.product_id, 'product_name', oi.product_name, 'unit_label', oi.unit_label,
              'image_url', oi.image_url, 'unit_price_paise', oi.unit_price_paise, 'quantity', oi.quantity,
              'line_total_paise', oi.line_total_paise) ORDER BY oi.product_name)
            FROM order_items oi WHERE oi.order_id = o.id), '[]'::json) AS items,
         COALESCE((SELECT json_agg(json_build_object(
              'from_status', h.from_status, 'to_status', h.to_status, 'note', h.note, 'created_at', h.created_at,
              'actor', COALESCE(hu.role, 'system')) ORDER BY h.created_at, h.id)
            FROM order_status_history h LEFT JOIN users hu ON hu.id = h.changed_by
            WHERE h.order_id = o.id), '[]'::json) AS status_history,
         (SELECT row_to_json(x) FROM (
            SELECT id, provider, provider_order_id, provider_payment_id, amount_paise, currency, status,
                   failure_reason, captured_at, created_at
            FROM payments WHERE order_id = o.id ORDER BY (status = 'captured') DESC, created_at DESC LIMIT 1) x) AS payment
  FROM orders o
  JOIN merchants m ON m.id = o.merchant_id
  JOIN users u ON u.id = o.customer_id`;

const ORDER_SUMMARY_SQL = `
  SELECT o.id, o.order_number, o.status, o.item_count, o.total_paise, o.payment_expires_at,
         o.placed_at, o.created_at, o.updated_at,
         json_build_object('id', m.id, 'name', m.name) AS merchant,
         u.display_name AS customer_name,
         COALESCE((SELECT json_agg(x.image_url) FROM (
            SELECT oi.image_url FROM order_items oi WHERE oi.order_id = o.id AND oi.image_url IS NOT NULL
            ORDER BY oi.line_total_paise DESC LIMIT 3) x), '[]'::json) AS preview_images
  FROM orders o
  JOIN merchants m ON m.id = o.merchant_id
  JOIN users u ON u.id = o.customer_id`;

type Viewer = 'customer' | 'merchant';

// eslint-disable-next-line @typescript-eslint/no-explicit-any
function toOrderJson(row: any, viewer: Viewer) {
  const status = row.status as OrderStatus;
  const actor: Actor = viewer;
  const { customer_id: _c, merchant_id: _m, ...rest } = row;
  return {
    ...rest,
    customer: viewer === 'merchant' ? row.customer : undefined,
    allowed_transitions: allowedTransitions(status, actor),
    can_cancel: canTransition(status, 'cancelled', actor),
    awaiting_payment: status === 'pending_payment',
  };
}

const ORDER_NUMBER_ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
function newOrderNumber(now = new Date()): string {
  // Date in India Standard Time keeps numbers readable for local merchants.
  const ist = new Date(now.getTime() + 5.5 * 3600_000);
  const ymd = ist.toISOString().slice(2, 10).replaceAll('-', '');
  let suffix = '';
  for (let i = 0; i < 5; i++) suffix += ORDER_NUMBER_ALPHABET[randomInt(ORDER_NUMBER_ALPHABET.length)];
  return `LC${ymd}-${suffix}`;
}

function haversineKm(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const rad = (d: number) => (d * Math.PI) / 180;
  const a = Math.sin(rad(lat2 - lat1) / 2) ** 2 + Math.cos(rad(lat1)) * Math.cos(rad(lat2)) * Math.sin(rad(lng2 - lng1) / 2) ** 2;
  return 6371 * 2 * Math.asin(Math.sqrt(a));
}

const isUniqueViolation = (err: unknown, constraint?: string) =>
  (err as { code?: string }).code === '23505' && (!constraint || (err as { constraint?: string }).constraint === constraint);

export class OrderService {
  constructor(private readonly d: OrderServiceDeps) {}

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  async getForCustomer(customerId: string, orderId: string, q: Queryable = this.d.db) {
    const { rows } = await q.query(`${ORDER_DETAIL_SQL} WHERE o.id = $1 AND o.customer_id = $2`, [orderId, customerId]);
    if (!rows[0]) throw notFound('Order'); // 404, not 403: don't reveal that someone else's order exists
    return toOrderJson(rows[0], 'customer');
  }

  async getForMerchant(merchantId: string, orderId: string) {
    const { rows } = await this.d.db.query(
      `${ORDER_DETAIL_SQL} WHERE o.id = $1 AND o.merchant_id = $2 AND o.status <> 'pending_payment'`,
      [orderId, merchantId],
    );
    if (!rows[0]) throw notFound('Order');
    return toOrderJson(rows[0], 'merchant');
  }

  async listForCustomer(customerId: string, p: Pagination, filter?: 'active' | 'past') {
    const where = ['o.customer_id = $1'];
    if (filter === 'active') where.push(`o.status IN ('pending_payment', ${ACTIVE_STATUSES.map((s) => `'${s}'`).join(', ')})`);
    if (filter === 'past') where.push(`o.status IN ('delivered', 'cancelled', 'expired')`);
    return this.list(where.join(' AND '), [customerId], p, 'customer');
  }

  async listForMerchant(merchantId: string, p: Pagination, filter?: string) {
    const where = [`o.merchant_id = $1`, `o.status <> 'pending_payment'`];
    const params: unknown[] = [merchantId];
    if (filter === 'active') where.push(`o.status IN (${ACTIVE_STATUSES.map((s) => `'${s}'`).join(', ')})`);
    else if (filter === 'completed') where.push(`o.status = 'delivered'`);
    else if (filter === 'cancelled') where.push(`o.status IN ('cancelled', 'expired')`);
    else if (filter) {
      params.push(filter);
      where.push(`o.status = $${params.length}`);
    }
    return this.list(where.join(' AND '), params, p, 'merchant');
  }

  private async list(whereSql: string, params: unknown[], p: Pagination, viewer: Viewer) {
    const n = params.length;
    const [list, count] = await Promise.all([
      this.d.db.query(`${ORDER_SUMMARY_SQL} WHERE ${whereSql} ORDER BY o.created_at DESC, o.id LIMIT $${n + 1} OFFSET $${n + 2}`, [
        ...params,
        p.limit,
        (p.page - 1) * p.limit,
      ]),
      this.d.db.query<{ total: number }>(`SELECT count(*) AS total FROM orders o WHERE ${whereSql}`, params),
    ]);
    const data = list.rows.map((r) => ({
      ...r,
      customer_name: viewer === 'merchant' ? r.customer_name : undefined,
      awaiting_payment: r.status === 'pending_payment',
    }));
    return { data, page: p.page, limit: p.limit, total: count.rows[0]!.total };
  }

  // ---------------------------------------------------------------------------
  // Checkout: create order + reserve stock atomically
  // ---------------------------------------------------------------------------

  async createOrder(user: AuthUser, input: { addressId: string; idempotencyKey: string; note?: string | null }) {
    const { db } = this.d;

    // Fast path for a retried request (e.g. the app timed out and re-sent).
    const replay = await db.query<{ id: string }>('SELECT id FROM orders WHERE customer_id = $1 AND idempotency_key = $2', [
      user.id,
      input.idempotencyKey,
    ]);
    if (replay.rows[0]) return this.checkoutResult(user, replay.rows[0].id, true);

    const { rows: addrRows } = await db.query(
      `SELECT label, recipient_name, phone, line1, line2, landmark, city, pincode, latitude, longitude
       FROM addresses WHERE id = $1 AND user_id = $2`,
      [input.addressId, user.id],
    );
    const address = addrRows[0];
    if (!address) throw notFound('Address');

    let orderId: string;
    let replayed: boolean;
    try {
      const result = await withTransaction(db, async (tx) => {
        // Serialises checkout and cart edits for this customer (same lock key as the cart routes).
        await tx.query('SELECT pg_advisory_xact_lock(hashtext($1))', [`cart:${user.id}`]);
        const dup = await tx.query<{ id: string }>('SELECT id FROM orders WHERE customer_id = $1 AND idempotency_key = $2', [
          user.id,
          input.idempotencyKey,
        ]);
        if (dup.rows[0]) return { id: dup.rows[0].id, replayed: true };

        const { rows: cart } = await tx.query<{
          product_id: string;
          quantity: number;
          merchant_id: string;
          is_active: boolean;
          max_per_order: number;
          name: string;
          image_url: string | null;
        }>(
          `SELECT ci.product_id, ci.quantity, p.merchant_id, p.is_active, p.max_per_order, p.name,
                  (SELECT pi.url FROM product_images pi WHERE pi.product_id = p.id ORDER BY pi.sort_order, pi.created_at LIMIT 1) AS image_url
           FROM cart_items ci JOIN products p ON p.id = ci.product_id
           WHERE ci.user_id = $1
           ORDER BY ci.product_id`, // consistent lock order across transactions prevents deadlocks
          [user.id],
        );
        if (cart.length === 0) throw new AppError(400, 'CART_EMPTY', 'Your cart is empty');
        const merchantIds = new Set(cart.map((c) => c.merchant_id));
        if (merchantIds.size > 1) throw conflict('CART_STORE_CONFLICT', 'A cart can only contain items from one store');

        const { rows: mRows } = await tx.query<{
          id: string;
          name: string;
          is_open: boolean;
          latitude: number;
          longitude: number;
          delivery_radius_km: number;
        }>('SELECT id, name, is_open, latitude, longitude, delivery_radius_km FROM merchants WHERE id = $1', [cart[0]!.merchant_id]);
        const merchant = mRows[0]!;
        if (!merchant.is_open) throw conflict('STORE_CLOSED', `${merchant.name} is not accepting orders right now`);

        if (address.latitude != null && address.longitude != null) {
          const km = haversineKm(Number(address.latitude), Number(address.longitude), merchant.latitude, merchant.longitude);
          if (km > merchant.delivery_radius_km) {
            throw conflict('OUT_OF_DELIVERY_AREA', `${merchant.name} delivers within ${merchant.delivery_radius_km} km`, {
              distance_km: Math.round(km * 10) / 10,
              delivery_radius_km: merchant.delivery_radius_km,
            });
          }
        }

        const unavailable = cart.filter((c) => !c.is_active);
        if (unavailable.length) {
          throw conflict('PRODUCT_UNAVAILABLE', `${unavailable[0]!.name} is no longer available`, {
            items: unavailable.map((c) => ({ product_id: c.product_id, name: c.name })),
          });
        }
        const overLimit = cart.find((c) => c.quantity > c.max_per_order);
        if (overLimit) {
          throw new AppError(400, 'EXCEEDS_MAX_PER_ORDER', `You can order at most ${overLimit.max_per_order} of ${overLimit.name}`);
        }

        // Reserve stock. The conditional UPDATE is atomic: PostgreSQL locks the row, and a concurrent buyer
        // re-checks `stock_quantity >= $2` against the committed value — so stock can never go negative.
        const lines: { product_id: string; name: string; unit_label: string; price: number; qty: number; image: string | null }[] = [];
        const shortages: { product_id: string; name: string; requested: number; available: number }[] = [];
        for (const item of cart) {
          const upd = await tx.query<{ name: string; unit_label: string; price_paise: number }>(
            `UPDATE products SET stock_quantity = stock_quantity - $2
             WHERE id = $1 AND is_active AND stock_quantity >= $2
             RETURNING name, unit_label, price_paise`,
            [item.product_id, item.quantity],
          );
          const row = upd.rows[0];
          if (!row) {
            const cur = await tx.query<{ stock_quantity: number }>('SELECT stock_quantity FROM products WHERE id = $1', [
              item.product_id,
            ]);
            shortages.push({
              product_id: item.product_id,
              name: item.name,
              requested: item.quantity,
              available: cur.rows[0]?.stock_quantity ?? 0,
            });
            continue;
          }
          // Price comes from the locked database row — never from the client.
          lines.push({ product_id: item.product_id, name: row.name, unit_label: row.unit_label, price: row.price_paise, qty: item.quantity, image: item.image_url });
        }
        if (shortages.length) {
          const s = shortages[0]!;
          throw conflict(
            'INSUFFICIENT_STOCK',
            shortages.length === 1
              ? s.available === 0
                ? `${s.name} just went out of stock`
                : `Only ${s.available} of ${s.name} left`
              : 'Some items in your cart no longer have enough stock',
            { items: shortages },
          ); // throwing rolls back every reservation made above
        }

        const subtotal = lines.reduce((sum, l) => sum + l.price * l.qty, 0);
        const deliveryFee = deliveryFeeFor(subtotal, this.d.pricing);
        const itemCount = lines.reduce((sum, l) => sum + l.qty, 0);

        const { rows: orderRows } = await tx.query<{ id: string }>(
          `INSERT INTO orders (order_number, customer_id, merchant_id, status, item_count, subtotal_paise, delivery_fee_paise,
                               total_paise, delivery_address, customer_note, idempotency_key, payment_expires_at)
           VALUES ($1, $2, $3, 'pending_payment', $4, $5, $6, $7, $8, $9, $10, now() + make_interval(mins => $11))
           RETURNING id`,
          [newOrderNumber(), user.id, merchant.id, itemCount, subtotal, deliveryFee, subtotal + deliveryFee,
            JSON.stringify(address), input.note ?? null, input.idempotencyKey, this.d.paymentWindowMinutes],
        );
        const id = orderRows[0]!.id;
        for (const l of lines) {
          await tx.query(
            `INSERT INTO order_items (order_id, product_id, product_name, unit_label, image_url, unit_price_paise, quantity, line_total_paise)
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
            [id, l.product_id, l.name, l.unit_label, l.image, l.price, l.qty, l.price * l.qty],
          );
        }
        await tx.query(
          `INSERT INTO order_status_history (order_id, from_status, to_status, changed_by, note)
           VALUES ($1, NULL, 'pending_payment', $2, 'Order created, awaiting payment')`,
          [id, user.id],
        );
        await tx.query('DELETE FROM cart_items WHERE user_id = $1', [user.id]);
        return { id, replayed: false };
      });
      orderId = result.id;
      replayed = result.replayed;
    } catch (err) {
      if (!isUniqueViolation(err, 'orders_customer_id_idempotency_key_key')) throw err;
      const existing = await db.query<{ id: string }>('SELECT id FROM orders WHERE customer_id = $1 AND idempotency_key = $2', [
        user.id,
        input.idempotencyKey,
      ]);
      orderId = existing.rows[0]!.id;
      replayed = true;
    }
    return this.checkoutResult(user, orderId, replayed);
  }

  private async checkoutResult(user: AuthUser, orderId: string, replayed: boolean) {
    let payment = null;
    const order = await this.getForCustomer(user.id, orderId);
    if (order.status === 'pending_payment') {
      try {
        payment = await this.ensurePaymentSession(user, orderId);
      } catch (err) {
        // Order and reservation are safe; the app can retry via POST /orders/:id/payments.
        this.d.logger.warn({ err, orderId }, 'payment session creation failed');
      }
    }
    return { order: await this.getForCustomer(user.id, orderId), payment, replayed };
  }

  // ---------------------------------------------------------------------------
  // Payments
  // ---------------------------------------------------------------------------

  /** Returns the open payment session for an unpaid order, creating one with the provider if needed. */
  async ensurePaymentSession(user: AuthUser, orderId: string) {
    const { db, payments } = this.d;
    return withTransaction(db, async (tx) => {
      await tx.query('SELECT pg_advisory_xact_lock(hashtext($1))', [`payment-session:${orderId}`]);
      const { rows } = await tx.query<{ id: string; order_number: string; status: OrderStatus; total_paise: number; payment_expires_at: Date }>(
        'SELECT id, order_number, status, total_paise, payment_expires_at FROM orders WHERE id = $1 AND customer_id = $2',
        [orderId, user.id],
      );
      const order = rows[0];
      if (!order) throw notFound('Order');
      if (order.status !== 'pending_payment') {
        throw conflict('ORDER_NOT_PAYABLE', order.status === 'expired' ? 'The payment window for this order has expired' : 'This order does not need payment');
      }

      let { rows: payRows } = await tx.query<{ id: string; provider_order_id: string; amount_paise: number; status: string }>(
        `SELECT id, provider_order_id, amount_paise, status FROM payments
         WHERE order_id = $1 AND provider = $2 AND status IN ('created', 'failed')
         ORDER BY created_at DESC LIMIT 1`,
        [orderId, payments.name],
      );
      if (payRows[0]?.status === 'failed') {
        // Retry: the same provider order can accept another attempt.
        await tx.query(`UPDATE payments SET status = 'created', failure_reason = NULL WHERE id = $1`, [payRows[0].id]);
      }
      if (!payRows[0]) {
        const providerOrder = await payments.createOrder({
          amountPaise: order.total_paise, // authoritative amount from the database
          currency: 'INR',
          receipt: order.order_number,
          notes: { order_id: order.id },
        });
        ({ rows: payRows } = await tx.query(
          `INSERT INTO payments (order_id, provider, provider_order_id, amount_paise)
           VALUES ($1, $2, $3, $4) RETURNING id, provider_order_id, amount_paise, status`,
          [orderId, payments.name, providerOrder.providerOrderId, order.total_paise],
        ));
      }
      const p = payRows[0]!;
      const cfg = payments.clientConfig();
      return {
        payment_id: p.id,
        provider: payments.name,
        provider_order_id: p.provider_order_id,
        amount_paise: p.amount_paise,
        currency: 'INR',
        key_id: cfg.keyId ?? null,
        is_simulated: cfg.isSimulated,
        is_test_mode: cfg.isTestMode,
        expires_at: order.payment_expires_at,
        order_number: order.order_number,
        prefill: { name: user.displayName, email: user.email },
      };
    });
  }

  /**
   * Confirms a payment after verifying the provider's signature. Idempotent:
   * replaying the same confirmation returns the current state with no side effects.
   */
  async verifyPayment(user: AuthUser, input: { providerOrderId: string; providerPaymentId: string; signature: string }) {
    const { db, payments } = this.d;
    const { rows } = await db.query<{ id: string; order_id: string; customer_id: string }>(
      `SELECT p.id, p.order_id, o.customer_id FROM payments p JOIN orders o ON o.id = p.order_id
       WHERE p.provider = $1 AND p.provider_order_id = $2`,
      [payments.name, input.providerOrderId],
    );
    const found = rows[0];
    if (!found || found.customer_id !== user.id) throw notFound('Payment');

    if (!payments.verifySignature(input)) {
      throw new AppError(400, 'INVALID_PAYMENT_SIGNATURE', 'Payment could not be verified');
    }

    const outcome = await withTransaction(db, async (tx) => {
      const pay = (
        await tx.query<{ id: string; status: string; provider_payment_id: string | null }>(
          'SELECT id, status, provider_payment_id FROM payments WHERE id = $1 FOR UPDATE',
          [found.id],
        )
      ).rows[0]!;
      const order = (await tx.query<LockedOrder>(`${LOCK_ORDER_SQL} WHERE o.id = $1 FOR UPDATE OF o`, [found.order_id])).rows[0]!;

      if (['captured', 'refund_pending', 'refunded'].includes(pay.status)) {
        if (pay.provider_payment_id === input.providerPaymentId) return { kind: 'already_processed' as const, notes: [] };
        throw conflict('PAYMENT_ALREADY_PROCESSED', 'This payment session was already completed');
      }

      const otherCapture = await tx.query(`SELECT 1 FROM payments WHERE order_id = $1 AND id <> $2 AND status = 'captured'`, [
        order.id,
        pay.id,
      ]);
      // Accept while still pending_payment — even past the deadline, as long as the sweeper has not yet
      // released the stock (the row lock above makes this check race-free).
      if (order.status === 'pending_payment' && !otherCapture.rowCount) {
        await tx.query(
          `UPDATE payments SET status = 'captured', provider_payment_id = $2, captured_at = now(), failure_reason = NULL WHERE id = $1`,
          [pay.id, input.providerPaymentId],
        );
        const notes = await this.applyTransition(tx, order, 'placed', { userId: null, role: 'system' }, 'Payment confirmed');
        return { kind: 'captured' as const, notes };
      }

      // The order can no longer take this money (expired, cancelled, or already paid): record it for refund.
      await tx.query(
        `UPDATE payments SET status = $3, provider_payment_id = $2, captured_at = now(), failure_reason = 'order_not_payable' WHERE id = $1`,
        [pay.id, input.providerPaymentId, this.refundStatus()],
      );
      const notes = await this.d.notifications.record(tx, [
        {
          userId: order.customer_id,
          type: 'payment_refund',
          title: 'Refund initiated',
          body: `Payment for ${order.order_number} arrived after the order closed. It will be refunded.`,
          data: { order_id: order.id },
        },
      ]);
      return { kind: 'refund' as const, notes };
    });

    void this.d.notifications.dispatch(outcome.notes);
    if (outcome.kind === 'refund') {
      throw conflict('ORDER_NOT_PAYABLE', 'This order closed before payment completed. Your payment will be refunded.', {
        payment_status: this.refundStatus(),
      });
    }
    return { order: await this.getForCustomer(user.id, found.order_id), already_processed: outcome.kind === 'already_processed' };
  }

  /** Records a failed/cancelled checkout attempt. The order stays payable until it expires. */
  async recordPaymentFailure(user: AuthUser, input: { providerOrderId: string; reason: string }) {
    const { db, payments } = this.d;
    const { rows } = await db.query<{ id: string; order_id: string; customer_id: string }>(
      `SELECT p.id, p.order_id, o.customer_id FROM payments p JOIN orders o ON o.id = p.order_id
       WHERE p.provider = $1 AND p.provider_order_id = $2`,
      [payments.name, input.providerOrderId],
    );
    const found = rows[0];
    if (!found || found.customer_id !== user.id) throw notFound('Payment');
    // Only a still-open attempt can fail; a failure report can never downgrade a captured payment.
    await db.query(`UPDATE payments SET status = 'failed', failure_reason = $2 WHERE id = $1 AND status = 'created'`, [
      found.id,
      input.reason.slice(0, 200),
    ]);
    return this.getForCustomer(user.id, found.order_id);
  }

  private refundStatus(): 'refunded' | 'refund_pending' {
    // The simulated gateway has no money to return, so its refunds complete instantly.
    // Real Razorpay refunds are left pending for processing in the Razorpay dashboard.
    return this.d.payments.name === 'simulated' ? 'refunded' : 'refund_pending';
  }

  // ---------------------------------------------------------------------------
  // Status changes
  // ---------------------------------------------------------------------------

  async cancelByCustomer(user: AuthUser, orderId: string, reason?: string) {
    const notes = await withTransaction(this.d.db, async (tx) => {
      const order = (await tx.query<LockedOrder>(`${LOCK_ORDER_SQL} WHERE o.id = $1 AND o.customer_id = $2 FOR UPDATE OF o`, [orderId, user.id]))
        .rows[0];
      if (!order) throw notFound('Order');
      return this.applyTransition(tx, order, 'cancelled', { userId: user.id, role: 'customer' }, reason || 'Cancelled by customer');
    });
    void this.d.notifications.dispatch(notes);
    return this.getForCustomer(user.id, orderId);
  }

  async transitionByMerchant(user: AuthUser, merchantId: string, orderId: string, to: OrderStatus, note?: string) {
    const notes = await withTransaction(this.d.db, async (tx) => {
      // merchant_id in the WHERE clause = a merchant can only ever lock their own store's orders.
      const order = (
        await tx.query<LockedOrder>(
          `${LOCK_ORDER_SQL} WHERE o.id = $1 AND o.merchant_id = $2 AND o.status <> 'pending_payment' FOR UPDATE OF o`,
          [orderId, merchantId],
        )
      ).rows[0];
      if (!order) throw notFound('Order');
      return this.applyTransition(tx, order, to, { userId: user.id, role: 'merchant' }, note);
    });
    void this.d.notifications.dispatch(notes);
    return this.getForMerchant(merchantId, orderId);
  }

  /** Releases stock held by unpaid orders whose payment window has passed. Returns the number expired. */
  async expireStaleOrders(limit = 50): Promise<number> {
    const { count, notes } = await withTransaction(this.d.db, async (tx) => {
      // SKIP LOCKED: never wait on (or double-process) an order another worker or a payment is handling.
      const { rows } = await tx.query<LockedOrder>(
        `${LOCK_ORDER_SQL} WHERE o.status = 'pending_payment' AND o.payment_expires_at < now()
         ORDER BY o.payment_expires_at LIMIT $1 FOR UPDATE OF o SKIP LOCKED`,
        [limit],
      );
      const all: NewNotification[] = [];
      for (const order of rows) {
        all.push(...(await this.applyTransition(tx, order, 'expired', { userId: null, role: 'system' }, 'Payment window expired')));
      }
      return { count: rows.length, notes: all };
    });
    void this.d.notifications.dispatch(notes);
    return count;
  }

  /**
   * Performs one validated status change inside the caller's transaction:
   * status + timestamps, stock release, payment refund flags, history row, notifications.
   */
  private async applyTransition(
    tx: Queryable,
    order: LockedOrder,
    to: OrderStatus,
    actor: { userId: string | null; role: Actor },
    note?: string,
  ): Promise<NewNotification[]> {
    const from = order.status;
    if (!canTransition(from, to, actor.role)) {
      throw conflict('INVALID_STATUS_TRANSITION', `Cannot change an order from ${from} to ${to}`, {
        from,
        to,
        allowed: allowedTransitions(from, actor.role),
      });
    }
    const releases = RELEASES_STOCK.has(to);
    // `AND status = $3` makes the update conditional on the state we validated (optimistic guard).
    const upd = await tx.query(
      `UPDATE orders SET status = $2,
         placed_at = CASE WHEN $2 = 'placed' THEN now() ELSE placed_at END,
         delivered_at = CASE WHEN $2 = 'delivered' THEN now() ELSE delivered_at END,
         cancelled_at = CASE WHEN $4 THEN now() ELSE cancelled_at END,
         cancel_reason = CASE WHEN $4 THEN $5 ELSE cancel_reason END,
         payment_expires_at = CASE WHEN $2 <> 'pending_payment' THEN NULL ELSE payment_expires_at END
       WHERE id = $1 AND status = $3`,
      [order.id, to, from, releases, note ?? null],
    );
    if (upd.rowCount !== 1) throw conflict('ORDER_STATE_CHANGED', 'This order was just updated. Refresh and try again.');

    let refunded = false;
    if (releases) {
      // Return reserved units to inventory in the same transaction as the status change.
      await tx.query(
        `UPDATE products p SET stock_quantity = p.stock_quantity + oi.quantity
         FROM order_items oi WHERE oi.order_id = $1 AND oi.product_id = p.id`,
        [order.id],
      );
      const r = await tx.query(`UPDATE payments SET status = $2 WHERE order_id = $1 AND status = 'captured'`, [order.id, this.refundStatus()]);
      refunded = (r.rowCount ?? 0) > 0;
      await tx.query(
        `UPDATE payments SET status = 'failed', failure_reason = COALESCE(failure_reason, $2)
         WHERE order_id = $1 AND status = 'created'`,
        [order.id, to === 'expired' ? 'order_expired' : 'order_cancelled'],
      );
    }

    await tx.query(
      'INSERT INTO order_status_history (order_id, from_status, to_status, changed_by, note) VALUES ($1, $2, $3, $4, $5)',
      [order.id, from, to, actor.userId, note ?? null],
    );
    return this.d.notifications.record(tx, notificationsForTransition(order, from, to, actor.role, refunded));
  }
}
