import type { Logger } from 'pino';
import type { Env } from './config/env.js';
import type { Db } from './db/pool.js';
import type { TokenVerifier } from './providers/auth/token-verifier.js';
import type { PaymentProvider } from './providers/payments/types.js';
import type { PushProvider } from './providers/push/push.js';
import type { ImageStorage } from './providers/storage/storage.js';

/** Everything the HTTP layer needs. Built in server.ts; replaced with fakes in tests. */
export interface AppDeps {
  env: Env;
  db: Db;
  logger: Logger;
  tokenVerifier: TokenVerifier;
  payments: PaymentProvider;
  push: PushProvider;
  storage: ImageStorage;
}
