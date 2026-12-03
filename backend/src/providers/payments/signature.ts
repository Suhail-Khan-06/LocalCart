import { createHmac, timingSafeEqual } from 'node:crypto';

/**
 * Razorpay's checkout signature: HMAC_SHA256(key_secret, `${order_id}|${payment_id}`) as hex.
 * The simulated provider uses the same scheme so both share one verification path.
 */
export function computeCheckoutSignature(secret: string, providerOrderId: string, providerPaymentId: string): string {
  return createHmac('sha256', secret).update(`${providerOrderId}|${providerPaymentId}`).digest('hex');
}

/** Constant-time comparison avoids leaking how many leading characters matched. */
export function safeEqualHex(a: string, b: string): boolean {
  const ab = Buffer.from(a, 'utf8');
  const bb = Buffer.from(b, 'utf8');
  return ab.length === bb.length && timingSafeEqual(ab, bb);
}
