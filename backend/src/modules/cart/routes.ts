import { Router } from 'express';
import { z } from 'zod';
import type { AppDeps } from '../../deps.js';
import { withTransaction } from '../../db/tx.js';
import { AppError, conflict, notFound } from '../../lib/errors.js';
import { parse } from '../../lib/validate.js';
import { currentUser } from '../../middleware/auth.js';
import { getCart, pricingFromEnv } from './cart-service.js';

const ProductId = z.uuid();
const PutItem = z.object({
  quantity: z.number().int().min(1).max(100),
  /** When the cart holds another store's items, clear it first (single-store cart). */
  replace_cart: z.boolean().optional().default(false),
});

export function cartRouter({ db, env }: AppDeps): Router {
  const r = Router();
  const rules = pricingFromEnv(env);

  r.get('/cart', async (req, res) => {
    res.json({ data: await getCart(db, currentUser(req).id, rules) });
  });

  r.put('/cart/items/:productId', async (req, res) => {
    const user = currentUser(req);
    const productId = parse(ProductId, req.params.productId);
    const body = parse(PutItem, req.body);

    await withTransaction(db, async (tx) => {
      // Serialise concurrent cart edits by the same user (e.g. double taps).
      await tx.query('SELECT pg_advisory_xact_lock(hashtext($1))', [`cart:${user.id}`]);
      const { rows } = await tx.query<{
        merchant_id: string;
        stock_quantity: number;
        max_per_order: number;
        is_active: boolean;
      }>('SELECT merchant_id, stock_quantity, max_per_order, is_active FROM products WHERE id = $1', [productId]);
      const product = rows[0];
      if (!product || !product.is_active) throw notFound('Product');
      if (body.quantity > product.max_per_order) {
        throw new AppError(400, 'EXCEEDS_MAX_PER_ORDER', `You can add at most ${product.max_per_order} of this item`, {
          max_per_order: product.max_per_order,
        });
      }
      if (body.quantity > product.stock_quantity) {
        throw conflict(
          'INSUFFICIENT_STOCK',
          product.stock_quantity === 0 ? 'This item is out of stock' : `Only ${product.stock_quantity} left in stock`,
          { available: product.stock_quantity },
        );
      }

      const other = await tx.query<{ merchant_id: string }>(
        `SELECT DISTINCT p.merchant_id FROM cart_items ci JOIN products p ON p.id = ci.product_id
         WHERE ci.user_id = $1 AND p.merchant_id <> $2`,
        [user.id, product.merchant_id],
      );
      if (other.rowCount) {
        if (!body.replace_cart) {
          throw conflict('CART_STORE_CONFLICT', 'Your cart has items from another store. Replace them?');
        }
        await tx.query('DELETE FROM cart_items WHERE user_id = $1', [user.id]);
      }

      await tx.query(
        `INSERT INTO cart_items (user_id, product_id, quantity) VALUES ($1, $2, $3)
         ON CONFLICT (user_id, product_id) DO UPDATE SET quantity = EXCLUDED.quantity`,
        [user.id, productId, body.quantity],
      );
    });
    res.json({ data: await getCart(db, user.id, rules) });
  });

  r.delete('/cart/items/:productId', async (req, res) => {
    const user = currentUser(req);
    const productId = parse(ProductId, req.params.productId);
    await db.query('DELETE FROM cart_items WHERE user_id = $1 AND product_id = $2', [user.id, productId]);
    res.json({ data: await getCart(db, user.id, rules) });
  });

  r.delete('/cart', async (req, res) => {
    const user = currentUser(req);
    await db.query('DELETE FROM cart_items WHERE user_id = $1', [user.id]);
    res.json({ data: await getCart(db, user.id, rules) });
  });

  return r;
}
