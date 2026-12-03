# Deployment guide

> **Status: LocalCart is not deployed.** There is no public URL. Everything has been built and tested locally
> (Windows 11, Android emulator). The steps below are the intended, ₹0 path. They have **not** been executed yet,
> so treat them as a checklist, not a record.

## 1. What runs where

| Piece | Local (verified) | Hosted (optional, free tiers) |
|---|---|---|
| API | `npm run dev` on port 8080 | Any Node 22 host. Render's free web service is used as the example. |
| PostgreSQL | `embedded-postgres` on 5433 (`npm run db:start`) | Any PostgreSQL 14+ reachable by URL (e.g. Neon free plan) |
| Auth | Firebase Auth Emulator, project `demo-localcart` | A **new** Firebase project on the free Spark plan (never reuse another app's project) |
| Payments | Simulated gateway (labelled, no money) | Same. Razorpay test mode is optional and not wired into the app's checkout UI. |
| Product photos | Seed photos in `backend/public`, uploads in `backend/uploads` | Seed photos ship with the code. **Uploads are lost on restart** on free hosts with ephemeral disks. |

## 2. Demo on a physical Android phone (no cloud)

1. Put the laptop and phone on the same Wi-Fi network and find the laptop's LAN IP (`ipconfig` → IPv4, e.g. `192.168.1.20`).
2. Allow inbound TCP 8080 and 9099 in Windows Firewall for private networks.
3. Start the stack as in the README. In `firebase.json` the Auth emulator must listen on `0.0.0.0` for the phone to reach it.
4. Build and install:
   ```bash
   cd mobile
   flutter build apk --release --dart-define=DEV_HOST=192.168.1.20 --android-project-arg=allowCleartext=true
   adb install -r build/app/outputs/flutter-apk/app-release.apk
   ```
   `allowCleartext` is needed only because the LAN API is plain HTTP. A normal release build allows HTTPS only.

*Not yet verified on a physical phone; verified on the Android emulator (which uses `10.0.2.2`).*

## 3. Hosted deployment (optional)

Free-tier facts below were checked on **2026-12-03**. Providers change them, so re-check the linked pages before signing up.
Do not add a payment method. Stop if any step asks for one.

### 3.1 Database: Neon (or any PostgreSQL)

* Neon's free plan needs no credit card and does not bill overage: compute is suspended when a limit is hit.
  Storage per project is listed as 0.5 GB on some Neon pages and 1 GB on others, which is plenty for this app.
  Compute scales to zero when idle, so the first query after a pause is slower. ([pricing](https://neon.com/pricing),
  [free plan limits](https://neon.com/faqs/free-plan-limits-and-quotas))

Steps:
1. Create a project and copy the **pooled** connection string.
2. From your laptop (not the host), create the schema and demo data:
   ```bash
   cd backend
   DATABASE_URL="postgres://…neon.tech/neondb?sslmode=require" DATABASE_SSL=true npm run db:migrate
   DATABASE_URL="…" DATABASE_SSL=true npm run db:seed      # optional demo catalogue
   ```

### 3.2 Auth: a new Firebase project (Spark plan)

1. In the [Firebase console](https://console.firebase.google.com/), create a project named e.g. `localcart-demo`. Keep the Spark (free) plan and do not enable billing.
2. Authentication → Sign-in method → enable **Email/Password** (and Google if wanted).
3. Project settings → add an **Android app** with package `dev.localcart.localcart`. Note the `apiKey`, `appId`,
   `projectId` and `messagingSenderId`. These are client identifiers, not secrets, but they are still kept out of git.
4. The API only needs `FIREBASE_PROJECT_ID`: the Admin SDK verifies ID tokens against Google's public keys.
   A service account is needed only for FCM, which is not finished (see README).
5. Demo users: sign up in the app, then make one a merchant from your laptop:
   `DATABASE_URL=… npm run user:set-role -- <email> merchant`. A merchant also needs a row in `merchants`
   (store profile). The seed creates stores for the seeded merchant accounts only, so for a new account,
   insert a store row with SQL or point a seeded store's `owner_user_id` at the new user.

### 3.3 API: Render free web service (example)

* Render free web services spin down after 15 minutes without traffic; the next request waits about a minute.
  They get 750 free instance hours a month, and the **filesystem is ephemeral** (uploaded photos disappear on restart).
  Render's free-tier pages say no card is needed, but some reports disagree; stop if signup asks for a card.
  ([Render free docs](https://render.com/docs/free))

Settings:

| Field | Value |
|---|---|
| Root directory | `backend` |
| Build command | `npm ci && npm run build` |
| Start command | `npm start` |
| Health check path | `/health` |

Environment variables. Set these in the dashboard; never commit them:

```
NODE_ENV=production
DATABASE_URL=<Neon pooled URL>
DATABASE_SSL=true
CORS_ORIGINS=*
FIREBASE_PROJECT_ID=<your new project id>
PAYMENT_PROVIDER=simulated
SIMULATED_GATEWAY_SECRET=<long random string>
PUSH_PROVIDER=log
```

Leave `FIREBASE_AUTH_EMULATOR_HOST` **unset** in production. Check with `curl https://<service>.onrender.com/health`.

### 3.4 App build against the hosted API

```bash
cd mobile
cp env/prod.example.json env/prod.json      # git-ignored; fill in the values from 3.2 and 3.3
flutter build apk --release --dart-define-from-file=env/prod.json
```

The APK is signed with the debug key (fine for sideloading and portfolio demos; the Play Store is out of scope).
Attach it to a GitHub Release rather than committing it.

## 4. Known limits of the free setup

* A cold start (sleeping API + suspended database) can take about a minute on the first request.
* Merchant photo uploads are not durable on an ephemeral disk. A persistent store would need a new `ImageStorage` implementation.
* Order tracking uses 15-second polling, so no push service is required.
* OpenStreetMap's public tile server is for light use only and needs attribution (shown on every map). For real traffic,
  point `--dart-define=MAP_TILE_URL=` at another tile provider.
