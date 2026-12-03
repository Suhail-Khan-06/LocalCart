# LocalCart REST API (v1)

Base URL: `http://localhost:8080/api/v1` (Android emulator: `http://10.0.2.2:8080/api/v1`).
Every example below was captured from the local API with the seeded demo data (long objects shortened with `…`).

## Conventions

| Topic | Rule |
|---|---|
| Auth | `Authorization: Bearer <Firebase ID token>`. The server verifies the token with the Firebase Admin SDK, then loads the user and **role from PostgreSQL** (never from the client). |
| Money | Integer **paise** (`price_paise: 1500` = ₹15.00). |
| Lists | `?page=1&limit=20` → `{ "data": [...], "page": 1, "limit": 20, "total": 57 }` |
| Single objects | `{ "data": { ... } }` |
| Errors | `{ "error": { "code": "MACHINE_CODE", "message": "Human text", "details": { ... } } }` |
| Tracing | Every response carries `X-Request-Id`; it is also in the server log line. |
| Idempotency | `POST /orders` requires an `Idempotency-Key` (UUID) header. |

### Error codes

| HTTP | Codes |
|---|---|
| 400 | `VALIDATION_ERROR` (with `details.fields[]`), `BAD_REQUEST`, `INVALID_PAYMENT_SIGNATURE`, `CART_EMPTY` |
| 401 | `UNAUTHENTICATED` (no token), `INVALID_TOKEN` (bad or expired token) |
| 403 | `FORBIDDEN` (wrong role, or another user's / store's resource) |
| 404 | `NOT_FOUND` |
| 409 | `INSUFFICIENT_STOCK`, `CART_STORE_CONFLICT`, `EXCEEDS_MAX_PER_ORDER`, `PRODUCT_UNAVAILABLE`, `STORE_CLOSED`, `OUT_OF_DELIVERY_AREA`, `INVALID_STATUS_TRANSITION`, `ORDER_STATE_CHANGED`, `ORDER_NOT_PAYABLE`, `PAYMENT_ALREADY_PROCESSED`, `ADDRESS_LIMIT`, `IMAGE_LIMIT` |
| 402 | `PAYMENT_DECLINED` |
| 415 | `UNSUPPORTED_MEDIA_TYPE` (image upload whose bytes are not JPEG/PNG/WebP) |

## Endpoints

| Area | Method & path | Access | Notes |
|---|---|---|---|
| Health | `GET /health` (no `/api/v1` prefix) | public | DB ping + active providers |
| Session | `POST /auth/session` | signed-in | Creates/updates the user row from the token; returns profile + role |
| | `GET /me`, `PATCH /me` | signed-in | name, phone |
| Catalogue | `GET /categories` | public | |
| | `GET /merchants?lat=&lng=` | public | With coordinates: `distance_km` + `delivers_to_location` per store |
| | `GET /merchants/:id` | public | |
| | `GET /products?merchant_id=&category=&q=&sort=&min_price=&max_price=&in_stock=&page=&limit=` | public | `sort`: `popular` (default), `relevance`, `price_asc`, `price_desc`, `newest`, `name`, `discount` |
| | `GET /products/:id` | public | |
| Cart | `GET /cart` | customer | Server recomputes totals and flags issues (price change, stock) |
| | `PUT /cart/items/:productId` `{quantity, replace_cart?}` | customer | Single-store cart; `replace_cart: true` clears another store's items |
| | `DELETE /cart/items/:productId`, `DELETE /cart` | customer | |
| Wishlist | `GET /wishlist`, `PUT /wishlist/:productId`, `DELETE /wishlist/:productId` | customer | |
| Addresses | `GET /addresses`, `POST /addresses`, `PATCH /addresses/:id`, `DELETE /addresses/:id` | customer (own) | Optional `latitude`/`longitude` |
| Orders | `POST /orders` `{address_id, customer_note?}` + `Idempotency-Key` | customer | Reserves stock atomically, returns order + payment session |
| | `GET /orders`, `GET /orders/:id` | customer (own) | Detail includes `status_history` and `allowed_transitions` |
| | `POST /orders/:id/cancel` `{reason?}` | customer (own) | While `pending_payment` or `placed` (before the store accepts) |
| | `POST /orders/:id/payments` | customer (own) | New payment attempt while the reservation is valid |
| Payments | `POST /payments/verify` `{provider_order_id, provider_payment_id, signature}` | customer (own) | HMAC-SHA256 check, idempotent |
| | `POST /payments/failure` | customer (own) | Records a declined attempt; order stays payable |
| Simulated gateway | `POST /simulated-gateway/pay` `{provider_order_id, outcome}` | customer | Only when `PAYMENT_PROVIDER=simulated`. **No real money.** |
| Notifications | `GET /notifications`, `POST /notifications/:id/read`, `POST /notifications/read-all` | signed-in | In-app history |
| | `POST /devices` `{token, platform}`, `DELETE /devices/:token` | signed-in | FCM token registry (no client uses it yet; see README) |
| Merchant | `GET /merchant/store`, `PATCH /merchant/store` | merchant | `is_open`, `delivery_radius_km`, `avg_prep_minutes`, … |
| | `GET /merchant/products`, `GET /merchant/products/:id`, `POST /merchant/products`, `PATCH /merchant/products/:id` | merchant (own store) | `?q=&status=all\|active\|inactive\|low_stock\|out_of_stock` |
| | `POST /merchant/products/:id/stock` `{mode: set\|delta, quantity, reason?}` | merchant | Atomic; a `delta` that would take stock below 0 is rejected |
| | `POST /merchant/products/:id/images` (multipart `image`), `DELETE /merchant/products/:id/images/:imageId` | merchant | ≤ 5 MB, type sniffed from bytes |
| | `GET /merchant/orders?status=active\|completed\|cancelled\|<status>`, `GET /merchant/orders/:id` | merchant (own store) | |
| | `POST /merchant/orders/:id/status` `{status, reason?}` | merchant | Validated against the state machine |
| | `GET /merchant/analytics?days=7\|14\|30` | merchant | Revenue, orders, daily series, top products |

## Walk-through: checkout with the simulated gateway

**1. Add to cart** — `PUT /cart/items/a11dd19b-…` `{"quantity": 2, "replace_cart": true}` → `200`

```json
{"data": {
  "merchant": {"id": "f16598ec-…", "name": "FreshMart Koramangala", "is_open": true},
  "items": [{"product": {"name": "Fresh Coriander", "price_paise": 1500, "stock_quantity": 3, …},
             "quantity": 2, "line_total_paise": 3000, "issue": null}],
  "item_count": 2, "subtotal_paise": 3000, "delivery_fee_paise": 2500, "total_paise": 5500,
  "free_delivery_threshold_paise": 19900, "free_delivery_remaining_paise": 16900, "has_issues": false
}}
```

Validation failure — `{"quantity": 0}` → `400`

```json
{"error": {"code": "VALIDATION_ERROR", "message": "quantity: Too small: expected number to be >=1",
  "details": {"fields": [{"path": "quantity", "message": "Too small: expected number to be >=1"}]}}}
```

**2. Place the order** — `POST /orders` `{"address_id": "676f5099-…"}` with `Idempotency-Key: <uuid>` → `201`

```json
{"data": {
  "order": {"id": "de1081a5-…", "order_number": "LC261203-BE2XY", "status": "pending_payment",
            "subtotal_paise": 3000, "delivery_fee_paise": 2500, "total_paise": 5500,
            "delivery_address": {"label": "Home", "line1": "Flat 304, Lake View Apartments, 6th Cross", "latitude": 12.9339, "longitude": 77.6301, …},
            "payment_expires_at": "2026-12-03T11:22:39.269Z", …},
  "payment": {"provider": "simulated", "provider_order_id": "sim_order_WP6PuWOMw66D", "amount_paise": 5500,
              "currency": "INR", "is_simulated": true, "is_test_mode": true, "expires_at": "2026-12-03T11:22:39.269Z", …},
  "replayed": false
}}
```

Sending the **same** request again with the same key returns `200` with the same order and `"replayed": true`: no second order and no second stock reservation.

**3. Pay** (simulated) — `POST /simulated-gateway/pay` `{"provider_order_id": "sim_order_WP6PuWOMw66D", "outcome": "success"}` → `200`

```json
{"data": {"provider_order_id": "sim_order_WP6PuWOMw66D", "provider_payment_id": "sim_pay_GjKDvhyeweKY",
  "signature": "887cb950…8d38b", "simulated": true}}
```

**4. Verify on the server** — `POST /payments/verify` with the three fields above → `200`, order is now `placed`.
A tampered signature → `400 {"error": {"code": "INVALID_PAYMENT_SIGNATURE", "message": "Payment could not be verified"}}`.

**5. Merchant moves the order** — `POST /merchant/orders/de1081a5-…/status`

`{"status": "delivered"}` straight from `placed` → `409`

```json
{"error": {"code": "INVALID_STATUS_TRANSITION", "message": "Cannot change an order from placed to delivered",
  "details": {"from": "placed", "to": "delivered", "allowed": ["accepted", "cancelled"]}}}
```

`{"status": "accepted"}` → `200` with the updated order. A customer token on any `/merchant/*` route → `403 FORBIDDEN`.

**6. Analytics** — `GET /merchant/analytics?days=7` → `200`

```json
{"data": {"range_days": 7,
  "summary": {"revenue_paise": 578900, "orders": 14, "avg_order_paise": 41350, "cancelled": 5},
  "today": {"revenue_paise": 220000, "orders": 7},
  "daily": [{"date": "2026-11-27", "revenue_paise": 185100, "orders": 2}, …],
  "top_products": [{"name": "Robusta Bananas", "units": 11, "revenue_paise": 75900}, …]}}
```

(The figures come from the seeded history plus orders placed while testing.)
