/**
 * Creates the demo accounts in Firebase Authentication with fixed UIDs that
 * match the database seed (src/db/seed/data.ts).
 *
 * - With FIREBASE_AUTH_EMULATOR_HOST set: targets the local Auth Emulator (default).
 * - Otherwise: targets the real project in FIREBASE_PROJECT_ID (needs a service account).
 *
 *   npm run auth:seed
 */
import { getAuth } from 'firebase-admin/auth';
import { loadEnv } from '../src/config/env.js';
import { getFirebaseApp } from '../src/providers/firebase.js';
import { DEMO_PASSWORD, USERS } from '../src/db/seed/data.js';

const env = loadEnv();
const auth = getAuth(getFirebaseApp(env));
const target = env.FIREBASE_AUTH_EMULATOR_HOST ? `Auth Emulator (${env.FIREBASE_AUTH_EMULATOR_HOST})` : `project ${env.FIREBASE_PROJECT_ID}`;
console.log(`Seeding demo users into ${target}`);

for (const u of USERS) {
  try {
    await auth.getUser(u.uid);
    console.log(`  exists   ${u.email}`);
  } catch {
    await auth.createUser({ uid: u.uid, email: u.email, password: DEMO_PASSWORD, displayName: u.name, emailVerified: true });
    console.log(`  created  ${u.email}`);
  }
}
console.log(`Done. Demo password for all accounts: ${DEMO_PASSWORD}`);
process.exit(0);
