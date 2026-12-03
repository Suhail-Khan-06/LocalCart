# LocalCart — Architecture

## 1. System overview

```mermaid
flowchart LR
  subgraph Device["Flutter app (Android / Web)"]
    UI[Screens + design system] --> State[Riverpod notifiers]
    State --> Repo[Repositories]
    Repo --> Dio[Dio API client<br/>auth + retry interceptors]
    State --> FA[Firebase Auth SDK]
    State --> GPS[Geolocator]
  end

  FA -- "sign-in → ID token (JWT)" --> FBAuth[(Firebase Auth<br/>or local emulator)]
  Dio -- "HTTPS JSON + Bearer ID token" --> API

  subgraph Backend["Node.js modular monolith (Express 5, TypeScript)"]
    API[Routes + zod validation] --> MW[Auth middleware<br/>verify token → load user/role]
    MW --> SVC[Domain services<br/>catalog · cart · orders · payments · merchant]
    SVC --> PAY[PaymentProvider<br/>simulated / Razorpay test]
    SVC --> PUSH[PushProvider<br/>FCM / log-only]
    SVC --> STORE[ImageStorage<br/>local disk]
    SWEEP[Reservation sweeper] --> SVC
  end

  MW -- verifyIdToken --> FBAuth
  SVC --> PG[(PostgreSQL 17)]
  PUSH --> FCM[(Firebase Cloud Messaging)]
  PAY --> RZP[(Razorpay test API)]
```

**One backend, one app, two roles.** The same Flutter app shows a customer shell or a merchant shell depending on the role returned by the backend. The backend is a single deployable (modular monolith): modules share one database and one process, but each module owns its routes, validation schemas and service logic.

## 2. Key decisions and trade-offs

| Decision | Choice | Why / trade-off |
|---|---|---|
| Backend language | TypeScript on Node 22, Express 5 | Types catch contract bugs early; Express is what the target job posts list. Cost: a build step (`tsc`). |
| DB access | `pg` + hand-written SQL, plain `.sql` migrations with a tiny runner | Transactions, row locks and conditional updates are explicit and easy to explain in interviews. Cost: no auto-generated types — mapped by hand in services. |
| Validation | `zod` schemas per route | One schema gives parsing, defaults and readable 400 errors. |
| Identity | Firebase Auth (email/password + Google). Backend verifies the ID token with Firebase Admin SDK | Offloads password storage/OAuth. Local dev uses the **Firebase Auth Emulator** with a `demo-` project id, so no cloud account is needed. |
| Roles | Stored in **our** `users.role` column, not in Firebase custom claims | The server is the only writer; a role change takes effect on the next request (no token refresh needed). Customers cannot self-promote — no API accepts `role`. Merchants are created by seed/CLI. |
| Local database | `embedded-postgres` (real PostgreSQL 17 binaries via npm) | No admin install on Windows. Any external PostgreSQL works via `DATABASE_URL`; CI uses a Postgres service container. |
| Money | Integer **paise** (`price_paise INTEGER`) | Floating point cannot represent 0.1 exactly; integers are exact. |
| Cart scope | Single store per cart (like quick-commerce apps) | Each order belongs to exactly one merchant → simple isolation and fulfilment. |
| Payments | `PaymentProvider` interface: `simulated` (default, clearly labelled) and `razorpay` (test mode, needs free test keys) | Same verification + idempotency code path for both. Simulated gateway signs results with HMAC exactly like Razorpay, so the server never trusts the client's "success". |
| Push | `PushProvider`: `fcm` when a service account is configured, otherwise `log` | In-app notification history always works locally; FCM needs a real (free) Firebase project. |
| Images | `ImageStorage` interface, implemented for local disk (`/uploads`) | Zero-cost and offline. A cloud implementation (e.g. object storage) would slot in behind the same interface; not built. |
| Maps | `geolocator` for GPS, `flutter_map` + OpenStreetMap tiles (configurable tile URL), straight-line distance | No Maps SDK and no API key. Not route-aware: the line and km are straight-line. |

## 3. Critical flows

### Checkout (stock reservation)

```mermaid
sequenceDiagram
  participant App
  participant API
  participant DB as PostgreSQL
  participant GW as Payment provider
  App->>API: POST /orders (Idempotency-Key, address_id)
  API->>DB: BEGIN
  API->>DB: read cart + current prices (server-authoritative)
  API->>DB: UPDATE products SET stock = stock - q WHERE id = $1 AND stock >= q  (per item, id order)
  alt any row not updated
    API->>DB: ROLLBACK
    API-->>App: 409 INSUFFICIENT_STOCK
  else all reserved
    API->>DB: INSERT order(pending_payment, expires_at = now()+15m) + items (price snapshot)
    API->>DB: COMMIT
    API->>GW: create provider order (amount from DB)
    API-->>App: order + payment session
  end
  App->>GW: pay (Razorpay checkout / simulated sheet)
  GW-->>App: payment_id + signature
  App->>API: POST /payments/verify
  API->>API: HMAC-SHA256 signature check
  API->>DB: BEGIN; lock payment row FOR UPDATE
  API->>DB: if already captured → return same result (idempotent)
  API->>DB: else payment=captured, order=placed, history row, notification; COMMIT
```

* **Overselling** is impossible because the decrement is a single conditional `UPDATE … WHERE stock >= q`. PostgreSQL row locks serialize concurrent updates of the same product; the second buyer's update matches 0 rows and the transaction rolls back.
* **Abandoned payments**: stock is reserved for `PAYMENT_WINDOW_MINUTES` (15). A sweeper (every 60 s, `FOR UPDATE SKIP LOCKED`) marks expired `pending_payment` orders as `expired` and restores stock in the same transaction.
* **Failed payment**: recorded on the payment row; the order stays `pending_payment`, so the customer can retry until expiry.
* **Late success after expiry**: the payment is recorded and flagged `refund_pending` rather than silently resurrecting the order.
* **Duplicate order submission**: `UNIQUE (customer_id, idempotency_key)` — a retried POST returns the original order.
* **Duplicate payment confirmation**: payment row lock + status check, and a partial unique index allows at most one captured payment per order.

### Order status machine

```
pending_payment ──pay──▶ placed ──accept──▶ accepted ──▶ packed ──▶ out_for_delivery ──▶ delivered
      │                    │                   │
      ├─cancel (customer)  ├─cancel (customer) └─cancel (merchant)
      └─timeout ▶ expired  └─reject (merchant)
                              ▼
                          cancelled   (stock restored; captured payment → refund_pending)
```

Transitions are defined in one table in code (`orders/state-machine.ts`) and enforced server-side with `UPDATE … WHERE status = $expected` so two concurrent transitions cannot both win.

## 4. Database schema

```mermaid
erDiagram
  users ||--o| merchants : owns
  users ||--o{ addresses : has
  users ||--o{ cart_items : has
  users ||--o{ wishlist_items : has
  users ||--o{ orders : places
  users ||--o{ device_tokens : registers
  users ||--o{ notifications : receives
  merchants ||--o{ products : sells
  merchants ||--o{ orders : fulfils
  categories ||--o{ products : groups
  products ||--o{ product_images : has
  products ||--o{ cart_items : in
  products ||--o{ wishlist_items : in
  products ||--o{ order_items : "snapshot of"
  orders ||--|{ order_items : contains
  orders ||--o{ payments : "paid by"
  orders ||--o{ order_status_history : logs

  users { uuid id PK; text firebase_uid UK; text email UK; text role }
  merchants { uuid id PK; uuid owner_user_id FK,UK; text name; numeric latitude; numeric longitude; bool is_open }
  categories { int id PK; text slug UK; text name }
  products { uuid id PK; uuid merchant_id FK; int category_id FK; int price_paise; int mrp_paise; int stock_quantity; int low_stock_threshold; bool is_active }
  product_images { uuid id PK; uuid product_id FK; text url; int sort_order }
  cart_items { uuid user_id PK,FK; uuid product_id PK,FK; int quantity }
  wishlist_items { uuid user_id PK,FK; uuid product_id PK,FK }
  addresses { uuid id PK; uuid user_id FK; text line1; text pincode; numeric latitude; numeric longitude; bool is_default }
  orders { uuid id PK; text order_number UK; uuid customer_id FK; uuid merchant_id FK; text status; int total_paise; jsonb delivery_address; uuid idempotency_key; timestamptz payment_expires_at }
  order_items { uuid id PK; uuid order_id FK; uuid product_id FK; text product_name; int unit_price_paise; int quantity }
  payments { uuid id PK; uuid order_id FK; text provider; text provider_order_id UK; text provider_payment_id UK; int amount_paise; text status }
  order_status_history { bigint id PK; uuid order_id FK; text from_status; text to_status; uuid changed_by }
  device_tokens { uuid id PK; uuid user_id FK; text token UK; text platform }
  notifications { uuid id PK; uuid user_id FK; text type; text title; jsonb data; timestamptz read_at }
```

Notes:
* Inventory is a column on `products` (`stock_quantity CHECK (stock_quantity >= 0)`) — the CHECK constraint is a final safety net behind the conditional update.
* Orders store a **snapshot** of item names/prices and the delivery address (`jsonb`) so later edits never change history.
* Indexes: products `(merchant_id, is_active)`, `(category_id)`, trigram index on `name` for search; orders `(customer_id, created_at DESC)`, `(merchant_id, status, created_at DESC)`, partial index on `payment_expires_at WHERE status = 'pending_payment'` for the sweeper.

## 5. REST API (v1)

Base path `/api/v1`. JSON everywhere. Errors: `{"error": {"code": "INSUFFICIENT_STOCK", "message": "...", "details": {...}}}`. Lists: `?page=&limit=` → `{"data": [...], "page": 1, "limit": 20, "total": 57}`.

| Area | Endpoints | Access |
|---|---|---|
| Health | `GET /health` | public |
| Session | `POST /auth/session` (upsert user from token), `GET /me`, `PATCH /me` | any signed-in user |
| Catalogue | `GET /merchants?lat&lng`, `GET /merchants/:id`, `GET /categories`, `GET /products?merchant_id&category&q&sort&min_price&max_price&in_stock`, `GET /products/:id` | public |
| Cart | `GET /cart`, `PUT /cart/items/:productId`, `DELETE /cart/items/:productId`, `DELETE /cart` | customer |
| Wishlist | `GET /wishlist`, `PUT /wishlist/:productId`, `DELETE /wishlist/:productId` | customer |
| Addresses | `GET/POST /addresses`, `PATCH/DELETE /addresses/:id` | customer (own) |
| Orders | `POST /orders` (Idempotency-Key), `GET /orders`, `GET /orders/:id`, `POST /orders/:id/cancel`, `POST /orders/:id/payments` (retry) | customer (own) |
| Payments | `POST /payments/verify`, `POST /payments/failure` | customer (own) |
| Simulated gateway | `POST /simulated-gateway/pay` | customer; only when `PAYMENT_PROVIDER=simulated` |
| Notifications | `GET /notifications`, `POST /notifications/:id/read`, `POST /notifications/read-all`, `POST /devices`, `DELETE /devices/:token` | signed-in |
| Merchant | `GET/PATCH /merchant/store`, `GET/POST /merchant/products`, `PATCH /merchant/products/:id`, `POST /merchant/products/:id/stock`, `POST/DELETE /merchant/products/:id/images[/:imageId]`, `GET /merchant/orders`, `GET /merchant/orders/:id`, `POST /merchant/orders/:id/status`, `GET /merchant/analytics` | merchant (own store only) |

Full request/response examples live in [`API.md`](API.md).

## 6. Repository layout

```
localcart/
  backend/              Express API (TypeScript)
    src/
      config/           env parsing (zod)
      db/               pool, transactions, migrations/*.sql, migrate + seed scripts
      middleware/       auth, roles, validation, errors
      modules/          catalog, cart, wishlist, addresses, orders, payments, merchant, notifications, users
      providers/        payments/, push/, storage/, auth/ (token verifiers)
      jobs/             reservation sweeper
    tests/              vitest + supertest against a real PostgreSQL
  mobile/               Flutter app (feature-first: lib/features/<feature>/{data,application,presentation})
  docs/                 architecture, API, progress, learning guide, interview guide, deployment
  .github/workflows/    CI
```

## 7. Environments

| | Local dev (default) | Hosted (optional) |
|---|---|---|
| Database | embedded PostgreSQL on port 5433 | any managed PostgreSQL 14+ via `DATABASE_URL` |
| Auth | Firebase Auth Emulator, project `demo-localcart` | Real Firebase project (Spark, free) |
| Payments | simulated provider | Razorpay test mode: server-side provider written (order creation + signature check, unit-tested), **not** run against Razorpay and no checkout SDK in the app yet |
| Push | log-only + in-app history | FCM: server-side sender + device-token API written, **not** verified; the app does not register FCM tokens yet |
| Images | `backend/uploads` | `backend/uploads` on a persistent disk (ephemeral on free hosts; see DEPLOYMENT.md) |
| API host | `localhost:8080` (Android emulator: `10.0.2.2:8080`) | any Node 22 host; see DEPLOYMENT.md |
