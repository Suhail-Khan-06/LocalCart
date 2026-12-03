import type { Logger } from 'pino';
import type { Db, Queryable } from '../../db/pool.js';
import type { PushProvider } from '../../providers/push/push.js';

export interface NewNotification {
  userId: string;
  type: string;
  title: string;
  body: string;
  data?: Record<string, string>;
}

/**
 * Notifications are written to the database inside the business transaction
 * (so history is never lost or written for a rolled-back change), and pushed to
 * devices only *after* the transaction commits.
 */
export class NotificationService {
  constructor(
    private readonly db: Db,
    private readonly push: PushProvider,
    private readonly logger: Logger,
  ) {}

  async record(tx: Queryable, items: NewNotification[]): Promise<NewNotification[]> {
    for (const n of items) {
      await tx.query('INSERT INTO notifications (user_id, type, title, body, data) VALUES ($1, $2, $3, $4, $5)', [
        n.userId,
        n.type,
        n.title,
        n.body,
        JSON.stringify(n.data ?? {}),
      ]);
    }
    return items;
  }

  /** Best-effort push delivery. Never throws: a push failure must not fail the API request. */
  async dispatch(items: NewNotification[]): Promise<void> {
    for (const n of items) {
      try {
        const { rows } = await this.db.query<{ token: string }>('SELECT token FROM device_tokens WHERE user_id = $1', [n.userId]);
        if (rows.length === 0) continue;
        const { invalidTokens } = await this.push.send(
          rows.map((r) => r.token),
          { title: n.title, body: n.body, data: { type: n.type, ...(n.data ?? {}) } },
        );
        if (invalidTokens.length) {
          await this.db.query('DELETE FROM device_tokens WHERE token = ANY($1)', [invalidTokens]);
        }
      } catch (err) {
        this.logger.warn({ err, userId: n.userId, type: n.type }, 'push dispatch failed');
      }
    }
  }
}
