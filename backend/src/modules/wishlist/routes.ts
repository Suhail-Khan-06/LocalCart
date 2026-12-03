import { Router } from 'express';
import { z } from 'zod';
import type { AppDeps } from '../../deps.js';
import { notFound } from '../../lib/errors.js';
import { parse } from '../../lib/validate.js';
import { currentUser } from '../../middleware/auth.js';
import { PRODUCT_COLUMNS, type ProductRow, toProductJson } from '../catalog/product-sql.js';

const ProductId = z.uuid();

export function wishlistRouter({ db }: AppDeps): Router {
  const r = Router();

  r.get('/wishlist', async (req, res) => {
    const { rows } = await db.query<ProductRow>(
      `SELECT ${PRODUCT_COLUMNS}
       FROM wishlist_items w
       JOIN products p ON p.id = w.product_id
       JOIN merchants m ON m.id = p.merchant_id
       JOIN categories c ON c.id = p.category_id
       WHERE w.user_id = $1 AND p.is_active
       ORDER BY w.created_at DESC`,
      [currentUser(req).id],
    );
    res.json({ data: rows.map(toProductJson) });
  });

  // PUT is idempotent: adding twice leaves one entry.
  r.put('/wishlist/:productId', async (req, res) => {
    const productId = parse(ProductId, req.params.productId);
    const { rowCount } = await db.query('SELECT 1 FROM products WHERE id = $1 AND is_active', [productId]);
    if (!rowCount) throw notFound('Product');
    await db.query('INSERT INTO wishlist_items (user_id, product_id) VALUES ($1, $2) ON CONFLICT DO NOTHING', [
      currentUser(req).id,
      productId,
    ]);
    res.status(204).end();
  });

  r.delete('/wishlist/:productId', async (req, res) => {
    const productId = parse(ProductId, req.params.productId);
    await db.query('DELETE FROM wishlist_items WHERE user_id = $1 AND product_id = $2', [currentUser(req).id, productId]);
    res.status(204).end();
  });

  return r;
}
