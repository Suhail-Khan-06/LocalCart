import { Router } from 'express';
import { z } from 'zod';
import type { AppDeps } from '../../deps.js';
import { withTransaction } from '../../db/tx.js';
import { AppError, notFound } from '../../lib/errors.js';
import { parse } from '../../lib/validate.js';
import { currentUser } from '../../middleware/auth.js';

const Id = z.uuid();
const nullableText = (max: number) => z.string().trim().max(max).nullish();

const AddressFields = z.object({
  label: z.string().trim().min(1).max(30).default('Home'),
  recipient_name: z.string().trim().min(2).max(60),
  phone: z
    .string()
    .trim()
    .regex(/^\+?[0-9]{10,13}$/, 'Enter a valid phone number'),
  line1: z.string().trim().min(3).max(120),
  line2: nullableText(120),
  landmark: nullableText(80),
  city: z.string().trim().min(2).max(60),
  pincode: z
    .string()
    .trim()
    .regex(/^[1-9][0-9]{5}$/, 'Enter a valid 6-digit PIN code'),
  latitude: z.number().min(-90).max(90).nullish(),
  longitude: z.number().min(-180).max(180).nullish(),
  is_default: z.boolean().optional(),
});

const CreateAddress = AddressFields.refine((a) => (a.latitude == null) === (a.longitude == null), {
  message: 'latitude and longitude must be provided together',
  path: ['latitude'],
});
const UpdateAddress = AddressFields.partial().strict();

const COLUMNS = `id, label, recipient_name, phone, line1, line2, landmark, city, pincode,
  latitude, longitude, is_default, created_at, updated_at`;

export function addressesRouter({ db }: AppDeps): Router {
  const r = Router();

  r.get('/addresses', async (req, res) => {
    const { rows } = await db.query(
      `SELECT ${COLUMNS} FROM addresses WHERE user_id = $1 ORDER BY is_default DESC, updated_at DESC`,
      [currentUser(req).id],
    );
    res.json({ data: rows });
  });

  r.post('/addresses', async (req, res) => {
    const user = currentUser(req);
    const a = parse(CreateAddress, req.body);
    const row = await withTransaction(db, async (tx) => {
      const { rows: countRows } = await tx.query<{ n: number }>('SELECT count(*) AS n FROM addresses WHERE user_id = $1', [
        user.id,
      ]);
      const n = countRows[0]!.n;
      if (n >= 10) throw new AppError(400, 'ADDRESS_LIMIT', 'You can save up to 10 addresses');
      const makeDefault = a.is_default === true || n === 0; // first address is the default
      if (makeDefault) await tx.query('UPDATE addresses SET is_default = false WHERE user_id = $1 AND is_default', [user.id]);
      const { rows } = await tx.query(
        `INSERT INTO addresses (user_id, label, recipient_name, phone, line1, line2, landmark, city, pincode, latitude, longitude, is_default)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12) RETURNING ${COLUMNS}`,
        [user.id, a.label, a.recipient_name, a.phone, a.line1, a.line2 ?? null, a.landmark ?? null, a.city, a.pincode,
          a.latitude ?? null, a.longitude ?? null, makeDefault],
      );
      return rows[0];
    });
    res.status(201).json({ data: row });
  });

  r.patch('/addresses/:id', async (req, res) => {
    const user = currentUser(req);
    const id = parse(Id, req.params.id);
    const a = parse(UpdateAddress, req.body);
    const row = await withTransaction(db, async (tx) => {
      const existing = await tx.query('SELECT id FROM addresses WHERE id = $1 AND user_id = $2 FOR UPDATE', [id, user.id]);
      if (!existing.rowCount) throw notFound('Address');
      if (a.is_default === true) {
        await tx.query('UPDATE addresses SET is_default = false WHERE user_id = $1 AND is_default AND id <> $2', [user.id, id]);
      }
      const sets: string[] = [];
      const params: unknown[] = [id];
      for (const [key, value] of Object.entries(a)) {
        if (value === undefined) continue;
        if (key === 'is_default' && value === false) continue; // a default is replaced, not unset
        params.push(value);
        sets.push(`${key} = $${params.length}`);
      }
      if (sets.length === 0) {
        return (await tx.query(`SELECT ${COLUMNS} FROM addresses WHERE id = $1`, [id])).rows[0];
      }
      const { rows } = await tx.query(`UPDATE addresses SET ${sets.join(', ')} WHERE id = $1 RETURNING ${COLUMNS}`, params);
      return rows[0];
    });
    res.json({ data: row });
  });

  r.delete('/addresses/:id', async (req, res) => {
    const user = currentUser(req);
    const id = parse(Id, req.params.id);
    await withTransaction(db, async (tx) => {
      const { rows } = await tx.query<{ is_default: boolean }>(
        'DELETE FROM addresses WHERE id = $1 AND user_id = $2 RETURNING is_default',
        [id, user.id],
      );
      if (!rows[0]) throw notFound('Address');
      if (rows[0].is_default) {
        // Promote the most recently used remaining address.
        await tx.query(
          `UPDATE addresses SET is_default = true WHERE id = (
             SELECT id FROM addresses WHERE user_id = $1 ORDER BY updated_at DESC LIMIT 1)`,
          [user.id],
        );
      }
    });
    res.status(204).end();
  });

  return r;
}
