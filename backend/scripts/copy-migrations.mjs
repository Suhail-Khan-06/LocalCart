// `tsc` only emits .js; the server runs SQL migrations from dist/db/migrations at startup.
import { cpSync, rmSync } from 'node:fs';

rmSync('dist/db/migrations', { recursive: true, force: true });
cpSync('src/db/migrations', 'dist/db/migrations', { recursive: true });
