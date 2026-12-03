# Interview guide

How to present LocalCart honestly and answer follow-ups. Every claim here matches the code and
[VERIFICATION_REPORT.md](VERIFICATION_REPORT.md). Deeper explanations of each concept are in [LEARNING_GUIDE.md](LEARNING_GUIDE.md).

## Resume entry

**LocalCart: Hyperlocal Grocery Marketplace** · Flutter, Riverpod, Node.js, Express, TypeScript, PostgreSQL, Firebase Auth

- Built a full-stack marketplace with one Flutter app serving customer and merchant roles: store discovery, cart, checkout,
  live order tracking, and a merchant console for orders, catalogue, inventory and sales analytics.
- Designed a REST API (Express 5, TypeScript, raw SQL on PostgreSQL) with transactional stock reservation that prevents
  overselling under concurrent checkouts, idempotent order creation, and HMAC-verified payment confirmation (simulated gateway).
- Enforced an order state machine server-side with compare-and-set updates and an audit trail; role-based authorization
  from the database on top of Firebase ID-token authentication.
- Added GPS address pinning and store-to-home delivery maps with OpenStreetMap at zero API cost.
- Wrote 67 backend integration tests against real PostgreSQL (including concurrency and idempotency cases) and 63
  Flutter tests that parse captured API responses as contract checks.

Shorter, one line: *Full-stack hyperlocal grocery app (Flutter + Node/Express + PostgreSQL) with role-based customer/merchant
flows, oversell-safe inventory, idempotent checkout and server-verified (simulated) payments; 130 automated tests.*

Do **not** claim: real payments, Razorpay integration, push notifications, Google Maps or real users. You **can** say it is
deployed on free tiers (Render + Neon + Firebase) with a downloadable demo APK, and that CI runs on every push.

## 60-second pitch

"LocalCart is a quick-commerce style app for neighbourhood stores. One Flutter app shows a customer shell or a merchant
shell based on the role the backend returns. Customers find nearby stores, fill a single-store cart, pin their address
on a map and check out. The server reserves stock in a transaction so two people can't buy the last item, and the order
is only marked paid after the server checks a signed payment result. Merchants get a dashboard, accept and move orders
through a state machine, and manage products and stock. It's TypeScript and raw SQL on PostgreSQL, with integration tests
against a real database. Everything runs locally for free: embedded Postgres, the Firebase Auth emulator and a clearly
labelled simulated payment gateway."

## Walk-through order for a demo (5 minutes)

1. Sign in as Priya (customer) → home: nearby store, distance, ETA.
2. Product → add → cart (server totals, free-delivery nudge) → checkout → **simulated** pay sheet → order timeline + map.
3. Sign in as FreshMart (merchant) → dashboard shows the new order → accept → pack → deliver → timeline updates for the customer.
4. Catalogue → restock an out-of-stock item → edit a product and add a photo.
5. Show one backend test: the concurrent checkout test where only one buyer gets the last unit.

## Likely questions and honest answers

**How do you prevent overselling?**
Inside one transaction, each cart line runs `UPDATE products SET stock_quantity = stock_quantity - $q WHERE id = $id AND stock_quantity >= $q`.
PostgreSQL locks the row; the second concurrent buyer re-evaluates the `WHERE` after the first commits, matches zero rows,
and the whole order rolls back with `409 INSUFFICIENT_STOCK`. Rows are updated in id order to avoid deadlocks. A
`CHECK (stock_quantity >= 0)` is the last safety net. A test fires parallel checkouts at the last unit.

**What if the customer never pays?**
The order sits in `pending_payment` with `payment_expires_at = now() + 15 min`. A sweeper every 60 s picks expired orders
with `FOR UPDATE SKIP LOCKED` (so two API instances wouldn't process the same row), marks them `expired` and restores stock
in the same transaction.

**What is idempotency here?**
The app generates one UUID per checkout attempt and sends it as `Idempotency-Key`. There's a unique index on
`(customer_id, idempotency_key)`; a retry after a timeout returns the original order with `replayed: true` instead of
creating a second one.

**Can a user fake a successful payment?**
No. The gateway returns `order_id`, `payment_id` and an HMAC-SHA256 signature made with a secret only the server knows. The server
recomputes and compares in constant time before marking the order paid. It's the same scheme Razorpay uses. In this
project the gateway is **simulated** on my own server; the Razorpay provider class exists and is unit-tested with mocked
HTTP, but I haven't run it against Razorpay.

**Why raw SQL instead of an ORM?**
The interesting parts of this domain are transactions, conditional updates and locks. In SQL they're explicit and
reviewable. The trade-off is hand-written mapping and no generated types; zod validates inputs at the edge.

**Authentication vs authorization?**
Firebase proves *who* you are (the API verifies the ID token's signature). *What you may do* comes from `users.role` in my
database, and every merchant query is scoped by the merchant's own store id, so a merchant can't read another store's orders. Tests cover
cross-tenant access returning 403/404.

**How is state managed in Flutter?**
Riverpod 3 notifiers per feature, with repositories wrapping a Dio client. Cart and wishlist update optimistically and
roll back on error, but totals always come from the server. GoRouter redirects are a pure function of auth state and are unit-tested.

**A bug you found and fixed?**
Saving a dialog crashed with "TextEditingController used after being disposed". `showDialog` returns when the route
starts closing, but the exit animation still rebuilds the TextField. I moved the controller into the dialog's own
`State` so it's disposed only after the route is gone, and added a widget test that pumps the full close animation.

**Why polling instead of WebSockets or push for order tracking?**
Fifteen-second polling on one screen is cheap and needs no extra infrastructure. Push (FCM) is the right next step for
background updates. The server-side sender exists, but the app doesn't register for push yet, so I describe it as future work.

**What would you change for production?**
Real payment provider with webhooks (not only client-reported results), FCM push, object storage for photos (the free
host disk is ephemeral), rate limiting per user, background job queue instead of an in-process sweeper, observability
(metrics + traces), and an upload key for Play Store signing.

**How did you test?**
Backend: vitest + supertest against a real PostgreSQL database that is recreated per run. That covers auth, tenant isolation, cart rules,
concurrent stock reservation, payment idempotency and the order state machine. Flutter: unit tests for models
(parsing JSON captured from the real API), validators and routing, plus widget tests. Then manual end-to-end runs on an
Android emulator, which found several UI bugs that are now fixed and committed.

## Known limitations (say them before you're asked)

- Payments are simulated; no real gateway was exercised.
- No push notifications on the device; tracking is polling.
- Hosted on free tiers: the API sleeps when idle (about 1 minute cold start) and uploaded photos don't survive restarts.
- Device testing: Android emulator plus a manual check on my own phone; no device matrix or automated UI tests.
- Distances are straight-line, not road routes.
- Merchant onboarding is by seed/CLI, not self-service.
