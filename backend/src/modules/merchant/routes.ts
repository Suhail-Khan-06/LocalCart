import { Router } from 'express';
import multer from 'multer';
import { z } from 'zod';
import type { AppDeps } from '../../deps.js';
import { withTransaction } from '../../db/tx.js';
import { AppError, badRequest, conflict, notFound } from '../../lib/errors.js';
import { offsetOf, PaginationQuery, toPage } from '../../lib/pagination.js';
import { parse } from '../../lib/validate.js';
import { currentMerchantId, currentUser } from '../../middleware/auth.js';
import { sniffImageType } from '../../providers/storage/storage.js';
import { MERCHANT_COLUMNS } from '../catalog/routes.js';
import { escapeLike, PRODUCT_COLUMNS, PRODUCT_FROM, type ProductRow, toProductJson } from '../catalog/product-sql.js';
import type { OrderService } from '../orders/order-service.js';
import { ORDER_STATUSES } from '../orders/state-machine.js';
import { merchantAnalytics } from './analytics.js';

const Id = z.uuid();
const MAX_IMAGES_PER_PRODUCT = 6;

const PatchStore = z
  .object({
    name: z.string().trim().min(2).max(80),
    description: z.string().trim().max(300).nullable(),
    phone: z.string().trim().regex(/^\+?[0-9]{10,13}$/, 'Enter a valid phone number').nullable(),
    is_open: z.boolean(),
    delivery_radius_km: z.number().min(0.5).max(30),
    avg_prep_minutes: z.number().int().min(5).max(180),
  })
  .partial()
  .strict();

const ProductFields = z.object({
  category_id: z.number().int().positive(),
  name: z.string().trim().min(2).max(120),
  description: z.string().trim().max(1000).default(''),
  unit_label: z.string().trim().min(1).max(30).default('1 pc'),
  price_paise: z.number().int().min(100, 'Price must be at least ₹1').max(10_000_000),
  mrp_paise: z.number().int().min(100).max(10_000_000).optional(),
  stock_quantity: z.number().int().min(0).max(100_000).default(0),
  low_stock_threshold: z.number().int().min(0).max(1000).default(5),
  max_per_order: z.number().int().min(1).max(100).default(10),
  is_active: z.boolean().default(true),
  is_featured: z.boolean().default(false),
});
const CreateProduct = ProductFields.refine((p) => p.mrp_paise === undefined || p.mrp_paise >= p.price_paise, {
  message: 'MRP cannot be lower than the selling price',
  path: ['mrp_paise'],
});
// Stock is changed only via the dedicated atomic endpoint below, never by overwriting it in a PATCH.
const UpdateProduct = ProductFields.omit({ stock_quantity: true }).partial().strict();

const StockAdjust = z.discriminatedUnion('mode', [
  z.object({ mode: z.literal('delta'), quantity: z.number().int().min(-100_000).max(100_000).refine((n) => n !== 0, 'Must not be 0'), reason: z.string().max(100).optional() }),
  z.object({ mode: z.literal('set'), quantity: z.number().int().min(0).max(100_000), reason: z.string().max(100).optional() }),
]);

const ProductListQuery = PaginationQuery.extend({
  q: z.string().trim().max(80).optional(),
  status: z.enum(['all', 'active', 'inactive', 'low_stock', 'out_of_stock']).default('all'),
});

const OrderListQuery = PaginationQuery.extend({
  status: z.enum(['active', 'completed', 'cancelled', ...ORDER_STATUSES.filter((s) => s !== 'pending_payment')]).optional(),
});
const StatusBody = z.object({
  status: z.enum(ORDER_STATUSES),
  note: z.string().trim().max(200).optional(),
});
const AnalyticsQuery = z.object({ days: z.coerce.number().int().refine((d) => [7, 14, 30].includes(d), 'days must be 7, 14 or 30').default(7) });

const upload = multer({ storage: multer.memoryStorage(), limits: { fileSize: 5 * 1024 * 1024, files: 1 } });

/** Merchant routes (mounted behind authenticate + requireRole('merchant')). Every query is scoped to the caller's store. */
export function merchantRouter(deps: AppDeps, orders: OrderService): Router {
  const { db, storage } = deps;
  const r = Router();

  async function ownedProduct(merchantId: string, productId: string) {
    const { rows } = await db.query<ProductRow>(`SELECT ${PRODUCT_COLUMNS} ${PRODUCT_FROM} WHERE p.id = $1 AND p.merchant_id = $2`, [
      productId,
      merchantId,
    ]);
    // 404 for another merchant's product: no information leak about other stores.
    if (!rows[0]) throw notFound('Product');
    return rows[0];
  }

  // ---- Store -----------------------------------------------------------------
  r.get('/merchant/store', async (req, res) => {
    const { rows } = await db.query(`SELECT ${MERCHANT_COLUMNS} FROM merchants m WHERE m.id = $1`, [currentMerchantId(req)]);
    res.json({ data: rows[0] });
  });

  r.patch('/merchant/store', async (req, res) => {
    const merchantId = currentMerchantId(req);
    const body = parse(PatchStore, req.body);
    const sets: string[] = [];
    const params: unknown[] = [merchantId];
    for (const [k, v] of Object.entries(body)) {
      if (v === undefined) continue;
      params.push(v);
      sets.push(`${k} = $${params.length}`);
    }
    if (sets.length) await db.query(`UPDATE merchants SET ${sets.join(', ')} WHERE id = $1`, params);
    const { rows } = await db.query(`SELECT ${MERCHANT_COLUMNS} FROM merchants m WHERE m.id = $1`, [merchantId]);
    res.json({ data: rows[0] });
  });

  // ---- Products ----------------------------------------------------------------
  r.get('/merchant/products', async (req, res) => {
    const merchantId = currentMerchantId(req);
    const q = parse(ProductListQuery, req.query);
    const where = ['p.merchant_id = $1'];
    const params: unknown[] = [merchantId];
    if (q.q) {
      params.push(`%${escapeLike(q.q)}%`);
      where.push(`p.name ILIKE $${params.length}`);
    }
    if (q.status === 'active') where.push('p.is_active');
    if (q.status === 'inactive') where.push('NOT p.is_active');
    if (q.status === 'low_stock') where.push('p.stock_quantity > 0 AND p.stock_quantity <= p.low_stock_threshold');
    if (q.status === 'out_of_stock') where.push('p.stock_quantity = 0');
    const whereSql = where.join(' AND ');
    const n = params.length;
    const [list, count] = await Promise.all([
      db.query<ProductRow>(
        `SELECT ${PRODUCT_COLUMNS} ${PRODUCT_FROM} WHERE ${whereSql}
         ORDER BY (p.stock_quantity <= p.low_stock_threshold) DESC, p.name LIMIT $${n + 1} OFFSET $${n + 2}`,
        [...params, q.limit, offsetOf(q)],
      ),
      db.query<{ total: number }>(`SELECT count(*) AS total FROM products p WHERE ${whereSql}`, params),
    ]);
    res.json(toPage(list.rows.map(toProductJson), count.rows[0]!.total, q));
  });

  r.get('/merchant/products/:id', async (req, res) => {
    res.json({ data: toProductJson(await ownedProduct(currentMerchantId(req), parse(Id, req.params.id))) });
  });

  r.post('/merchant/products', async (req, res) => {
    const merchantId = currentMerchantId(req);
    const p = parse(CreateProduct, req.body);
    const cat = await db.query('SELECT 1 FROM categories WHERE id = $1', [p.category_id]);
    if (!cat.rowCount) throw badRequest('Unknown category', { field: 'category_id' });
    const { rows } = await db.query<{ id: string }>(
      `INSERT INTO products (merchant_id, category_id, name, description, unit_label, price_paise, mrp_paise,
                             stock_quantity, low_stock_threshold, max_per_order, is_active, is_featured)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12) RETURNING id`,
      [merchantId, p.category_id, p.name, p.description, p.unit_label, p.price_paise, p.mrp_paise ?? p.price_paise,
        p.stock_quantity, p.low_stock_threshold, p.max_per_order, p.is_active, p.is_featured],
    );
    res.status(201).json({ data: toProductJson(await ownedProduct(merchantId, rows[0]!.id)) });
  });

  r.patch('/merchant/products/:id', async (req, res) => {
    const merchantId = currentMerchantId(req);
    const id = parse(Id, req.params.id);
    const body = parse(UpdateProduct, req.body);
    const current = await ownedProduct(merchantId, id);
    const price = body.price_paise ?? current.price_paise;
    // If only the price changes, keep MRP valid by raising it to at least the new price.
    const mrp = body.mrp_paise ?? Math.max(current.mrp_paise, price);
    if (mrp < price) throw new AppError(400, 'VALIDATION_ERROR', 'mrp_paise: MRP cannot be lower than the selling price');
    if (body.category_id !== undefined) {
      const cat = await db.query('SELECT 1 FROM categories WHERE id = $1', [body.category_id]);
      if (!cat.rowCount) throw badRequest('Unknown category', { field: 'category_id' });
    }
    const sets: string[] = [];
    const params: unknown[] = [id, merchantId];
    for (const [k, v] of Object.entries({ ...body, price_paise: price, mrp_paise: mrp })) {
      if (v === undefined) continue;
      params.push(v);
      sets.push(`${k} = $${params.length}`);
    }
    await db.query(`UPDATE products SET ${sets.join(', ')} WHERE id = $1 AND merchant_id = $2`, params);
    // Past orders are unaffected: order_items store their own price snapshot.
    res.json({ data: toProductJson(await ownedProduct(merchantId, id)) });
  });

  r.post('/merchant/products/:id/stock', async (req, res) => {
    const merchantId = currentMerchantId(req);
    const id = parse(Id, req.params.id);
    const body = parse(StockAdjust, req.body);
    const result =
      body.mode === 'delta'
        ? // Relative change applied atomically in SQL — safe alongside concurrent customer reservations.
          await db.query(
            `UPDATE products SET stock_quantity = stock_quantity + $3
             WHERE id = $1 AND merchant_id = $2 AND stock_quantity + $3 >= 0 RETURNING id`,
            [id, merchantId, body.quantity],
          )
        : await db.query('UPDATE products SET stock_quantity = $3 WHERE id = $1 AND merchant_id = $2 RETURNING id', [
            id,
            merchantId,
            body.quantity,
          ]);
    if (!result.rowCount) {
      await ownedProduct(merchantId, id); // 404 if not ours
      throw conflict('INSUFFICIENT_STOCK', 'Stock cannot go below zero');
    }
    res.json({ data: toProductJson(await ownedProduct(merchantId, id)) });
  });

  // ---- Product images ------------------------------------------------------------
  r.post('/merchant/products/:id/images', upload.single('image'), async (req, res) => {
    const merchantId = currentMerchantId(req);
    const id = parse(Id, req.params.id);
    await ownedProduct(merchantId, id);
    const file = req.file;
    if (!file) throw badRequest('Attach an image in the "image" field');
    // Trust the bytes, not the client-supplied filename or MIME type.
    const type = sniffImageType(file.buffer);
    if (!type) throw new AppError(415, 'UNSUPPORTED_MEDIA_TYPE', 'Only JPEG, PNG or WebP images are allowed');

    const url = await withTransaction(db, async (tx) => {
      await tx.query('SELECT id FROM products WHERE id = $1 FOR UPDATE', [id]);
      const { rows } = await tx.query<{ n: number; next: number }>(
        'SELECT count(*) AS n, coalesce(max(sort_order) + 1, 0) AS next FROM product_images WHERE product_id = $1',
        [id],
      );
      if (rows[0]!.n >= MAX_IMAGES_PER_PRODUCT) {
        throw new AppError(400, 'IMAGE_LIMIT', `A product can have at most ${MAX_IMAGES_PER_PRODUCT} images`);
      }
      const saved = await storage.save(file.buffer, type);
      await tx.query('INSERT INTO product_images (product_id, url, sort_order) VALUES ($1, $2, $3)', [id, saved, rows[0]!.next]);
      return saved;
    });
    req.log?.info({ productId: id, url }, 'product image uploaded');
    res.status(201).json({ data: toProductJson(await ownedProduct(merchantId, id)) });
  });

  r.delete('/merchant/products/:id/images/:imageId', async (req, res) => {
    const merchantId = currentMerchantId(req);
    const id = parse(Id, req.params.id);
    const imageId = parse(Id, req.params.imageId);
    await ownedProduct(merchantId, id);
    const { rows } = await db.query<{ url: string }>('DELETE FROM product_images WHERE id = $1 AND product_id = $2 RETURNING url', [
      imageId,
      id,
    ]);
    if (!rows[0]) throw notFound('Image');
    // Keep the file if a past order still references it as its snapshot image.
    const used = await db.query('SELECT 1 FROM order_items WHERE image_url = $1 LIMIT 1', [rows[0].url]);
    if (!used.rowCount) await storage.remove(rows[0].url);
    res.json({ data: toProductJson(await ownedProduct(merchantId, id)) });
  });

  // ---- Orders --------------------------------------------------------------------
  r.get('/merchant/orders', async (req, res) => {
    const q = parse(OrderListQuery, req.query);
    res.json(await orders.listForMerchant(currentMerchantId(req), q, q.status));
  });

  r.get('/merchant/orders/:id', async (req, res) => {
    res.json({ data: await orders.getForMerchant(currentMerchantId(req), parse(Id, req.params.id)) });
  });

  r.post('/merchant/orders/:id/status', async (req, res) => {
    const body = parse(StatusBody, req.body);
    const order = await orders.transitionByMerchant(
      currentUser(req),
      currentMerchantId(req),
      parse(Id, req.params.id),
      body.status,
      body.note,
    );
    res.json({ data: order });
  });

  // ---- Analytics ------------------------------------------------------------------
  r.get('/merchant/analytics', async (req, res) => {
    const { days } = parse(AnalyticsQuery, req.query);
    res.json({ data: await merchantAnalytics(db, currentMerchantId(req), days) });
  });

  return r;
}
