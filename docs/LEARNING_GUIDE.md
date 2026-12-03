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

Order detail refetches every 15 s while the order is in progress and stops when it is delivered, cancelled or expired, or when the screen closes (`autoDispose` cancels the timer). Polling is simple and works without Firebase. Push notifications (FCM) would make updates instant even in the background. The server side exists, but the app does not register for push yet, so polling is what ships.

A subtle bug found on the emulator: the Orders tab lives in a `StatefulShellRoute` branch, so it stays alive and **its list went stale** after checkout. Fix: invalidate the list provider whenever an order is created or a polled order changes status.

> *Interview:* "Polling vs WebSockets vs push?" — "Polling is cheapest to build and fine for a 15-second cadence on one screen. WebSockets suit high-frequency two-way updates but need connection management. Push (FCM) works when the app is in the background. Production apps often combine push to notify with a fetch to get the truth."

## 18. Testing models against real API responses

`mobile/test/fixtures/*.json` are real responses captured from the local API (seeded demo data). Model tests parse them, so if the backend renames a field, a Flutter test fails instead of the app crashing at runtime. This is a lightweight form of **contract testing**.

# Phase 4 — Merchant console

## 19. One app, two shells

The merchant console is not a second app. After sign-in, GoRouter's `redirect` reads the role the **backend** returned and sends the user to `/merchant/...` or to the customer routes. Each role has its own `StatefulShellRoute` (its own bottom bar and its own navigation stacks). A customer typing a merchant URL is redirected away, and the API answers `403` anyway: the UI check is for convenience, the server check is for security.

## 20. Stock edits that cannot clash with checkout

The product form does **not** contain the stock field. Stock changes go through `POST /merchant/products/:id/stock` with `mode: set` or `mode: delta`, which the server applies in one SQL statement (`stock_quantity = stock_quantity + $d WHERE stock_quantity + $d >= 0`). If the merchant typed "40" into a form while two customers were checking out, a plain "save the whole product" would overwrite their reservations. A dedicated, atomic endpoint avoids that lost update.

> *Interview:* "What is a lost update?" — "Two writers read the same value, each computes a new value, and the second write silently erases the first. Fix it with an atomic relative update, a row lock (`SELECT … FOR UPDATE`) or optimistic concurrency (a version column checked in the `WHERE`)."

## 21. Who owns a dialog's TextEditingController

Bug found on the emulator: saving the store's prep time crashed with "A TextEditingController was used after being disposed". The code created a controller, awaited `showDialog`, then disposed it. But `showDialog` returns when the route **starts** closing; the exit animation still rebuilds the `TextField` for about 150 ms. Fix: `TextInputDialog`, a `StatefulWidget` that creates the controller in its `State` and disposes it in `dispose()`, which runs only after the route is gone. A widget test pumps the whole close animation to lock this in.

## 22. Form errors that clear as you fix them

`Form` validates only when you call `validate()` by default, so after a failed submit the red error stayed even after the user fixed the field. Switching `autovalidateMode` to `onUserInteraction` **after the first submit** gives the best of both worlds: no errors shouted at an untouched form, and errors that clear as soon as the input is valid.

## 23. Pull-to-refresh on an empty list

`RefreshIndicator` only works when its child scrolls. An empty state (`Center(child: …)`) doesn't, so a merchant with no orders could never pull to see a new one. `ScrollableEmpty` wraps the empty state in a `SingleChildScrollView` with `AlwaysScrollableScrollPhysics` and a minimum height equal to the viewport, so it can be pulled while staying centred.

## 24. Widget states and chip label colours

Material's `RawChip` resolves `WidgetState`s (selected, disabled) for the label **colour** only when that colour is a `WidgetStateColor`; a `WidgetStateTextStyle` was ignored and left the colour null, so the text disappeared on some chips. Lesson: when a theme property "doesn't work", check which property the widget actually resolves against states.

# Phase 5 — Location and maps

## 25. GPS without Google Play prompts

`geolocator` uses Google's Fused Location Provider by default. On devices where "Google Location Accuracy" is off, Play services shows a dialog, and if the user declines, the request fails with no useful error. `AndroidSettings(forceLocationManager: true)` uses Android's own `LocationManager` (plain GPS/network), which needs no Play services. The service also handles every unhappy path explicitly: location off, permission denied, denied forever (offer "Open settings"), and timeout (fall back to the last known position). Permission is requested only when the user taps "Use my location", never on app start.

## 26. Free maps: OpenStreetMap tiles responsibly

`flutter_map` draws OpenStreetMap raster tiles, with no API key and no billing. OSM's public tile server is a donated service with a usage policy, so the app sends a proper User-Agent (`userAgentPackageName`) and shows "© OpenStreetMap contributors" on every map, and the tile URL is a build-time setting (`MAP_TILE_URL`) so heavy use can move to another provider. Distances are **straight-line** (geodesic, via latlong2's `Distance`) and the UI says so. Road routing would need a routing service, which is out of scope.

> *Interview:* "Why not Google Maps?" — "The Maps SDK needs a billing-enabled Cloud project. For pinning an address and showing store → home, OSM tiles plus GPS are enough, cost nothing, and I kept the tile source configurable."

# Phase 6 — Release build

## 27. Release vs debug on Android

The release build is AOT-compiled and tree-shaken (the Material icon font shrank from 1.6 MB to 13 KB). It is signed with the debug key because it is only sideloaded; a Play Store build would use an upload key kept outside git. Cleartext HTTP is off in release (`usesCleartextTraffic=false`) unless built with `-P allowCleartext=true` for a LAN demo. The launcher icon is an adaptive icon (separate foreground and background layers plus a monochrome layer for Android 13 themed icons) generated from an SVG by `mobile/tool/generate_launcher_icons.mjs`.
