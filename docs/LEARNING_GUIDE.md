# LocalCart — Learning Guide

Short explanations of the engineering concepts actually used in this codebase, with pointers to where they live. Read a section before an interview; each one ends with a one-line "say it in an interview" summary.

---

## 1. Modular monolith

One deployable backend, split internally into modules (`backend/src/modules/*`), each owning its routes, validation and service logic. All modules share one PostgreSQL database, which is what lets an order and a stock change commit in **one transaction**. Microservices would need distributed transactions/sagas for the same guarantee.

> *Interview:* "I chose a modular monolith because checkout must atomically touch orders, inventory and payments — one database transaction is simpler and safer than coordinating services."

## 2. Money as integers

`0.1 + 0.2 !== 0.3` in floating point. LocalCart stores every amount as **integer paise** (`₹49.50` → `4950`) and only formats to rupees in the UI.

> *Interview:* "Prices are integer minor units end to end; the client never sends a price, the server computes totals from the database."

## 3. Authentication vs authorization

* **Authentication** = *who are you?* The app signs in with Firebase, receives an **ID token** (a signed JWT that expires after 1 hour), and sends it as `Authorization: Bearer <token>`. The backend verifies the signature, issuer, audience and expiry with the Firebase Admin SDK (`src/middleware/auth.ts`).
* **Authorization** = *what may you do?* After verification we load the user's **role** from our own `users` table and check it (`requireRole('merchant')`), then check **ownership** in every query (`WHERE merchant_id = $callerStore`).
* Customers cannot become merchants: no endpoint accepts a `role`; only `npm run user:set-role` (direct DB access) changes it.
* Accessing someone else's order returns **404, not 403** — we don't confirm that the resource exists.

> *Interview:* "Firebase proves identity; my server decides permissions. Roles live in my database, and every query is scoped by owner, so a valid token alone never grants access to another tenant's data."

## 4. Transactions and atomic inventory (no overselling)

A **transaction** groups writes so they all commit or none do (`src/db/tx.ts`). Checkout reserves stock with one conditional statement per item:

```sql
UPDATE products SET stock_quantity = stock_quantity - $qty
WHERE id = $id AND stock_quantity >= $qty
RETURNING price_paise;
```

* PostgreSQL takes a **row lock** for the UPDATE. A second buyer's UPDATE waits, then re-checks `stock_quantity >= $qty` against the *committed* value, matches 0 rows, and we roll back their whole order.
* Items are processed in **product-id order** so two orders never lock rows in opposite order (that would be a **deadlock**).
* `CHECK (stock_quantity >= 0)` is the last safety net.
* Proven by `tests/checkout.test.ts`: 8 simultaneous buyers for 1 unit → exactly 1 order.

Alternatives: `SELECT … FOR UPDATE` then UPDATE (pessimistic, two round-trips), or a `version` column (optimistic, retry on conflict). The conditional UPDATE is the simplest correct choice here.

> *Interview:* "Checking stock in application code and then updating is a race (check-then-act). I made the check part of the UPDATE itself, so the database enforces it atomically."

## 5. Idempotency

An operation is **idempotent** if repeating it has the same effect as doing it once. Mobile networks time out, so clients retry.

* **Order creation:** the app generates an `Idempotency-Key` (UUID) per checkout attempt. `UNIQUE (customer_id, idempotency_key)` guarantees one order; a retry returns the original (HTTP 200 instead of 201).
* **Payment confirmation:** the payment row is locked (`FOR UPDATE`); if it is already `captured` with the same payment id, we return the current state without new side effects. A partial unique index allows only one captured payment per order.

> *Interview:* "Retries are safe because duplicate requests are detected by a unique key at the database level, not by hoping the client won't resend."

## 6. Payment signature verification (HMAC)

The client could lie about "payment succeeded". Razorpay therefore returns a **signature** = `HMAC_SHA256(key_secret, order_id + "|" + payment_id)`. Only Razorpay and our server know `key_secret`, so only they can produce it. The server recomputes it and compares with a **constant-time** comparison (`timingSafeEqual`) to avoid timing leaks.

The **simulated provider** uses exactly the same scheme with a server-held secret, so the verification path is identical — it is labelled as simulated in the API (`is_simulated: true`) and in the app.

> *Interview:* "The amount is set server-side when creating the provider order, and success is only accepted with a valid HMAC signature — the client never decides that a payment succeeded."

## 7. Reservation expiry with `FOR UPDATE SKIP LOCKED`

Stock reserved for unpaid orders is released after 15 minutes by a sweeper (`src/jobs/reservation-sweeper.ts`). It selects expired orders with `FOR UPDATE SKIP LOCKED`: rows currently locked (e.g. a payment being confirmed right now) are skipped instead of waited on, and two sweepers never process the same order. A payment that arrives after expiry is recorded and refunded, never silently re-reserving stock.

## 8. Database migrations

Numbered SQL files (`src/db/migrations/001_….sql`) applied in order, each in its own transaction, and recorded in `schema_migrations`. Every environment (laptop, CI, Supabase) gets an identical schema from the same files.

## 9. Order state machine

Allowed transitions and *who* may perform them live in one table (`src/modules/orders/state-machine.ts`). The UPDATE also includes `AND status = $expected`, so if two requests race (e.g. merchant double-taps "Reject"), only one succeeds — proven by a concurrency test where stock is restored exactly once.

## 10. Testing strategy

| Layer | Tool | What is real |
|---|---|---|
| Unit | vitest | pure functions (state machine, signatures, pricing) |
| Integration | vitest + supertest | Express app + real PostgreSQL; Firebase verification replaced by `TestTokenVerifier` |
| End-to-end smoke | `scripts/smoke-e2e.mjs` | everything: HTTP server, PostgreSQL, Firebase Auth Emulator tokens |

---

# Phase 2 — Flutter foundation

## 11. Feature-first architecture in Flutter

Each feature (`lib/features/auth`, `cart`, `orders`, …) has four layers:

| Layer | Contains | Depends on |
|---|---|---|
| `domain` | plain Dart models (`Product`, `Cart`, `OrderDetail`) with `fromJson` | nothing |
| `data` | repositories that call the API and return domain models | `ApiClient` |
| `application` | Riverpod notifiers/providers holding state | repositories |
| `presentation` | widgets/screens | providers |

Widgets never call Dio directly, so a screen can be tested by overriding one provider.

> *Interview:* "Why Riverpod over setState/Provider?" — "State lives outside the widget tree, is compile-time safe, can be overridden in tests, and async loading/error/data is modelled by `AsyncValue` instead of hand-rolled flags."

## 12. Authentication flow in the app

1. Firebase signs the user in (email/password or Google) and gives an **ID token** (a signed JWT, ~1 h lifetime).
2. The app calls `POST /auth/session` with it; the backend verifies it and returns the user **with their role from PostgreSQL**.
3. GoRouter's redirect (`core/routing/redirect.dart`, a pure function) sends customers to `/home` and merchants to `/merchant`. Because it is pure, it is unit-tested without widgets.

The client never decides its own role; changing it requires the server-side `npm run user:set-role` script.

## 13. Interceptors: token refresh and safe retries

- **AuthInterceptor** adds `Authorization: Bearer <idToken>`. On a `401` it force-refreshes the token and replays the request **once** (marked `authRetried` so it cannot loop). A test caught a bug where the replay re-attached the old token.
- **RetryInterceptor** retries timeouts/5xx with exponential backoff — but **only** for idempotent requests: GET/PUT/DELETE/HEAD, or a POST that carries an `Idempotency-Key`. Retrying a plain POST could create a duplicate order; with the key, the server returns the original order instead.

> *Interview:* "How do you make network retries safe on mobile?" — "Retry only idempotent operations; for creates, send a client-generated idempotency key that the server enforces with a unique constraint."

## 14. Talking to localhost from the Android emulator

The emulator is a separate virtual machine: `localhost` inside it is the emulator itself. `10.0.2.2` is the emulator's alias for the host machine, so the app uses `http://10.0.2.2:8080` (API) and `10.0.2.2:9099` (Auth emulator). Android blocks plain HTTP by default; debug builds allow it via a manifest placeholder, and release builds turn it off.

## 15. Optimistic UI with rollback (cart, wishlist, notifications)

Tapping **+** updates the cart on screen immediately (`Cart.withQuantity`), then sends `PUT /cart/items/:id`. The server reply replaces the local guess, because **the server's totals are the truth** (it re-reads prices from the database). If the request fails, the controller restores the previous state and shows the error. The wishlist heart and "mark as read" work the same way.

> *Interview:* "What is optimistic UI and what are its risks?" — "Show the expected result before the server confirms, so the app feels instant. The risk is showing something false, so keep the previous state, roll back on error, and let the server response overwrite the guess. Never apply it to money you charge: prices and totals always come from the server."

## 16. One idempotency key per checkout attempt

Checkout creates a UUID **once** when the screen opens and sends it as `Idempotency-Key` with `POST /orders`. If the network drops after the server created the order, the retry (automatic or the user tapping again) gets the **same** order back instead of a second order and a second stock reservation. The key is replaced only after a definitive error (e.g. out of stock), when the next tap really is a new attempt.

## 17. Live order tracking by polling

Order detail refetches every 15 s while the order is in progress and stops when it is delivered, cancelled or expired, or when the screen closes (`autoDispose` cancels the timer). Polling is simple and works without Firebase. Push notifications (FCM, Phase 5) will make updates instant; polling stays as the fallback.

A subtle bug found on the emulator: the Orders tab lives in a `StatefulShellRoute` branch, so it stays alive and **its list went stale** after checkout. Fix: invalidate the list provider whenever an order is created or a polled order changes status.

> *Interview:* "Polling vs WebSockets vs push?" — "Polling is cheapest to build and fine for a 15-second cadence on one screen. WebSockets suit high-frequency two-way updates but need connection management. Push (FCM) works when the app is in the background. Production apps often combine push to notify with a fetch to get the truth."

## 18. Testing models against real API responses

`mobile/test/fixtures/*.json` are real responses captured from the local API (seeded demo data). Model tests parse them, so if the backend renames a field, a Flutter test fails instead of the app crashing at runtime. This is a lightweight form of **contract testing**.
