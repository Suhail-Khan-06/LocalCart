import type pg from 'pg';
import type { DbClient } from './pool.js';

/**
 * Runs `fn` inside a single database transaction.
 * COMMIT on success, ROLLBACK on any thrown error — so either every write in
 * `fn` happens, or none of them do (atomicity).
 */
export async function withTransaction<T>(pool: pg.Pool, fn: (client: DbClient) => Promise<T>): Promise<T> {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const result = await fn(client);
    await client.query('COMMIT');
    return result;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => undefined);
    throw err;
  } finally {
    client.release();
  }
}
