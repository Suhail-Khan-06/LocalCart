import type { z } from 'zod';
import { AppError } from './errors.js';

/** Parses untrusted input with a zod schema; throws a 400 with per-field details on failure. */
export function parse<S extends z.ZodType>(schema: S, input: unknown): z.infer<S> {
  const result = schema.safeParse(input);
  if (!result.success) {
    const fields = result.error.issues.map((i) => ({ path: i.path.join('.'), message: i.message }));
    throw new AppError(400, 'VALIDATION_ERROR', fields[0] ? `${fields[0].path || 'input'}: ${fields[0].message}` : 'Invalid input', {
      fields,
    });
  }
  return result.data;
}
