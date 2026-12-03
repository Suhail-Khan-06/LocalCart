<p align="center"><img src="docs/images/app-icon.png" width="96" alt="LocalCart icon"></p>

# LocalCart

A hyperlocal grocery marketplace: customers order from stores near them, and store owners run their catalogue and orders
from the same Flutter app. Backed by a Node.js/Express REST API and PostgreSQL.

**Flutter 3.50 · Riverpod 3 · GoRouter · Dio · Node 22 · Express 5 · TypeScript · PostgreSQL 17 · Firebase Auth · OpenStreetMap**

[![CI](https://github.com/Suhail-Khan-06/LocalCart/actions/workflows/ci.yml/badge.svg)](https://github.com/Suhail-Khan-06/LocalCart/actions/workflows/ci.yml)

## Try it

- **Android APK:** download `localcart-demo.apk` from the [latest release](https://github.com/Suhail-Khan-06/LocalCart/releases/latest) and sideload it.
  Tap a demo account on the sign-in screen (password `Demo@1234`).
- **Live API:** [`https://localcart-api-4wp7.onrender.com/health`](https://localcart-api-4wp7.onrender.com/health), hosted on free tiers
  (Render + Neon PostgreSQL + Firebase Auth). The free server sleeps when idle, so **the first request can take about a minute**.

> Payments are **simulated**: no money moves, and the app says so on every payment screen. The demo accounts are shared,
> so data you see may have been changed by other visitors. Everything also runs fully on a laptop at ₹0 (see below).

## Screenshots

All captured from the app running on an Android emulator against the local API.

| Customer home | Product | Cart | Simulated payment |
|---|---|---|---|
| ![](docs/screenshots/customer-home.jpg) | ![](docs/screenshots/product-detail.jpg) | ![](docs/screenshots/cart.jpg) | ![](docs/screenshots/simulated-payment.jpg) |

| Order tracking | Delivery map | Address pin (GPS) | Notifications |
|---|---|---|---|
| ![](docs/screenshots/order-tracking.jpg) | ![](docs/screenshots/order-map.jpg) | ![](docs/screenshots/address-map-picker.jpg) | ![](docs/screenshots/notifications.jpg) |

| Merchant dashboard | Merchant order | Catalogue & stock | Product editor |
|---|---|---|---|
| ![](docs/screenshots/merchant-dashboard.jpg) | ![](docs/screenshots/merchant-order.jpg) | ![](docs/screenshots/merchant-catalogue.jpg) | ![](docs/screenshots/merchant-product-form.jpg) |

## Features

**Customer:** email/password sign-in · nearby stores with distance and ETA · search, category filters and sort · product pages ·
single-store cart with server-computed totals and a free-delivery threshold · wishlist · saved addresses pinned on an
OpenStreetMap map (GPS or drag) · checkout with stock reservation · simulated payment (success and decline) ·
order timeline with live status (15 s polling), delivery map and cancellation · in-app notifications.

**Merchant:** dashboard (today's revenue and orders, open-order pipeline, 7/14/30-day revenue chart, low-stock list) · store open/closed toggle and
settings · order queue with accept → pack → out for delivery → deliver, and reject/cancel with a reason ·
catalogue search and stock filters · product create/edit with validation · photo upload (type checked by magic bytes) ·
quick restock sheet.

**Engineering highlights**

* **No overselling:** stock is reserved with one conditional `UPDATE … WHERE stock_quantity >= $q` per item inside a
  transaction; a sweeper releases reservations of unpaid orders after 15 minutes (`FOR UPDATE SKIP LOCKED`).
* **Idempotent checkout:** `POST /orders` requires an `Idempotency-Key`; a retried request returns the same order.
* **Payments are verified on the server:** the gateway result carries an HMAC-SHA256 signature (same scheme as Razorpay)
  that the API checks before marking an order paid; duplicate confirmations are no-ops.
* **Order state machine** in one table, enforced with `UPDATE … WHERE status = $expected`, so concurrent transitions can't both win. Every change is written to a status-history table.
* **Roles live in PostgreSQL**, not in the token: no client path can promote itself to merchant.
* **Contract tests:** Flutter model tests parse JSON captured from the real API.

More in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (diagrams, schema, flows) and [docs/API.md](docs/API.md) (endpoints with real examples).

## Project status

| | State |
|---|---|
| Backend API, schema, migrations, seed data | ✅ done; 67 integration/unit tests against real PostgreSQL |
| Flutter customer app | ✅ done; tested by hand on the emulator |
| Flutter merchant console | ✅ done; tested by hand on the emulator |
| Location: GPS, OSM map picker, delivery map | ✅ done; tested on the emulator with a mocked GPS fix |
| Release APK | ✅ built against the hosted API; signs in and loads live data on the emulator |
| Automated checks | ✅ `flutter analyze` clean, 63 Flutter tests, ESLint + `tsc` clean |
| CI (GitHub Actions) | ✅ passing (backend against a PostgreSQL service container; Flutter analyze and tests) |
| Hosting | ✅ API on Render (free), PostgreSQL on Neon (free), Firebase Auth (Spark); live checkout tested with real sign-ins |
| Razorpay test mode | ⚠️ server provider written and unit-tested with mocked HTTP; **not** run against Razorpay; the app has no Razorpay checkout yet |
| Push notifications (FCM) | ⚠️ server sender + device-token API written, **not** verified; the app doesn't register for push. In-app notifications work. |
| Google sign-in | ⚠️ code path exists; not enabled or tested in the hosted Firebase project |
| Physical phone | ✅ release APK installed from GitHub Releases and used against the live API on the owner's Android phone (manual check, no device logs) |

## Run it locally (Windows / macOS / Linux)

Requirements: Node 22+, Flutter 3.50+, Android Studio with an emulator, and Java 21 (for the Firebase emulator).
`firebase-tools` is run through `npx`, so no global install is needed.

```bash
# 1) Backend dependencies and config
cd backend
npm ci
cp .env.example .env            # defaults work as-is for local development

# 2) Database (terminal A; keep it running): PostgreSQL 17 on port 5433, no install needed
npm run db:start

# 3) Auth emulator (terminal B, from the repo root; keep it running)
npx firebase-tools emulators:start --only auth --project demo-localcart

# 4) Schema, demo data, demo logins (terminal C, in backend/)
npm run db:migrate
npm run db:seed
npm run auth:seed               # the emulator is in-memory: repeat after every emulator restart

# 5) API (terminal C)
npm run dev                     # http://localhost:8080/health

# 6) App (terminal D)
cd mobile
flutter pub get
flutter run                     # Android emulator reaches the laptop at 10.0.2.2 automatically
```

Demo logins (password `Demo@1234`; the sign-in screen also has one-tap demo chips):

| Role | Email |
|---|---|
| Customer | `priya@localcart.dev`, `arjun@localcart.dev` |
| Merchant | `freshmart@localcart.dev`, `dailybake@localcart.dev`, `greenbasket@localcart.dev` |

Tests:

```bash
cd backend && npm run lint && npm run typecheck && npm test    # uses the DB on 5433, or starts a throwaway one
cd mobile  && flutter analyze && flutter test
```

Release APK (for the emulator against the local HTTP API):
`flutter build apk --release --android-project-arg=allowCleartext=true`

## Repository layout

```
backend/   Express + TypeScript API: modules/ (catalog, cart, orders, merchant, …), providers/ (payments, push, storage, auth),
           db/migrations/*.sql, tests/ (vitest + supertest on real PostgreSQL)
mobile/    Flutter app: lib/core (config, network, theme, widgets) + lib/features/<feature>/{data,domain,application,presentation}
docs/      ARCHITECTURE · API · DEPLOYMENT · PROGRESS · LEARNING_GUIDE · INTERVIEW_GUIDE · ATTRIBUTION
```

## Credits

Product photos are from Wikimedia Commons under free licences; see [docs/ATTRIBUTION.md](docs/ATTRIBUTION.md).
Map data © OpenStreetMap contributors. The Inter font is under the SIL Open Font License. The app icon was drawn for this project.

## License

MIT
