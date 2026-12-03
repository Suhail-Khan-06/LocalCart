import { Router } from 'express';
import { z } from 'zod';
import type { AppDeps } from '../../deps.js';
import { currentUser } from '../../middleware/auth.js';
import { parse } from '../../lib/validate.js';
import type { Db } from '../../db/pool.js';

const SessionBody = z.object({ display_name: z.string().trim().min(1).max(60).optional() }).default({});
const PatchMe = z
  .object({
    display_name: z.string().trim().min(1).max(60).optional(),
    phone: z
      .string()
      .trim()
      .regex(/^\+?[0-9]{10,13}$/, 'Enter a valid phone number')
      .optional(),
  })
  .strict();

async function profile(db: Db, userId: string) {
  const { rows } = await db.query(
    `SELECT u.id, u.email, u.display_name, u.phone, u.role, u.created_at,
            CASE WHEN m.id IS NULL THEN NULL ELSE json_build_object('id', m.id, 'name', m.name, 'is_open', m.is_open) END AS merchant
     FROM users u LEFT JOIN merchants m ON m.owner_user_id = u.id WHERE u.id = $1`,
    [userId],
  );
  return rows[0];
}

/** Routes for any signed-in user (mounted behind `authenticate`). */
export function usersRouter({ db }: AppDeps): Router {
  const r = Router();

  // Called by the app right after sign-in. Creates the user on first call (in `authenticate`)
  // and stores the display name chosen at registration. Never accepts a role.
  r.post('/auth/session', async (req, res) => {
    const user = currentUser(req);
    const body = parse(SessionBody, req.body ?? {});
    if (body.display_name) {
      await db.query('UPDATE users SET display_name = COALESCE(display_name, $2) WHERE id = $1', [user.id, body.display_name]);
    }
    res.json({ data: await profile(db, user.id) });
  });

  r.get('/me', async (req, res) => {
    res.json({ data: await profile(db, currentUser(req).id) });
  });

  r.patch('/me', async (req, res) => {
    const user = currentUser(req);
    const body = parse(PatchMe, req.body);
    await db.query(
      'UPDATE users SET display_name = COALESCE($2, display_name), phone = COALESCE($3, phone) WHERE id = $1',
      [user.id, body.display_name ?? null, body.phone ?? null],
    );
    res.json({ data: await profile(db, user.id) });
  });

  return r;
}
