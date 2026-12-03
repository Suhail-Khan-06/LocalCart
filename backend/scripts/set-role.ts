/**
 * Changes a user's role. This is the ONLY way to grant merchant/admin rights:
 * it needs direct database access, so no API client can escalate privileges.
 *
 *   npm run user:set-role -- someone@example.com merchant
 */
import { createPool } from '../src/db/pool.js';

const [email, role] = process.argv.slice(2);
if (!email || !['customer', 'merchant', 'admin'].includes(role ?? '')) {
  console.error('Usage: npm run user:set-role -- <email> <customer|merchant|admin>');
  process.exit(1);
}
const pool = createPool(process.env.DATABASE_URL!, process.env.DATABASE_SSL === 'true');
const { rowCount } = await pool.query('UPDATE users SET role = $2 WHERE email = $1', [email, role]);
console.log(rowCount ? `Updated ${email} → ${role}` : `No user with email ${email} (they must sign in once first)`);
if (role === 'merchant' && rowCount) {
  console.log('Note: a merchant also needs a row in `merchants` (store profile) before using merchant APIs.');
}
await pool.end();
