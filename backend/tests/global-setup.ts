/**
 * Prepares a real PostgreSQL database for the test run.
 *  1. TEST_DATABASE_URL if set (CI uses a postgres service container), else
 *  2. the local dev server from `npm run db:start` (port 5433), else
 *  3. a throwaway embedded PostgreSQL started just for this run.
 * The `localcart_test` database is recreated and migrated each run.
 */
import EmbeddedPostgres from 'embedded-postgres';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import pg from 'pg';
import type { TestProject } from 'vitest/node';
import { runMigrations } from '../src/db/migrate.js';
import { createPool } from '../src/db/pool.js';

declare module 'vitest' {
  export interface ProvidedContext {
    databaseUrl: string;
  }
}

async function canConnect(url: string): Promise<boolean> {
  const client = new pg.Client({ connectionString: url, connectionTimeoutMillis: 1500 });
  try {
    await client.connect();
    await client.end();
    return true;
  } catch {
    return false;
  }
}

export default async function setup(project: TestProject) {
  let embedded: EmbeddedPostgres | undefined;
  let tempDir: string | undefined;
  let url = process.env.TEST_DATABASE_URL;

  if (!url) {
    const adminUrl = 'postgres://postgres:localcart@127.0.0.1:5433/postgres';
    if (await canConnect(adminUrl)) {
      const admin = new pg.Client({ connectionString: adminUrl });
      await admin.connect();
      await admin.query('DROP DATABASE IF EXISTS localcart_test WITH (FORCE)');
      await admin.query('CREATE DATABASE localcart_test');
      await admin.end();
      url = 'postgres://postgres:localcart@127.0.0.1:5433/localcart_test';
    } else {
      tempDir = mkdtempSync(path.join(tmpdir(), 'localcart-pg-'));
      embedded = new EmbeddedPostgres({ databaseDir: tempDir, user: 'postgres', password: 'test', port: 54330, persistent: false, onLog: () => {} });
      await embedded.initialise();
      await embedded.start();
      await embedded.createDatabase('localcart_test');
      url = 'postgres://postgres:test@127.0.0.1:54330/localcart_test';
    }
  }

  const pool = createPool(url);
  await runMigrations(pool);
  await pool.end();
  project.provide('databaseUrl', url);

  return async () => {
    if (embedded) await embedded.stop();
    if (tempDir) rmSync(tempDir, { recursive: true, force: true });
  };
}
