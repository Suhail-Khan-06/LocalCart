import type { Env } from '../../config/env.js';
import type { Queryable } from '../../db/pool.js';
import { PRODUCT_COLUMNS, type ProductRow, toProductJson } from '../catalog/product-sql.js';

export type CartIssue = 'unavailable' | 'out_of_stock' | 'insufficient_stock' | 'exceeds_max_per_order' | null;

export interface PricingRules {
  deliveryFeePaise: number;
  freeDeliveryThresholdPaise: number;
}

export const pricingFromEnv = (env: Env): PricingRules => ({
  deliveryFeePaise: env.DELIVERY_FEE_PAISE,
  freeDeliveryThresholdPaise: env.FREE_DELIVERY_THRESHOLD_PAISE,
});

/** Authoritative delivery fee — the client only ever displays what the server computes. */
export function deliveryFeeFor(subtotalPaise: number, rules: PricingRules): number {
  if (subtotalPaise === 0) return 0;
  return subtotalPaise >= rules.freeDeliveryThresholdPaise ? 0 : rules.deliveryFeePaise;
}

/** Builds the cart view with current prices, stock issues and server-computed totals. */
export async function getCart(db: Queryable, userId: string, rules: PricingRules) {
  const { rows } = await db.query<ProductRow & { quantity: number; added_at: Date }>(
    `SELECT ${PRODUCT_COLUMNS}, ci.quantity, ci.added_at
     FROM cart_items ci
     JOIN products p ON p.id = ci.product_id
     JOIN merchants m ON m.id = p.merchant_id
     JOIN categories c ON c.id = p.category_id
     WHERE ci.user_id = $1
     ORDER BY ci.added_at, p.id`,
    [userId],
  );

  const items = rows.map((r) => {
    let issue: CartIssue = null;
    if (!r.is_active) issue = 'unavailable';
    else if (r.stock_quantity === 0) issue = 'out_of_stock';
    else if (r.quantity > r.stock_quantity) issue = 'insufficient_stock';
    else if (r.quantity > r.max_per_order) issue = 'exceeds_max_per_order';
    return {
      product: toProductJson(r),
      quantity: r.quantity,
      line_total_paise: r.price_paise * r.quantity,
      issue,
    };
  });

  const subtotal = items.reduce((s, i) => s + i.line_total_paise, 0);
  const deliveryFee = deliveryFeeFor(subtotal, rules);
  const first = rows[0];
  return {
    merchant: first ? { id: first.merchant_id, name: first.merchant_name, is_open: first.merchant_is_open } : null,
    items,
    item_count: items.reduce((s, i) => s + i.quantity, 0),
    subtotal_paise: subtotal,
    delivery_fee_paise: deliveryFee,
    total_paise: subtotal + deliveryFee,
    free_delivery_threshold_paise: rules.freeDeliveryThresholdPaise,
    free_delivery_remaining_paise: subtotal > 0 ? Math.max(0, rules.freeDeliveryThresholdPaise - subtotal) : 0,
    has_issues: items.some((i) => i.issue !== null) || (first ? !first.merchant_is_open : false),
  };
}
