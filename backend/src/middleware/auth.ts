import type { NextFunction, Request, RequestHandler, Response } from 'express';
import type { Db } from '../db/pool.js';
import { AppError, forbidden, unauthorized } from '../lib/errors.js';
import type { TokenVerifier, VerifiedIdentity } from '../providers/auth/token-verifier.js';

export type Role = 'customer' | 'merchant' | 'admin';

export interface AuthUser {
  id: string;
  firebaseUid: string;
  email: string | null;
  displayName: string | null;
  role: Role;
  /** Set for merchants: the store they own. */
  merchantId: string | null;
}

interface UserRow {
  id: string;
  firebase_uid: string;
  email: string | null;
  display_name: string | null;
  role: Role;
  merchant_id: string | null;
}

const SELECT_USER = `
  SELECT u.id, u.firebase_uid, u.email, u.display_name, u.role, m.id AS merchant_id
  FROM users u LEFT JOIN merchants m ON m.owner_user_id = u.id
  WHERE u.firebase_uid = $1`;

const toAuthUser = (r: UserRow): AuthUser => ({
  id: r.id,
  firebaseUid: r.firebase_uid,
  email: r.email,
  displayName: r.display_name,
  role: r.role,
  merchantId: r.merchant_id,
});

/**
 * Finds the LocalCart user for a verified identity, creating a *customer* on
 * first sign-in. The role is never taken from the client or the token.
 */
export async function findOrCreateUser(db: Db, identity: VerifiedIdentity): Promise<AuthUser> {
  const existing = await db.query<UserRow>(SELECT_USER, [identity.uid]);
  if (existing.rows[0]) return toAuthUser(existing.rows[0]);
  try {
    await db.query(
      `INSERT INTO users (firebase_uid, email, display_name) VALUES ($1, $2, $3)
       ON CONFLICT (firebase_uid) DO NOTHING`,
      [identity.uid, identity.email ?? null, identity.name ?? null],
    );
  } catch (err) {
    if ((err as { code?: string }).code === '23505') {
      throw new AppError(409, 'ACCOUNT_CONFLICT', 'An account with this email already exists');
    }
    throw err;
  }
  const created = await db.query<UserRow>(SELECT_USER, [identity.uid]);
  return toAuthUser(created.rows[0]!);
}

function bearerToken(req: Request): string | undefined {
  const header = req.headers.authorization;
  if (!header) return undefined;
  const [scheme, token] = header.split(' ');
  return scheme?.toLowerCase() === 'bearer' && token ? token : undefined;
}

/** Authentication: proves *who* the caller is. */
export function authenticate(db: Db, verifier: TokenVerifier): RequestHandler {
  return async (req: Request, _res: Response, next: NextFunction) => {
    const token = bearerToken(req);
    if (!token) throw unauthorized();
    let identity: VerifiedIdentity;
    try {
      identity = await verifier.verify(token);
    } catch {
      throw new AppError(401, 'INVALID_TOKEN', 'Invalid or expired authentication token');
    }
    req.user = await findOrCreateUser(db, identity);
    next();
  };
}

/** Authorization: decides *what* the authenticated caller may do. */
export function requireRole(...roles: Role[]): RequestHandler {
  return (req, _res, next) => {
    if (!req.user) throw unauthorized();
    if (!roles.includes(req.user.role)) throw forbidden();
    next();
  };
}

/** Returns the authenticated user (use after `authenticate`). */
export function currentUser(req: Request): AuthUser {
  if (!req.user) throw unauthorized();
  return req.user;
}

/** Returns the merchant id of the authenticated merchant, or 403. */
export function currentMerchantId(req: Request): string {
  const user = currentUser(req);
  if (user.role !== 'merchant' || !user.merchantId) throw forbidden('A merchant store is required');
  return user.merchantId;
}
