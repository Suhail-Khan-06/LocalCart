/** Shared SQL fragments + row mapping for products, used by catalogue, cart, wishlist and merchant modules. */

export const PRODUCT_COLUMNS = `
  p.id, p.merchant_id, m.name AS merchant_name, m.is_open AS merchant_is_open,
  p.category_id, c.slug AS category_slug, c.name AS category_name,
  p.name, p.description, p.unit_label, p.price_paise, p.mrp_paise,
  p.stock_quantity, p.low_stock_threshold, p.max_per_order,
  p.is_active, p.is_featured, p.created_at, p.updated_at,
  COALESCE((SELECT json_agg(json_build_object('id', pi.id, 'url', pi.url) ORDER BY pi.sort_order, pi.created_at)
            FROM product_images pi WHERE pi.product_id = p.id), '[]'::json) AS images`;

export const PRODUCT_FROM = `
  FROM products p
  JOIN merchants m ON m.id = p.merchant_id
  JOIN categories c ON c.id = p.category_id`;

export interface ProductRow {
  id: string;
  merchant_id: string;
  merchant_name: string;
  merchant_is_open: boolean;
  category_id: number;
  category_slug: string;
  category_name: string;
  name: string;
  description: string;
  unit_label: string;
  price_paise: number;
  mrp_paise: number;
  stock_quantity: number;
  low_stock_threshold: number;
  max_per_order: number;
  is_active: boolean;
  is_featured: boolean;
  created_at: Date;
  updated_at: Date;
  images: { id: string; url: string }[];
}

export function toProductJson(r: ProductRow) {
  return {
    id: r.id,
    merchant: { id: r.merchant_id, name: r.merchant_name, is_open: r.merchant_is_open },
    category: { id: r.category_id, slug: r.category_slug, name: r.category_name },
    name: r.name,
    description: r.description,
    unit_label: r.unit_label,
    price_paise: r.price_paise,
    mrp_paise: r.mrp_paise,
    discount_percent: r.mrp_paise > r.price_paise ? Math.round(((r.mrp_paise - r.price_paise) / r.mrp_paise) * 100) : 0,
    stock_quantity: r.stock_quantity,
    in_stock: r.stock_quantity > 0,
    is_low_stock: r.stock_quantity > 0 && r.stock_quantity <= r.low_stock_threshold,
    low_stock_threshold: r.low_stock_threshold,
    max_per_order: r.max_per_order,
    is_active: r.is_active,
    is_featured: r.is_featured,
    images: r.images,
    created_at: r.created_at,
    updated_at: r.updated_at,
  };
}

export type ProductJson = ReturnType<typeof toProductJson>;

/** Escapes LIKE wildcards in user search input. */
export const escapeLike = (s: string) => s.replace(/[\\%_]/g, (c) => `\\${c}`);
