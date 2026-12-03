import type { Queryable } from '../../db/pool.js';
import { ACTIVE_STATUSES, PAID_STATUSES } from '../orders/state-machine.js';

const list = (s: readonly string[]) => s.map((x) => `'${x}'`).join(', ');
const TZ = 'Asia/Kolkata';

/**
 * Sales analytics for one store. Revenue counts paid, non-cancelled orders,
 * bucketed by the day they were placed in India Standard Time.
 */
export async function merchantAnalytics(db: Queryable, merchantId: string, days: number) {
  const [summary, today, daily, top, open, lowStock] = await Promise.all([
    db.query<{ revenue_paise: number; orders: number; avg_order_paise: number; cancelled: number }>(
      `SELECT coalesce(sum(total_paise) FILTER (WHERE status IN (${list(PAID_STATUSES)})), 0) AS revenue_paise,
              count(*) FILTER (WHERE status IN (${list(PAID_STATUSES)})) AS orders,
              coalesce(round(avg(total_paise) FILTER (WHERE status IN (${list(PAID_STATUSES)}))), 0) AS avg_order_paise,
              count(*) FILTER (WHERE status = 'cancelled') AS cancelled
       FROM orders
       WHERE merchant_id = $1 AND placed_at >= (date_trunc('day', now() AT TIME ZONE '${TZ}') - make_interval(days => $2 - 1)) AT TIME ZONE '${TZ}'`,
      [merchantId, days],
    ),
    db.query<{ revenue_paise: number; orders: number }>(
      `SELECT coalesce(sum(total_paise), 0) AS revenue_paise, count(*) AS orders
       FROM orders
       WHERE merchant_id = $1 AND status IN (${list(PAID_STATUSES)})
         AND placed_at >= date_trunc('day', now() AT TIME ZONE '${TZ}') AT TIME ZONE '${TZ}'`,
      [merchantId],
    ),
    db.query<{ date: string; revenue_paise: number; orders: number }>(
      `WITH days AS (
         SELECT generate_series(date_trunc('day', now() AT TIME ZONE '${TZ}') - make_interval(days => $2 - 1),
                                date_trunc('day', now() AT TIME ZONE '${TZ}'), interval '1 day')::date AS day)
       SELECT to_char(d.day, 'YYYY-MM-DD') AS date,
              coalesce(sum(o.total_paise), 0) AS revenue_paise, count(o.id) AS orders
       FROM days d
       LEFT JOIN orders o ON o.merchant_id = $1 AND o.status IN (${list(PAID_STATUSES)})
            AND (o.placed_at AT TIME ZONE '${TZ}')::date = d.day
       GROUP BY d.day ORDER BY d.day`,
      [merchantId, days],
    ),
    db.query(
      `SELECT oi.product_id, oi.product_name AS name, sum(oi.quantity) AS units, sum(oi.line_total_paise) AS revenue_paise
       FROM order_items oi JOIN orders o ON o.id = oi.order_id
       WHERE o.merchant_id = $1 AND o.status IN (${list(PAID_STATUSES)})
         AND o.placed_at >= now() - make_interval(days => $2)
       GROUP BY oi.product_id, oi.product_name ORDER BY units DESC, revenue_paise DESC LIMIT 5`,
      [merchantId, days],
    ),
    db.query<{ status: string; count: number }>(
      `SELECT status, count(*) AS count FROM orders WHERE merchant_id = $1 AND status IN (${list(ACTIVE_STATUSES)}) GROUP BY status`,
      [merchantId],
    ),
    db.query(
      `SELECT id, name, unit_label, stock_quantity, low_stock_threshold FROM products
       WHERE merchant_id = $1 AND is_active AND stock_quantity <= low_stock_threshold
       ORDER BY stock_quantity, name LIMIT 10`,
      [merchantId],
    ),
  ]);

  const openCounts = Object.fromEntries(ACTIVE_STATUSES.map((s) => [s, 0])) as Record<string, number>;
  for (const row of open.rows) openCounts[row.status] = row.count;

  return {
    range_days: days,
    summary: summary.rows[0],
    today: today.rows[0],
    daily: daily.rows,
    top_products: top.rows,
    open_orders: openCounts,
    low_stock: lowStock.rows,
  };
}
