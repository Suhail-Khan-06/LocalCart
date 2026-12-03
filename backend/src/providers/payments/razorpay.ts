import type { CreateProviderOrderInput, PaymentProvider, ProviderOrder } from './types.js';
import { computeCheckoutSignature, safeEqualHex } from './signature.js';

/**
 * Razorpay (Test Mode) provider using the REST API directly.
 * Docs: https://razorpay.com/docs/api/orders/ and payment signature verification.
 * Requires RAZORPAY_KEY_ID (rzp_test_...) and RAZORPAY_KEY_SECRET.
 */
export class RazorpayPaymentProvider implements PaymentProvider {
  readonly name = 'razorpay' as const;

  constructor(
    private readonly keyId: string,
    private readonly keySecret: string,
    private readonly fetchImpl: typeof fetch = fetch,
    private readonly baseUrl = 'https://api.razorpay.com/v1',
  ) {}

  async createOrder(input: CreateProviderOrderInput): Promise<ProviderOrder> {
    const res = await this.fetchImpl(`${this.baseUrl}/orders`, {
      method: 'POST',
      headers: {
        Authorization: `Basic ${Buffer.from(`${this.keyId}:${this.keySecret}`).toString('base64')}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ amount: input.amountPaise, currency: input.currency, receipt: input.receipt, notes: input.notes }),
      signal: AbortSignal.timeout(10_000),
    });
    if (!res.ok) {
      throw new Error(`Razorpay order creation failed with HTTP ${res.status}`);
    }
    const body = (await res.json()) as { id: string };
    return { providerOrderId: body.id };
  }

  verifySignature(input: { providerOrderId: string; providerPaymentId: string; signature: string }): boolean {
    const expected = computeCheckoutSignature(this.keySecret, input.providerOrderId, input.providerPaymentId);
    return safeEqualHex(expected, input.signature);
  }

  clientConfig() {
    return { keyId: this.keyId, isTestMode: this.keyId.startsWith('rzp_test_'), isSimulated: false };
  }
}
