import { Router } from 'express';
import { z } from 'zod';
import type { AppDeps } from '../../deps.js';
import { notFound } from '../../lib/errors.js';
import { sqlDistanceKm } from '../../lib/geo.js';
import { offsetOf, PaginationQuery, toPage } from '../../lib/pagination.js';
import { parse } from '../../lib/validate.js';
import { escapeLike, PRODUCT_COLUMNS, PRODUCT_FROM, type ProductRow, toProductJson } from './product-sql.js';

const Uuid = z.uuid();

const MerchantsQuery = z.object({
  lat: z.coerce.number().min(-90).max(90).optional(),
  lng: z.coerce.number().min(-180).max(180).optional(),
});

const ProductsQuery = PaginationQuery.extend({
  merchant_id: z.uuid().optional(),
  category: z.string().trim().max(50).optional(), // category slug
  q: z.string().trim().max(80).optional(),
  sort: z.enum(['relevance', 'popular', 'price_asc', 'price_desc', 'newest', 'name', 'discount']).default('popular'),
  min_price: z.coerce.number().int().min(0).optional(), // paise
  max_price: z.coerce.number().int().min(0).optional(),
  in_stock: z.enum(['true', 'false']).optional(),
  featured: z.enum(['true', 'false']).optional(),
});

export const MERCHANT_COLUMNS = `m.id, m.name, m.slug, m.description, m.phone, m.address_line, m.city, m.pincode,
  m.latitude, m.longitude, m.delivery_radius_km, m.avg_prep_minutes, m.cover_image_url, m.is_open,
  (SELECT count(*) FROM products p WHERE p.merchant_id = m.id AND p.is_active) AS product_count`;

export function catalogRouter({ db }: AppDeps): Router {
  const r = Router();

  r.get('/categories', async (_req, res) => {
    const { rows } = await db.query('SELECT id, slug, name, icon FROM categories ORDER BY sort_order, name');
    res.set('Cache-Control', 'public, max-age=300').json({ data: rows });
  });

  r.get('/merchants', async (req, res) => {
    const { lat, lng } = parse(MerchantsQuery, req.query);
    if (lat !== undefined && lng !== undefined) {
      const dist = sqlDistanceKm('$1::float8', '$2::float8', 'm.latitude::float8', 'm.longitude::float8');
      const { rows } = await db.query(
        `SELECT ${MERCHANT_COLUMNS}, round((${dist})::numeric, 2) AS distance_km,
                (${dist}) <= m.delivery_radius_km AS delivers_to_location
         FROM merchants m ORDER BY ${dist} ASC LIMIT 50`,
        [lat, lng],
      );
      res.json({ data: rows });
      return;
    }
    const { rows } = await db.query(
      `SELECT ${MERCHANT_COLUMNS}, NULL::numeric AS distance_km, NULL::boolean AS delivers_to_location
       FROM merchants m ORDER BY m.name LIMIT 50`,
    );
    res.json({ data: rows });
  });

  r.get('/merchants/:id', async (req, res) => {
    const id = parse(Uuid, req.params.id);
    const { rows } = await db.query(
      `SELECT ${MERCHANT_COLUMNS}, NULL::numeric AS distance_km, NULL::boolean AS delivers_to_location
       FROM merchants m WHERE m.id = $1`,
      [id],
    );
    if (!rows[0]) throw notFound('Store');
    res.json({ data: rows[0] });
  });

  r.get('/products', async (req, res) => {
    const q = parse(ProductsQuery, req.query);
    const where = ['p.is_active'];
    const params: unknown[] = [];
    const add = (v: unknown) => {
      params.push(v);
      return `$${params.length}`;
    };

    if (q.merchant_id) where.push(`p.merchant_id = ${add(q.merchant_id)}`);
    if (q.category) where.push(`c.slug = ${add(q.category)}`);
    if (q.min_price !== undefined) where.push(`p.price_paise >= ${add(q.min_price)}`);
    if (q.max_price !== undefined) where.push(`p.price_paise <= ${add(q.max_price)}`);
    if (q.in_stock === 'true') where.push('p.stock_quantity > 0');
    if (q.featured === 'true') where.push('p.is_featured');
    if (q.q) {
      const like = add(`%${escapeLike(q.q)}%`);
      where.push(`(p.name ILIKE ${like} OR c.name ILIKE ${like} OR p.description ILIKE ${like})`);
    }
    const whereSql = where.join(' AND ');
    const countParams = [...params]; // snapshot before list-only params (ranking, limit, offset)

    const STATIC_ORDER: Record<Exclude<typeof q.sort, 'relevance'>, string> = {
      popular: `p.is_featured DESC, (SELECT coalesce(sum(oi.quantity), 0) FROM order_items oi WHERE oi.product_id = p.id) DESC, p.name`,
      price_asc: 'p.price_paise ASC, p.name',
      price_desc: 'p.price_paise DESC, p.name',
      newest: 'p.created_at DESC',
      name: 'p.name ASC',
      discount: '(p.mrp_paise - p.price_paise)::float / p.mrp_paise DESC, p.name',
    };
    // Only bind the ranking parameter when it is actually used in the SQL.
    const orderBy =
      q.sort === 'relevance'
        ? q.q
          ? `similarity(p.name, ${add(q.q)}::text) DESC, p.name`
          : 'p.is_featured DESC, p.name'
        : STATIC_ORDER[q.sort];

    const limit = add(q.limit);
    const offset = add(offsetOf(q));
    const [list, count] = await Promise.all([
      // In-stock products first, so customers see buyable items before sold-out ones.
      db.query<ProductRow>(
        `SELECT ${PRODUCT_COLUMNS} ${PRODUCT_FROM} WHERE ${whereSql}
         ORDER BY (p.stock_quantity > 0) DESC, ${orderBy}, p.id LIMIT ${limit} OFFSET ${offset}`,
        params,
      ),
      db.query<{ total: number }>(`SELECT count(*) AS total ${PRODUCT_FROM} WHERE ${whereSql}`, countParams),
    ]);
    res.json(toPage(list.rows.map(toProductJson), count.rows[0]!.total, q));
  });

  r.get('/products/:id', async (req, res) => {
    const id = parse(Uuid, req.params.id);
    const { rows } = await db.query<ProductRow>(`SELECT ${PRODUCT_COLUMNS} ${PRODUCT_FROM} WHERE p.id = $1 AND p.is_active`, [id]);
    if (!rows[0]) throw notFound('Product');
    res.json({ data: toProductJson(rows[0]) });
  });

  return r;
}
