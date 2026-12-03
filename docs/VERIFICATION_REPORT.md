# Final verification report

Date: 2026-12-03 · Machine: Windows 11, Flutter 3.50.1, Node 22.16.0, Android emulator (API 36, Pixel profile).
Every result below was observed in this environment. Nothing here was estimated.

## 1. Automated checks (actual results)

| Check | Command | Result |
|---|---|---|
| Backend lint | `npm run lint` | ✅ no errors |
| Backend types | `npm run typecheck` | ✅ no errors |
| Backend tests | `npm test` | ✅ **67 passed** / 67, 8 files, ~30 s (real PostgreSQL 17) |
| Backend build | `npm run build` | ✅ compiles to `dist/` |
| Flutter analysis | `flutter analyze` | ✅ no issues |
| Flutter tests | `flutter test` | ✅ **63 passed** / 63 |
| Release APK | `flutter build apk --release --android-project-arg=allowCleartext=true` | ✅ built, 58.9 MB (universal, 3 ABIs) |
| End-to-end smoke script | `node backend/scripts/smoke-e2e.mjs` | ✅ 30 checks passed (Phase 1 run) |
| CI workflow | GitHub Actions `CI` on `main` | ✅ passed (runs 47099434877, 47099846826: backend 47 s, mobile ~1 m 40 s) |
| Production boot | `NODE_ENV=production node dist/server.js` | ✅ after fixing missing migrations in the build (4ebb1eb) |
| Hosted API | `https://localcart-api-4wp7.onrender.com` | ✅ health, catalogue, photos, real Firebase sign-in, 403/401 checks, full simulated checkout |
| Hosted APK | `flutter build apk --release --dart-define-from-file=env/prod.json` | ✅ 58.7 MB; signed in and loaded live data on the emulator |

## 2. Feature status

Legend: **Done + tested**: automated tests and/or a manual run on the emulator ·
**Partial**: code exists but was not exercised end to end · **Not built**.

| Feature | Status | Evidence |
|---|---|---|
| Email/password sign-in, session, role routing | Done + tested | backend `auth.test.ts`; Flutter `redirect_test.dart`; emulator |
| Google sign-in | Partial | Code path only; needs a real Firebase project |
| Store discovery (distance, ETA, open state) | Done + tested | `catalog.test.ts`; emulator |
| Search, category filter, sort | Done + tested | `catalog.test.ts` (incl. a fixed search bug); emulator |
| Cart (single store, server totals, issues) | Done + tested | `cart.test.ts`; emulator |
| Wishlist | Done + tested | backend tests; emulator |
| Addresses with GPS / map pin | Done + tested | emulator with mocked GPS fix (`adb emu geo fix`) |
| Checkout: atomic reservation, idempotency | Done + tested | `checkout.test.ts` (parallel buyers, key replay); captured API replay |
| Simulated payment (success / decline / forged signature) | Done + tested | `payments.test.ts`; emulator; API capture (400 on forged signature) |
| Reservation expiry sweeper | Done + tested | backend tests |
| Order timeline, polling, delivery map, cancel | Done + tested | `order-status.test.ts`; emulator |
| In-app notifications | Done + tested | backend tests; emulator |
| Merchant dashboard + analytics | Done + tested | `merchant.test.ts`; emulator; release build |
| Merchant order processing (state machine) | Done + tested | `order-status.test.ts`; emulator (placed → delivered) |
| Catalogue, product create/edit, stock, photos | Done + tested | `merchant.test.ts`; emulator (create, restock, upload, remove, hide) |
| Store settings (open/closed, radius, prep time) | Done + tested | emulator |
| Tenant isolation (merchant ↔ merchant, customer ↔ customer) | Done + tested | backend tests |
| Razorpay test mode | Partial | Server provider + unit tests with mocked HTTP; no Razorpay account used; no app checkout SDK |
| FCM push | Partial | Server sender + `/devices` API; not verified; app has no `firebase_messaging` |
| Branded launcher icon | Done | Seen on the emulator home screen |
| Branded launch splash | Not built | Default white splash |
| Physical-device run | Done (manual) | Owner installed the release APK on their Android phone and reported it working against the live API |
| Hosting / public URL | Done + tested | Render (free) + Neon (free) + Firebase Spark; see DEPLOYMENT.md |
| GitHub repository / CI | Done + tested | github.com/Suhail-Khan-06/LocalCart (public); CI green |

## 3. Bugs found during verification (all fixed and committed)

| Bug | Found by | Commit |
|---|---|---|
| Search count query bound an unused parameter | backend test | 585d795 |
| 401 replay re-sent the stale token | Flutter test | (fixed before commit, Phase 2) |
| Duplicate Hero tags crashed navigation | emulator | 4bc7fc0 |
| Order list stale after checkout | emulator | d643d63 |
| Selected chips / switches unreadable | emulator | d810106, f5874f3 |
| Empty lists could not be pulled to refresh | emulator | 3273fee |
| Dialog controller disposed during close animation (crash) | emulator | 9170281 |
| Form errors stayed after the field was fixed | emulator | dae414e |
| Production build did not include SQL migrations (server crashed on start) | pre-deploy boot check | 4ebb1eb |

## 4. Security and constraint checks

- No secrets in git: `.env`, service-account JSON, keystores and `mobile/env/*.json` are ignored; only `*.example*` files are tracked.
- No paid service, billing account or card was used. External calls: OpenStreetMap tiles (with attribution and User-Agent) and Wikimedia Commons (seed photos, licences in ATTRIBUTION.md).
- Payments are labelled **SIMULATED** in the payment sheet, order detail and merchant view.
- Commits use the configured identity (`Suhail-Khan-06`), are not backdated, and history was never rewritten.
- Pushed to a public GitHub repository at the owner's request; history unchanged, nothing force-pushed.
- Hosted on free plans only; no payment method was added to Render, Neon or Firebase. The new Firebase project is separate from all existing projects.
