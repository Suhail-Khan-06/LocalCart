import type { App } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import type { TokenVerifier, VerifiedIdentity } from './token-verifier.js';

/**
 * Verifies Firebase ID tokens with the Admin SDK.
 * - Production: checks the RS256 signature against Google's public keys, the
 *   audience (project id), issuer and expiry.
 * - Local dev: when FIREBASE_AUTH_EMULATOR_HOST is set the SDK accepts tokens
 *   issued by the Auth Emulator (refused in production by config/env.ts).
 */
export class FirebaseTokenVerifier implements TokenVerifier {
  constructor(private readonly app: App) {}

  async verify(token: string): Promise<VerifiedIdentity> {
    const decoded = await getAuth(this.app).verifyIdToken(token);
    return {
      uid: decoded.uid,
      email: decoded.email,
      emailVerified: decoded.email_verified ?? false,
      name: typeof decoded.name === 'string' ? decoded.name : undefined,
      signInProvider: decoded.firebase?.sign_in_provider,
    };
  }
}
