/**
 * Runs a project-local PostgreSQL 17 server (real binaries from the
 * `embedded-postgres` npm package) — no admin rights or Windows service needed.
 *
 *   npm run db:start          # foreground; Ctrl+C stops it cleanly
 *
 * Data lives in backend/.pgdata (git-ignored). Creates the `localcart`
 * database on first start. Connection string (matches .env.example):
 *   postgres://postgres:localcart@127.0.0.1:5433/localcart
 */
import EmbeddedPostgres from 'embedded-postgres';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const dataDir = path.join(root, '.pgdata');
const port = Number(process.env.LOCAL_PG_PORT ?? 5433);
const databases = ['localcart'];

const pg = new EmbeddedPostgres({
  databaseDir: dataDir,
  user: 'postgres',
  password: 'localcart',
  port,
  persistent: true,
  onLog: () => {},
  onError: (e) => console.error(String(e)),
});

if (!existsSync(path.join(dataDir, 'PG_VERSION'))) {
  console.log(`Initialising new PostgreSQL cluster in ${dataDir} ...`);
  await pg.initialise();
}
await pg.start();

const client = pg.getPgClient();
await client.connect();
for (const db of databases) {
  const { rowCount } = await client.query('SELECT 1 FROM pg_database WHERE datname = $1', [db]);
  if (!rowCount) {
    await client.query(`CREATE DATABASE ${db}`);
    console.log(`created database ${db}`);
  }
}
await client.end();

console.log(`PostgreSQL ready on 127.0.0.1:${port} (Ctrl+C to stop)`);

let stopping = false;
async function shutdown() {
  if (stopping) return;
  stopping = true;
  console.log('\nstopping PostgreSQL ...');
  await pg.stop();
  process.exit(0);
}
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
// Keep the process alive.
setInterval(() => {}, 1 << 30);
