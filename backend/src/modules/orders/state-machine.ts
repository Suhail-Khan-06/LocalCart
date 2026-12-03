/**
 * Order lifecycle — the single source of truth for which status changes are
 * legal and who may perform them. Enforced on the server for every change.
 */
export const ORDER_STATUSES = [
  'pending_payment',
  'placed',
  'accepted',
  'packed',
  'out_for_delivery',
  'delivered',
  'cancelled',
  'expired',
] as const;
export type OrderStatus = (typeof ORDER_STATUSES)[number];

export type Actor = 'customer' | 'merchant' | 'system';

const TRANSITIONS: Record<OrderStatus, Partial<Record<OrderStatus, readonly Actor[]>>> = {
  pending_payment: { placed: ['system'], cancelled: ['customer'], expired: ['system'] },
  placed: { accepted: ['merchant'], cancelled: ['customer', 'merchant'] },
  accepted: { packed: ['merchant'], cancelled: ['merchant'] },
  packed: { out_for_delivery: ['merchant'] },
  out_for_delivery: { delivered: ['merchant'] },
  delivered: {},
  cancelled: {},
  expired: {},
};

export function canTransition(from: OrderStatus, to: OrderStatus, actor: Actor): boolean {
  return TRANSITIONS[from][to]?.includes(actor) ?? false;
}

export function allowedTransitions(from: OrderStatus, actor: Actor): OrderStatus[] {
  return (Object.entries(TRANSITIONS[from]) as [OrderStatus, readonly Actor[]][])
    .filter(([, actors]) => actors.includes(actor))
    .map(([to]) => to);
}

/** Terminal states that return reserved stock to inventory. */
export const RELEASES_STOCK: ReadonlySet<OrderStatus> = new Set(['cancelled', 'expired']);

/** Orders the merchant must act on or is fulfilling. */
export const ACTIVE_STATUSES: readonly OrderStatus[] = ['placed', 'accepted', 'packed', 'out_for_delivery'];
/** Statuses that count as revenue (paid and not cancelled). */
export const PAID_STATUSES: readonly OrderStatus[] = ['placed', 'accepted', 'packed', 'out_for_delivery', 'delivered'];
