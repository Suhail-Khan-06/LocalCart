import { readFileSync } from 'node:fs';
import { cert, getApps, initializeApp, type App } from 'firebase-admin/app';
import type { Env } from '../config/env.js';

/** Initialises (once) the Firebase Admin app from env configuration. */
export function getFirebaseApp(env: Env): App {
  const existing = getApps()[0];
  if (existing) return existing;

  if (env.FIREBASE_AUTH_EMULATOR_HOST) {
    // The Admin SDK reads this variable directly.
    process.env.FIREBASE_AUTH_EMULATOR_HOST = env.FIREBASE_AUTH_EMULATOR_HOST;
  }

  let serviceAccount: Record<string, string> | undefined;
  if (env.FIREBASE_SERVICE_ACCOUNT_BASE64) {
    serviceAccount = JSON.parse(Buffer.from(env.FIREBASE_SERVICE_ACCOUNT_BASE64, 'base64').toString('utf8'));
  } else if (env.FIREBASE_SERVICE_ACCOUNT_PATH) {
    serviceAccount = JSON.parse(readFileSync(env.FIREBASE_SERVICE_ACCOUNT_PATH, 'utf8'));
  }

  return initializeApp({
    projectId: env.FIREBASE_PROJECT_ID,
    ...(serviceAccount ? { credential: cert(serviceAccount) } : {}),
  });
}
