# LocalCart — Progress Log

Single source of truth for what is done, what is next, and why decisions were made. Updated at the end of every phase.

## Status

| Phase | Status |
|---|---|
| 0 — Environment audit & plan | ✅ done |
| 1 — Foundation & backend | ✅ done |
| 2 — Flutter foundation | ✅ done |
| 3 — Customer experience | ✅ done |
| 4 — Merchant experience | ⏳ in progress |
| 5 — Advanced integrations | ⬜ |
| 6 — Quality assurance | ⬜ |
| 7 — Portfolio preparation | ⬜ |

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

## Blockers / needs user

- None. Known cosmetic gap: default Flutter launch splash (to brand in Phase 6). Later (optional, free): a Firebase project for Google Sign-In + FCM on a real device; Razorpay test keys.

## Log

- 2026-12-03 — Phase 0: environment audit, architecture/schema/API plan (`docs/ARCHITECTURE.md`), repo initialised.
- 2026-12-03 — Phase 1: Express/TypeScript API, schema + migrations, seed data, Firebase token auth + roles, catalogue/cart/wishlist/addresses, orders with atomic reservation, simulated + Razorpay providers, merchant APIs, analytics. 67 vitest tests + 30-check E2E smoke test passing. Bug found by tests: search count query parameter (fixed in 585d795).
- 2026-12-03 — Phase 2: Flutter app scaffold, design system (tokens, theme, Inter font), Dio API client with token-refresh replay and idempotency-aware retries, Firebase Auth (emulator) with backend session exchange, role-based GoRouter shells. `flutter analyze` clean; 21 widget/unit tests passing. Verified on the Android emulator: Priya → customer shell, FreshMart → merchant shell, sign-out → sign-in. Bug found by tests: the 401 replay was re-attaching the stale token (fixed before commit).
