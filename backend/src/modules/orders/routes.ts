import { Router } from 'express';
import { z } from 'zod';
import type { AppDeps } from '../../deps.js';
import { AppError, notFound } from '../../lib/errors.js';
import { PaginationQuery } from '../../lib/pagination.js';
import { parse } from '../../lib/validate.js';
import { currentUser } from '../../middleware/auth.js';
import { SimulatedPaymentProvider } from '../../providers/payments/simulated.js';
import type { OrderService } from './order-service.js';

const Id = z.uuid();
const CreateOrder = z.object({
  address_id: z.uuid(),
  note: z.string().trim().max(200).nullish(),
});
const ListQuery = PaginationQuery.extend({ filter: z.enum(['active', 'past']).optional() });
const CancelBody = z.object({ reason: z.string().trim().max(200).optional() }).default({});
const VerifyBody = z.object({
  provider_order_id: z.string().min(1).max(100),
  provider_payment_id: z.string().min(1).max(100),
  signature: z.string().min(1).max(200),
});
const FailureBody = z.object({
  provider_order_id: z.string().min(1).max(100),
  reason: z.string().trim().min(1).max(200).default('payment_failed'),
});
const SimulatedPayBody = z.object({
  provider_order_id: z.string().min(1).max(100),
  outcome: z.enum(['success', 'failure']),
});

/** Customer order + payment routes (mounted behind authenticate + requireRole('customer')). */
export function ordersRouter(deps: AppDeps, orders: OrderService): Router {
  const r = Router();

  r.post('/orders', async (req, res) => {
    const user = currentUser(req);
    const key = parse(
      z.uuid({ message: 'Idempotency-Key header must be a UUID' }),
      req.get('Idempotency-Key'),
    );
    const body = parse(CreateOrder, req.body);
    const result = await orders.createOrder(user, { addressId: body.address_id, idempotencyKey: key, note: body.note });
    res.status(result.replayed ? 200 : 201).json({ data: result });
  });

  r.get('/orders', async (req, res) => {
    const q = parse(ListQuery, req.query);
    res.json(await orders.listForCustomer(currentUser(req).id, q, q.filter));
  });

  r.get('/orders/:id', async (req, res) => {
    res.json({ data: await orders.getForCustomer(currentUser(req).id, parse(Id, req.params.id)) });
  });

  r.post('/orders/:id/cancel', async (req, res) => {
    const body = parse(CancelBody, req.body ?? {});
    res.json({ data: await orders.cancelByCustomer(currentUser(req), parse(Id, req.params.id), body.reason) });
  });

  // Start or resume payment for an unpaid order (used for retries).
  r.post('/orders/:id/payments', async (req, res) => {
    res.json({ data: await orders.ensurePaymentSession(currentUser(req), parse(Id, req.params.id)) });
  });

  r.post('/payments/verify', async (req, res) => {
    const b = parse(VerifyBody, req.body);
    const result = await orders.verifyPayment(currentUser(req), {
      providerOrderId: b.provider_order_id,
      providerPaymentId: b.provider_payment_id,
      signature: b.signature,
    });
    res.json({ data: result });
  });

  r.post('/payments/failure', async (req, res) => {
    const b = parse(FailureBody, req.body);
    res.json({ data: await orders.recordPaymentFailure(currentUser(req), { providerOrderId: b.provider_order_id, reason: b.reason }) });
  });

  /**
   * SIMULATED GATEWAY — stands in for Razorpay's hosted checkout when PAYMENT_PROVIDER=simulated.
   * It plays the external gateway's role: it signs the outcome with a server-held secret, and the app
   * must then call /payments/verify like it would with a real gateway. No money moves.
   */
  r.post('/simulated-gateway/pay', async (req, res) => {
    const provider = deps.payments;
    if (!(provider instanceof SimulatedPaymentProvider)) throw notFound('Route');
    const b = parse(SimulatedPayBody, req.body);
    const { rows } = await deps.db.query<{ status: string; customer_id: string }>(
      `SELECT p.status, o.customer_id FROM payments p JOIN orders o ON o.id = p.order_id
       WHERE p.provider = 'simulated' AND p.provider_order_id = $1`,
      [b.provider_order_id],
    );
    if (!rows[0] || rows[0].customer_id !== currentUser(req).id) throw notFound('Payment');
    if (b.outcome === 'failure') {
      throw new AppError(402, 'PAYMENT_DECLINED', 'Simulated payment was declined', {
        provider_order_id: b.provider_order_id,
        reason: 'simulated_decline',
      });
    }
    const paymentId = provider.newPaymentId();
    res.json({
      data: {
        provider_order_id: b.provider_order_id,
        provider_payment_id: paymentId,
        signature: provider.sign(b.provider_order_id, paymentId),
        simulated: true,
      },
    });
  });

  return r;
}
