-- LocalCart initial schema.
-- Money is stored as INTEGER paise (1 INR = 100 paise). Timestamps are timestamptz (UTC).

CREATE EXTENSION IF NOT EXISTS citext;
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Keeps updated_at current on UPDATE.
CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- ---------------------------------------------------------------------------
-- Users & merchants
-- ---------------------------------------------------------------------------
CREATE TABLE users (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  firebase_uid  text NOT NULL UNIQUE,
  email         citext UNIQUE,
  display_name  text,
  phone         text,
  role          text NOT NULL DEFAULT 'customer' CHECK (role IN ('customer', 'merchant', 'admin')),
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER users_updated_at BEFORE UPDATE ON users FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE merchants (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id       uuid NOT NULL UNIQUE REFERENCES users(id) ON DELETE RESTRICT,
  name                text NOT NULL CHECK (length(name) BETWEEN 2 AND 80),
  slug                text NOT NULL UNIQUE,
  description         text,
  phone               text,
  address_line        text NOT NULL,
  city                text NOT NULL,
  pincode             text,
  latitude            numeric(9, 6) NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude           numeric(9, 6) NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  delivery_radius_km  numeric(5, 2) NOT NULL DEFAULT 5 CHECK (delivery_radius_km > 0),
  avg_prep_minutes    integer NOT NULL DEFAULT 20 CHECK (avg_prep_minutes > 0),
  cover_image_url     text,
  is_open             boolean NOT NULL DEFAULT true,
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER merchants_updated_at BEFORE UPDATE ON merchants FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ---------------------------------------------------------------------------
-- Catalogue
-- ---------------------------------------------------------------------------
CREATE TABLE categories (
  id          serial PRIMARY KEY,
  slug        text NOT NULL UNIQUE,
  name        text NOT NULL,
  icon        text NOT NULL DEFAULT 'category',
  sort_order  integer NOT NULL DEFAULT 0
);

CREATE TABLE products (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id          uuid NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
  category_id          integer NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
  name                 text NOT NULL CHECK (length(name) BETWEEN 2 AND 120),
  description          text NOT NULL DEFAULT '',
  unit_label           text NOT NULL DEFAULT '1 pc',
  price_paise          integer NOT NULL CHECK (price_paise > 0),
  mrp_paise            integer NOT NULL CHECK (mrp_paise >= price_paise),
  stock_quantity       integer NOT NULL DEFAULT 0 CHECK (stock_quantity >= 0),
  low_stock_threshold  integer NOT NULL DEFAULT 5 CHECK (low_stock_threshold >= 0),
  max_per_order        integer NOT NULL DEFAULT 10 CHECK (max_per_order BETWEEN 1 AND 100),
  is_active            boolean NOT NULL DEFAULT true,
  is_featured          boolean NOT NULL DEFAULT false,
  created_at           timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER products_updated_at BEFORE UPDATE ON products FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE INDEX products_merchant_active_idx ON products (merchant_id, is_active);
CREATE INDEX products_category_idx ON products (category_id);
CREATE INDEX products_name_trgm_idx ON products USING gin (name gin_trgm_ops);

CREATE TABLE product_images (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id  uuid NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  url         text NOT NULL,
  sort_order  integer NOT NULL DEFAULT 0,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX product_images_product_idx ON product_images (product_id, sort_order);

-- ---------------------------------------------------------------------------
-- Customer data
-- ---------------------------------------------------------------------------
CREATE TABLE addresses (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  label           text NOT NULL DEFAULT 'Home' CHECK (length(label) BETWEEN 1 AND 30),
  recipient_name  text NOT NULL,
  phone           text NOT NULL,
  line1           text NOT NULL,
  line2           text,
  landmark        text,
  city            text NOT NULL,
  pincode         text NOT NULL CHECK (pincode ~ '^[1-9][0-9]{5}$'),
  latitude        numeric(9, 6) CHECK (latitude BETWEEN -90 AND 90),
  longitude       numeric(9, 6) CHECK (longitude BETWEEN -180 AND 180),
  is_default      boolean NOT NULL DEFAULT false,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER addresses_updated_at BEFORE UPDATE ON addresses FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE INDEX addresses_user_idx ON addresses (user_id);
-- At most one default address per user.
CREATE UNIQUE INDEX addresses_one_default_per_user ON addresses (user_id) WHERE is_default;

CREATE TABLE cart_items (
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  product_id  uuid NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  quantity    integer NOT NULL CHECK (quantity BETWEEN 1 AND 100),
  added_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, product_id)
);

CREATE TABLE wishlist_items (
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  product_id  uuid NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, product_id)
);

-- ---------------------------------------------------------------------------
-- Orders & payments
-- ---------------------------------------------------------------------------
CREATE TABLE orders (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_number        text NOT NULL UNIQUE,
  customer_id         uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  merchant_id         uuid NOT NULL REFERENCES merchants(id) ON DELETE RESTRICT,
  status              text NOT NULL CHECK (status IN (
                        'pending_payment', 'placed', 'accepted', 'packed',
                        'out_for_delivery', 'delivered', 'cancelled', 'expired')),
  item_count          integer NOT NULL CHECK (item_count > 0),
  subtotal_paise      integer NOT NULL CHECK (subtotal_paise > 0),
  delivery_fee_paise  integer NOT NULL CHECK (delivery_fee_paise >= 0),
  total_paise         integer NOT NULL CHECK (total_paise = subtotal_paise + delivery_fee_paise),
  delivery_address    jsonb NOT NULL,           -- snapshot, immune to later address edits
  customer_note       text,
  idempotency_key     uuid NOT NULL,
  payment_expires_at  timestamptz,
  placed_at           timestamptz,
  delivered_at        timestamptz,
  cancelled_at        timestamptz,
  cancel_reason       text,
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now(),
  UNIQUE (customer_id, idempotency_key)
);
CREATE TRIGGER orders_updated_at BEFORE UPDATE ON orders FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE INDEX orders_customer_idx ON orders (customer_id, created_at DESC);
CREATE INDEX orders_merchant_status_idx ON orders (merchant_id, status, created_at DESC);
CREATE INDEX orders_pending_expiry_idx ON orders (payment_expires_at) WHERE status = 'pending_payment';

CREATE TABLE order_items (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id          uuid NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  product_id        uuid REFERENCES products(id) ON DELETE SET NULL,
  product_name      text NOT NULL,
  unit_label        text NOT NULL,
  image_url         text,
  unit_price_paise  integer NOT NULL CHECK (unit_price_paise > 0),
  quantity          integer NOT NULL CHECK (quantity > 0),
  line_total_paise  integer NOT NULL CHECK (line_total_paise = unit_price_paise * quantity)
);
CREATE INDEX order_items_order_idx ON order_items (order_id);
CREATE INDEX order_items_product_idx ON order_items (product_id);

CREATE TABLE payments (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id             uuid NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  provider             text NOT NULL CHECK (provider IN ('simulated', 'razorpay')),
  provider_order_id    text NOT NULL,
  provider_payment_id  text,
  amount_paise         integer NOT NULL CHECK (amount_paise > 0),
  currency             text NOT NULL DEFAULT 'INR',
  status               text NOT NULL DEFAULT 'created'
                         CHECK (status IN ('created', 'captured', 'failed', 'refund_pending', 'refunded')),
  failure_reason       text,
  captured_at          timestamptz,
  created_at           timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  UNIQUE (provider, provider_order_id)
);
CREATE TRIGGER payments_updated_at BEFORE UPDATE ON payments FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE INDEX payments_order_idx ON payments (order_id);
CREATE UNIQUE INDEX payments_provider_payment_uidx ON payments (provider, provider_payment_id)
  WHERE provider_payment_id IS NOT NULL;
-- Database-level guarantee: at most one captured (kept) payment per order.
-- A late or duplicate payment is stored as refund_pending instead.
CREATE UNIQUE INDEX payments_one_capture_per_order ON payments (order_id) WHERE status = 'captured';

CREATE TABLE order_status_history (
  id           bigserial PRIMARY KEY,
  order_id     uuid NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  from_status  text,
  to_status    text NOT NULL,
  changed_by   uuid REFERENCES users(id) ON DELETE SET NULL,  -- NULL = system (e.g. expiry sweeper)
  note         text,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX order_status_history_order_idx ON order_status_history (order_id, created_at);

-- ---------------------------------------------------------------------------
-- Notifications
-- ---------------------------------------------------------------------------
CREATE TABLE device_tokens (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token         text NOT NULL UNIQUE,
  platform      text NOT NULL CHECK (platform IN ('android', 'ios', 'web')),
  created_at    timestamptz NOT NULL DEFAULT now(),
  last_seen_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX device_tokens_user_idx ON device_tokens (user_id);

CREATE TABLE notifications (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  type        text NOT NULL,
  title       text NOT NULL,
  body        text NOT NULL,
  data        jsonb NOT NULL DEFAULT '{}'::jsonb,
  read_at     timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX notifications_user_idx ON notifications (user_id, created_at DESC);
CREATE INDEX notifications_unread_idx ON notifications (user_id) WHERE read_at IS NULL;
