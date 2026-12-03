import { Router } from 'express';
import { z } from 'zod';
import type { AppDeps } from '../../deps.js';
import { notFound } from '../../lib/errors.js';
import { offsetOf, PaginationQuery } from '../../lib/pagination.js';
import { parse } from '../../lib/validate.js';
import { currentUser } from '../../middleware/auth.js';

const RegisterDevice = z.object({
  token: z.string().min(20).max(4096),
  platform: z.enum(['android', 'ios', 'web']),
});

export function notificationsRouter({ db }: AppDeps): Router {
  const r = Router();

  r.get('/notifications', async (req, res) => {
    const user = currentUser(req);
    const p = parse(PaginationQuery, req.query);
    const [list, counts] = await Promise.all([
      db.query(
        `SELECT id, type, title, body, data, read_at, created_at FROM notifications
         WHERE user_id = $1 ORDER BY created_at DESC LIMIT $2 OFFSET $3`,
        [user.id, p.limit, offsetOf(p)],
      ),
      db.query<{ total: number; unread: number }>(
        `SELECT count(*) AS total, count(*) FILTER (WHERE read_at IS NULL) AS unread FROM notifications WHERE user_id = $1`,
        [user.id],
      ),
    ]);
    res.json({ data: list.rows, page: p.page, limit: p.limit, total: counts.rows[0]!.total, unread_count: counts.rows[0]!.unread });
  });

  r.post('/notifications/read-all', async (req, res) => {
    await db.query('UPDATE notifications SET read_at = now() WHERE user_id = $1 AND read_at IS NULL', [currentUser(req).id]);
    res.status(204).end();
  });

  r.post('/notifications/:id/read', async (req, res) => {
    const id = parse(z.uuid(), req.params.id);
    const { rowCount } = await db.query(
      'UPDATE notifications SET read_at = COALESCE(read_at, now()) WHERE id = $1 AND user_id = $2',
      [id, currentUser(req).id],
    );
    if (!rowCount) throw notFound('Notification');
    res.status(204).end();
  });

  // A device token belongs to whoever signed in on that device most recently.
  r.post('/devices', async (req, res) => {
    const body = parse(RegisterDevice, req.body);
    await db.query(
      `INSERT INTO device_tokens (user_id, token, platform) VALUES ($1, $2, $3)
       ON CONFLICT (token) DO UPDATE SET user_id = EXCLUDED.user_id, platform = EXCLUDED.platform, last_seen_at = now()`,
      [currentUser(req).id, body.token, body.platform],
    );
    res.status(204).end();
  });

  r.delete('/devices/:token', async (req, res) => {
    await db.query('DELETE FROM device_tokens WHERE token = $1 AND user_id = $2', [req.params.token, currentUser(req).id]);
    res.status(204).end();
  });

  return r;
}
