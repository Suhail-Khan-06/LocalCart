import { pino } from 'pino';
import { createApp, createServices } from './app.js';
import { loadEnv } from './config/env.js';
import { createPool } from './db/pool.js';
import { runMigrations } from './db/migrate.js';
import type { AppDeps } from './deps.js';
import { startReservationSweeper } from './jobs/reservation-sweeper.js';
import { FirebaseTokenVerifier } from './providers/auth/firebase-verifier.js';
import { getFirebaseApp } from './providers/firebase.js';
import { RazorpayPaymentProvider } from './providers/payments/razorpay.js';
import { SimulatedPaymentProvider } from './providers/payments/simulated.js';
import type { PaymentProvider } from './providers/payments/types.js';
import { FcmPushProvider, LogPushProvider } from './providers/push/push.js';
import { LocalImageStorage } from './providers/storage/storage.js';
import path from 'node:path';

const env = loadEnv();
const logger = pino({
  level: env.LOG_LEVEL,
  transport: env.NODE_ENV === 'development' ? { target: 'pino-pretty', options: { singleLine: true } } : undefined,
});

const db = createPool(env.DATABASE_URL, env.DATABASE_SSL);
await runMigrations(db, (m) => logger.info(m));

const firebaseApp = getFirebaseApp(env);
const payments: PaymentProvider =
  env.PAYMENT_PROVIDER === 'razorpay'
    ? new RazorpayPaymentProvider(env.RAZORPAY_KEY_ID!, env.RAZORPAY_KEY_SECRET!)
    : new SimulatedPaymentProvider(env.SIMULATED_GATEWAY_SECRET);

const deps: AppDeps = {
  env,
  db,
  logger,
  tokenVerifier: new FirebaseTokenVerifier(firebaseApp),
  payments,
  push: env.PUSH_PROVIDER === 'fcm' ? new FcmPushProvider(firebaseApp) : new LogPushProvider(logger),
  storage: new LocalImageStorage(path.resolve(env.UPLOAD_DIR)),
};

const services = createServices(deps);
const app = createApp(deps, services);
const stopSweeper = startReservationSweeper(services.orders, logger);

const server = app.listen(env.PORT, () => {
  logger.info(
    {
      port: env.PORT,
      payments: payments.name,
      push: deps.push.name,
      auth: env.FIREBASE_AUTH_EMULATOR_HOST ? `emulator@${env.FIREBASE_AUTH_EMULATOR_HOST}` : env.FIREBASE_PROJECT_ID,
    },
    'LocalCart API listening',
  );
});
// Bound slow clients: abort requests that take too long to send or complete.
server.requestTimeout = 30_000;
server.headersTimeout = 15_000;

async function shutdown(signal: string) {
  logger.info({ signal }, 'shutting down');
  stopSweeper();
  server.close(async () => {
    await db.end();
    process.exit(0);
  });
  setTimeout(() => process.exit(1), 10_000).unref();
}
process.on('SIGINT', () => void shutdown('SIGINT'));
process.on('SIGTERM', () => void shutdown('SIGTERM'));
