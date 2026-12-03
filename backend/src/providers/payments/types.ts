export type PaymentProviderName = 'simulated' | 'razorpay';

export interface CreateProviderOrderInput {
  amountPaise: number;
  currency: 'INR';
  /** Our order number, shown in the provider dashboard. */
  receipt: string;
  notes?: Record<string, string>;
}

export interface ProviderOrder {
  providerOrderId: string;
}

export interface PaymentProvider {
  readonly name: PaymentProviderName;
  /** Server-side order creation: the amount always comes from our database. */
  createOrder(input: CreateProviderOrderInput): Promise<ProviderOrder>;
  /** Verifies the checkout callback signature. Never trust a client-reported "success" without this. */
  verifySignature(input: { providerOrderId: string; providerPaymentId: string; signature: string }): boolean;
  /** Values the mobile client needs to open checkout (public key only — never the secret). */
  clientConfig(): { keyId?: string; isTestMode: boolean; isSimulated: boolean };
}
