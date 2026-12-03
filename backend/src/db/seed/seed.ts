/**
 * Resets all application data and loads the synthetic demo dataset.
 *   npm run db:seed        (refuses to run when NODE_ENV=production)
 */
import { existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import type pg from 'pg';
import { createPool } from '../pool.js';
import { runMigrations } from '../migrate.js';
import { CATEGORIES, DEMO_ADDRESSES, MERCHANTS, PRODUCTS, USERS } from './data.js';

const PUBLIC_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../../public');

/** Small deterministic PRNG so the demo history is identical on every machine. */
function mulberry32(seed: number) {
  return () => {
    seed |= 0;
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export async function seed(pool: pg.Pool, log: (m: string) => void = () => {}) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query(`TRUNCATE notifications, device_tokens, order_status_history, payments, order_items, orders,
      wishlist_items, cart_items, addresses, product_images, products, categories, merchants, users RESTART IDENTITY CASCADE`);

    const userIds = new Map<string, string>();
    for (const u of USERS) {
      const { rows } = await client.query<{ id: string }>(
        `INSERT INTO users (firebase_uid, email, display_name, phone, role) VALUES ($1, $2, $3, $4, $5) RETURNING id`,
        [u.uid, u.email, u.name, u.phone, u.role],
      );
      userIds.set(u.uid, rows[0]!.id);
    }

    const categoryIds = new Map<string, number>();
    for (const [i, c] of CATEGORIES.entries()) {
      const { rows } = await client.query<{ id: number }>(
        'INSERT INTO categories (slug, name, icon, sort_order) VALUES ($1, $2, $3, $4) RETURNING id',
        [c.slug, c.name, c.icon, i],
      );
      categoryIds.set(c.slug, rows[0]!.id);
    }

    const merchantIds = new Map<string, string>();
    for (const m of MERCHANTS) {
      const cover = existsSync(path.join(PUBLIC_DIR, 'stores', `${m.slug}.jpg`)) ? `/static/stores/${m.slug}.jpg` : null;
      const { rows } = await client.query<{ id: string }>(
        `INSERT INTO merchants (owner_user_id, name, slug, description, phone, address_line, city, pincode,
                                latitude, longitude, delivery_radius_km, avg_prep_minutes, cover_image_url)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13) RETURNING id`,
        [userIds.get(m.ownerUid), m.name, m.slug, m.description, m.phone, m.address_line, m.city, m.pincode,
          m.latitude, m.longitude, m.delivery_radius_km, m.avg_prep_minutes, cover],
      );
      merchantIds.set(m.slug, rows[0]!.id);
    }

    const products: { id: string; merchant: string; name: string; unit: string; price: number; image: string | null }[] = [];
    let withImages = 0;
    for (const p of PRODUCTS) {
      const { rows } = await client.query<{ id: string }>(
        `INSERT INTO products (merchant_id, category_id, name, description, unit_label, price_paise, mrp_paise,
                               stock_quantity, low_stock_threshold, max_per_order, is_featured)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) RETURNING id`,
        [merchantIds.get(p.merchant), categoryIds.get(p.category), p.name, p.description, p.unit, p.price, p.mrp,
          p.stock, p.lowStockThreshold ?? 5, p.maxPerOrder ?? 10, p.featured ?? false],
      );
      const id = rows[0]!.id;
      let image: string | null = null;
      if (existsSync(path.join(PUBLIC_DIR, 'products', `${p.image}.jpg`))) {
        image = `/static/products/${p.image}.jpg`;
        await client.query('INSERT INTO product_images (product_id, url, sort_order) VALUES ($1, $2, 0)', [id, image]);
        withImages++;
      }
      products.push({ id, merchant: p.merchant, name: p.name, unit: p.unit, price: p.price, image });
    }

    for (const a of DEMO_ADDRESSES) {
      await client.query(
        `INSERT INTO addresses (user_id, label, recipient_name, phone, line1, line2, landmark, city, pincode, latitude, longitude, is_default)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)`,
        [userIds.get(a.uid), a.label, a.recipient_name, a.phone, a.line1, a.line2, a.landmark, a.city, a.pincode,
          a.latitude, a.longitude, a.is_default],
      );
    }

    // ---- Order history (for analytics and order-history screens) ----
    const rand = mulberry32(42);
    const customers = [
      { uid: 'demo-customer-priya', address: DEMO_ADDRESSES[0]! },
      { uid: 'demo-customer-arjun', address: DEMO_ADDRESSES[2]! },
    ];
    const plan: { merchant: string; count: number }[] = [
      { merchant: 'freshmart-koramangala', count: 26 },
      { merchant: 'daily-bake-indiranagar', count: 14 },
      { merchant: 'green-basket-hsr', count: 10 },
    ];
    let orderCount = 0;
    for (const { merchant, count } of plan) {
      const catalogue = products.filter((p) => p.merchant === merchant);
      for (let i = 0; i < count; i++) {
        const customer = customers[Math.floor(rand() * customers.length)]!;
        const daysAgo = Math.floor(rand() * 14);
        const placedAt = new Date(Date.now() - daysAgo * 86_400_000 - Math.floor(rand() * 10 * 3600_000) - 3600_000);
        // The two most recent FreshMart orders are left in progress so the merchant has work to do.
        const status = merchant === 'freshmart-koramangala' && i < 2 ? (i === 0 ? 'placed' : 'accepted') : rand() < 0.08 ? 'cancelled' : 'delivered';
        if (status !== 'delivered' && status !== 'cancelled') placedAt.setTime(Date.now() - (i + 1) * 20 * 60_000);

        const picked = [...catalogue].sort(() => rand() - 0.5).slice(0, 1 + Math.floor(rand() * 4));
        const lines = picked.map((p) => ({ ...p, qty: 1 + Math.floor(rand() * 3) }));
        const subtotal = lines.reduce((s, l) => s + l.price * l.qty, 0);
        const fee = subtotal >= 19900 ? 0 : 2500;
        const orderNumber = `LC${placedAt.toISOString().slice(2, 10).replaceAll('-', '')}-S${String(++orderCount).padStart(4, '0')}`;

        const { rows } = await client.query<{ id: string }>(
          `INSERT INTO orders (order_number, customer_id, merchant_id, status, item_count, subtotal_paise, delivery_fee_paise,
                               total_paise, delivery_address, idempotency_key, placed_at, delivered_at, cancelled_at,
                               cancel_reason, created_at)
           VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,gen_random_uuid(),$10,$11,$12,$13,$10) RETURNING id`,
          [orderNumber, userIds.get(customer.uid), merchantIds.get(merchant), status,
            lines.reduce((s, l) => s + l.qty, 0), subtotal, fee, subtotal + fee, JSON.stringify(customer.address), placedAt,
            status === 'delivered' ? new Date(placedAt.getTime() + 40 * 60_000) : null,
            status === 'cancelled' ? new Date(placedAt.getTime() + 5 * 60_000) : null,
            status === 'cancelled' ? 'Cancelled by customer' : null],
        );
        const orderId = rows[0]!.id;
        for (const l of lines) {
          await client.query(
            `INSERT INTO order_items (order_id, product_id, product_name, unit_label, image_url, unit_price_paise, quantity, line_total_paise)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
            [orderId, l.id, l.name, l.unit, l.image, l.price, l.qty, l.price * l.qty],
          );
        }
        await client.query(
          `INSERT INTO payments (order_id, provider, provider_order_id, provider_payment_id, amount_paise, status, captured_at, created_at)
           VALUES ($1, 'simulated', $2, $3, $4, $5, $6, $6)`,
          [orderId, `sim_order_seed${orderCount}`, `sim_pay_seed${orderCount}`, subtotal + fee,
            status === 'cancelled' ? 'refunded' : 'captured', placedAt],
        );
        const steps =
          status === 'delivered'
            ? ['pending_payment', 'placed', 'accepted', 'packed', 'out_for_delivery', 'delivered']
            : status === 'cancelled'
              ? ['pending_payment', 'placed', 'cancelled']
              : status === 'accepted'
                ? ['pending_payment', 'placed', 'accepted']
                : ['pending_payment', 'placed'];
        for (const [k, s] of steps.entries()) {
          await client.query(
            `INSERT INTO order_status_history (order_id, from_status, to_status, changed_by, created_at)
             VALUES ($1, $2, $3, $4, $5)`,
            [orderId, k === 0 ? null : steps[k - 1], s,
              s === 'pending_payment' || s === 'cancelled' ? userIds.get(customer.uid) : s === 'placed' ? null : userIds.get(MERCHANTS.find((m) => m.slug === merchant)!.ownerUid),
              new Date(placedAt.getTime() + k * 7 * 60_000 - 60_000)],
          );
        }
      }
    }

    await client.query('COMMIT');
    log(`seeded ${USERS.length} users, ${MERCHANTS.length} stores, ${PRODUCTS.length} products (${withImages} with images), ${orderCount} orders`);
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  if (process.env.NODE_ENV === 'production') throw new Error('Refusing to seed a production database');
  const url = process.env.DATABASE_URL;
  if (!url) throw new Error('DATABASE_URL is not set');
  const pool = createPool(url, process.env.DATABASE_SSL === 'true');
  try {
    await runMigrations(pool, console.log);
    await seed(pool, console.log);
  } finally {
    await pool.end();
  }
}
