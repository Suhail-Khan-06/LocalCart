import { z } from 'zod';

export const PaginationQuery = z.object({
  page: z.coerce.number().int().min(1).default(1),
  limit: z.coerce.number().int().min(1).max(50).default(20),
});
export type Pagination = z.infer<typeof PaginationQuery>;

export const offsetOf = (p: Pagination) => (p.page - 1) * p.limit;

export interface Page<T> {
  data: T[];
  page: number;
  limit: number;
  total: number;
}

export const toPage = <T>(data: T[], total: number, p: Pagination): Page<T> => ({ data, page: p.page, limit: p.limit, total });
