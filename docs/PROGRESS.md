# LocalCart — Progress Log

Single source of truth for what is done, what is next, and why decisions were made. Updated at the end of every phase.

## Status

| Phase | Status |
|---|---|
| 0 — Environment audit & plan | ✅ done |
| 1 — Foundation & backend | ✅ done |
| 2 — Flutter foundation | ✅ done |
| 3 — Customer experience | ✅ done |
| 4 — Merchant experience | ✅ done |
| 5 — Advanced integrations | 🟡 location/maps done; FCM client + Razorpay checkout not built (see blockers) |
| 6 — Quality assurance | ✅ done (CI green on GitHub Actions) |
| 7 — Portfolio preparation | ✅ done: published on GitHub and deployed on free tiers |

## Environment (audited 2026-12-03)

| Tool | Version / state |
|---|---|
| Windows 11 | 10.0.26300 |
| Flutter / Dart | 3.50.1 stable / 3.14.0 — `flutter doctor` clean |
| Android SDK | 36.0.0, emulator 35.4.9, JDK 21 (Android Studio JBR) |
| Android AVDs | `CAT_OS_Emulator` (left untouched); LocalCart gets its own AVD |
| Node / npm | 22.16.0 / 11.4.1 |
| Git | 2.49 |
| PostgreSQL | not installed (stale data dir from an old uninstall, untouched) → use `embedded-postgres` 17.12 (verified working) |
| Firebase CLI | firebase-tools 14.4 installed globally but not on PATH |
| Docker | not installed (not needed) |

## Decisions

| Date | Decision | Reason |
|---|---|---|
| 2026-12-03 | Project-local PostgreSQL via `embedded-postgres` | No admin rights / Windows service needed; real PostgreSQL 17 binaries. |
| 2026-12-03 | TypeScript 6.0 (not 7.0) | `typescript-eslint` 8.74 supports `<6.1`. |
| 2026-12-03 | Plain SQL migrations + `pg` | Explicit transactions/locks; easy to explain. |
| 2026-12-03 | Roles stored in DB, not Firebase custom claims | Server-only writes, instant effect, no client path to escalate. |
| 2026-12-03 | Firebase Auth Emulator with `demo-localcart` project for local dev | Zero cloud setup; Admin SDK verifies emulator tokens. |
| 2026-12-03 | Simulated payment provider as default; Razorpay test mode optional | Razorpay keys need an account; simulated path is labelled everywhere. |
| 2026-12-03 | Single-store cart | Each order maps to one merchant → simple isolation & fulfilment. |
| 2026-12-03 | Flutter 3.50 `package:material_ui` (not `flutter/material.dart`) | Material moved out of the framework in 3.50; the old import is deprecated. |
| 2026-12-03 | Riverpod 3 + GoRouter, feature-first folders (data / domain / application / presentation) | Testable state without BuildContext; routing redirect is a pure, unit-tested function. |
| 2026-12-03 | Google sign-in via `FirebaseAuth.signInWithProvider` (no `google_sign_in` package) | Works against the Auth emulator and needs no extra OAuth client setup for local dev. |
| 2026-12-03 | Optimistic cart/wishlist updates; server totals always replace the local guess | Instant feel without ever trusting client-side prices. |
| 2026-12-03 | Order tracking by 15 s polling (FCM later) | Works with no Firebase project; push becomes an enhancement, not a dependency. |
| 2026-12-03 | Model tests parse JSON captured from the real local API | Catches app/backend contract drift. |
| 2026-12-03 | Product photos from Wikimedia Commons (free licences only), pinned in a manifest with generated attribution | ₹0 budget, legally reusable, reproducible. |
| 2026-12-03 | Release APK disallows cleartext HTTP unless built with `-P allowCleartext=true` | Debug talks to the laptop over HTTP; release should only use HTTPS. |
| 2026-12-03 | OpenStreetMap tiles via `flutter_map`, tile URL configurable | No API key or billing; attribution shown; can move off the public tile server. |
| 2026-12-03 | Geolocator forced onto Android `LocationManager` | Fused provider prompted for Google Location Accuracy and failed silently when declined. |
| 2026-12-03 | Stock edited only through an atomic stock endpoint, not the product form | Prevents a form save from overwriting concurrent checkout reservations. |
| 2026-12-03 | FCM client and Razorpay checkout left unbuilt | Both need third-party accounts; the core app must run with none. Server sides exist and are labelled as unverified. |

## Blockers / needs user

- **FCM push (optional, free)**: the hosted Firebase project now exists; still needs `firebase_messaging` in the app and a service account on the server (kept outside git). Not started on the app side.
- **Razorpay test mode (optional, free)**: needs a Razorpay account and test keys, then the checkout SDK in the app. Server side is written and unit-tested only.
- Physical phone: owner reports the release APK works on their Android phone (manual check).
- Cosmetic: the Android launch splash is the default white screen (the launcher icon is branded).

## Log

- 2026-12-03 — Phase 0: environment audit, architecture/schema/API plan (`docs/ARCHITECTURE.md`), repo initialised.
- 2026-12-03 — Phase 1: Express/TypeScript API, schema + migrations, seed data, Firebase token auth + roles, catalogue/cart/wishlist/addresses, orders with atomic reservation, simulated + Razorpay providers, merchant APIs, analytics. 67 vitest tests + 30-check E2E smoke test passing. Bug found by tests: search count query parameter (fixed in 585d795).
- 2026-12-03 — Phase 2: Flutter app scaffold, design system (tokens, theme, Inter font), Dio API client with token-refresh replay and idempotency-aware retries, Firebase Auth (emulator) with backend session exchange, role-based GoRouter shells. `flutter analyze` clean; 21 widget/unit tests passing. Verified on the Android emulator: Priya → customer shell, FreshMart → merchant shell, sign-out → sign-in. Bug found by tests: the 401 replay was re-attaching the stale token (fixed before commit).
- 2026-12-03 — Phase 3: customer app: store discovery, search/filters, product detail, single-store cart, wishlist, addresses, checkout with simulated payment sheet, order timeline with polling, in-app notifications, licensed product photos. Model tests against captured API fixtures. Bugs found on the emulator and fixed: duplicate Hero tags (4bc7fc0), stale order list after checkout (d643d63), unreadable chips/switches (d810106).
- 2026-12-03 — Phase 4: merchant console: dashboard with KPIs and revenue chart, order queue with state-machine actions and reject reasons, catalogue with stock filters and quick restock, product create/edit with validation and photo upload, store settings (16496dd). Emulator testing found and fixed: empty lists not pull-to-refreshable (3273fee), invisible chip labels (f5874f3), dialog controller disposed during close animation (9170281), stale form errors (dae414e).
- 2026-12-03 — Phase 5 (partial): GPS address pinning with OpenStreetMap picker and store→home delivery map (ac53ccc). LocationManager instead of the fused provider to avoid the Play services accuracy prompt. FCM client and Razorpay checkout deliberately not built (need accounts).
- 2026-12-03 — Phase 6: backend lint/typecheck clean, 67/67 tests; `flutter analyze` clean, 63/63 tests; release APK (58.9 MB, universal) built and smoke-tested on the emulator (customer checkout end-to-end, merchant dashboard). Branded adaptive launcher icon (1447c10).
- 2026-12-03 — Phase 7: README with real screenshots, API reference with captured examples, deployment guide (free tiers checked 2026-12-03), interview guide + resume text, GitHub Actions CI, verification report. Corrected architecture doc claims that were never built (Supabase storage, Google Maps links).
- 2026-12-03 — Published and deployed (owner-approved): public repo github.com/Suhail-Khan-06/LocalCart, CI green on GitHub Actions. API on Render free (`render.yaml`), PostgreSQL on Neon free (Singapore), new Firebase project `localcart-demo-835b` (Spark). Pre-deploy boot check caught missing SQL migrations in `dist/` (4ebb1eb). Live API and hosted APK verified with real sign-ins and a full simulated checkout. Demo APK published as a GitHub release.
