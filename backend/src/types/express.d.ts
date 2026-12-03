import type { AuthUser } from '../middleware/auth.js';

declare global {
  namespace Express {
    interface Request {
      /** Set by `authenticate` — the LocalCart user behind the verified token. */
      user?: AuthUser;
    }
  }
}

export {};
