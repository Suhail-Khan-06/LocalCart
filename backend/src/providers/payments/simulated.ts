import { randomBytes } from 'node:crypto';
import type { CreateProviderOrderInput, PaymentProvider, ProviderOrder } from './types.js';
import { computeCheckoutSignature, safeEqualHex } from './signature.js';

/**
 * SIMULATED payment gateway — no real money moves and no external service is called.
 * It mimics Razorpay's contract (server-created order → client checkout →
 * HMAC-signed callback) so the verification and idempotency logic is exercised
 * exactly as it would be with a real gateway.
 */
export class SimulatedPaymentProvider implements PaymentProvider {
  readonly name = 'simulated' as const;

  constructor(private readonly secret: string) {}

  async createOrder(_input: CreateProviderOrderInput): Promise<ProviderOrder> {
    return { providerOrderId: `sim_order_${randomBytes(9).toString('base64url')}` };
  }

  /** Used only by the simulated gateway endpoint to "complete" a checkout. */
  sign(providerOrderId: string, providerPaymentId: string): string {
    return computeCheckoutSignature(this.secret, providerOrderId, providerPaymentId);
  }

  newPaymentId(): string {
    return `sim_pay_${randomBytes(9).toString('base64url')}`;
  }

  verifySignature(input: { providerOrderId: string; providerPaymentId: string; signature: string }): boolean {
    return safeEqualHex(this.sign(input.providerOrderId, input.providerPaymentId), input.signature);
  }

  clientConfig() {
    return { isTestMode: true, isSimulated: true };
  }
}
