/** Pure unit tests — no database or HTTP. */
import { createHmac } from 'node:crypto';
import { describe, expect, it, vi } from 'vitest';
import { loadEnv } from '../src/config/env.js';
import { deliveryFeeFor } from '../src/modules/cart/cart-service.js';
import { allowedTransitions, canTransition } from '../src/modules/orders/state-machine.js';
import { RazorpayPaymentProvider } from '../src/providers/payments/razorpay.js';
import { SimulatedPaymentProvider } from '../src/providers/payments/simulated.js';
import { sniffImageType } from '../src/providers/storage/storage.js';

describe('order state machine', () => {
  it('allows only the defined actor to perform each transition', () => {
    expect(canTransition('placed', 'accepted', 'merchant')).toBe(true);
    expect(canTransition('placed', 'accepted', 'customer')).toBe(false);
    expect(canTransition('pending_payment', 'placed', 'system')).toBe(true);
    expect(canTransition('pending_payment', 'placed', 'merchant')).toBe(false);
    expect(canTransition('accepted', 'cancelled', 'customer')).toBe(false);
    expect(canTransition('delivered', 'cancelled', 'merchant')).toBe(false);
  });
  it('treats delivered, cancelled and expired as terminal', () => {
    for (const s of ['delivered', 'cancelled', 'expired'] as const) {
      expect(allowedTransitions(s, 'merchant')).toEqual([]);
      expect(allowedTransitions(s, 'customer')).toEqual([]);
    }
  });
});

describe('pricing', () => {
  const rules = { deliveryFeePaise: 2500, freeDeliveryThresholdPaise: 19900 };
  it('charges delivery below the threshold and waives it at or above', () => {
    expect(deliveryFeeFor(0, rules)).toBe(0);
    expect(deliveryFeeFor(19899, rules)).toBe(2500);
    expect(deliveryFeeFor(19900, rules)).toBe(0);
  });
});

describe('payment signatures', () => {
  it('Razorpay provider verifies HMAC-SHA256(order_id|payment_id) with the key secret', () => {
    const provider = new RazorpayPaymentProvider('rzp_test_abc', 'secret123');
    const signature = createHmac('sha256', 'secret123').update('order_9A33XWu170gUtm|pay_29QQoUBi66xm2f').digest('hex');
    expect(provider.verifySignature({ providerOrderId: 'order_9A33XWu170gUtm', providerPaymentId: 'pay_29QQoUBi66xm2f', signature })).toBe(true);
    expect(provider.verifySignature({ providerOrderId: 'order_9A33XWu170gUtm', providerPaymentId: 'pay_other', signature })).toBe(false);
    expect(provider.verifySignature({ providerOrderId: 'order_9A33XWu170gUtm', providerPaymentId: 'pay_29QQoUBi66xm2f', signature: 'short' })).toBe(false);
    expect(provider.clientConfig()).toEqual({ keyId: 'rzp_test_abc', isTestMode: true, isSimulated: false });
  });

  it('Razorpay provider creates orders server-side with the amount it is given (mocked HTTP)', async () => {
    const fetchMock = vi.fn().mockResolvedValue(new Response(JSON.stringify({ id: 'order_TEST123' }), { status: 200 }));
    const provider = new RazorpayPaymentProvider('rzp_test_abc', 'secret123', fetchMock as unknown as typeof fetch);
    const order = await provider.createOrder({ amountPaise: 12500, currency: 'INR', receipt: 'LC1' });
    expect(order.providerOrderId).toBe('order_TEST123');
    const [url, init] = fetchMock.mock.calls[0]!;
    expect(url).toBe('https://api.razorpay.com/v1/orders');
    expect(JSON.parse(init.body)).toMatchObject({ amount: 12500, currency: 'INR', receipt: 'LC1' });
    expect(init.headers.Authorization).toBe(`Basic ${Buffer.from('rzp_test_abc:secret123').toString('base64')}`);
  });

  it('simulated provider signatures cannot be produced without the server secret', () => {
    const real = new SimulatedPaymentProvider('server-secret-value');
    const attacker = new SimulatedPaymentProvider('guessed-secret-value');
    const sig = attacker.sign('sim_order_1', 'sim_pay_1');
    expect(real.verifySignature({ providerOrderId: 'sim_order_1', providerPaymentId: 'sim_pay_1', signature: sig })).toBe(false);
    expect(real.verifySignature({ providerOrderId: 'sim_order_1', providerPaymentId: 'sim_pay_1', signature: real.sign('sim_order_1', 'sim_pay_1') })).toBe(true);
  });
});

describe('image sniffing', () => {
  it('detects real image types by magic bytes', () => {
    expect(sniffImageType(Buffer.from([0xff, 0xd8, 0xff, 0xe0]))).toBe('image/jpeg');
    expect(sniffImageType(Buffer.from('89504e470d0a1a0a00', 'hex'))).toBe('image/png');
    expect(sniffImageType(Buffer.from('RIFF0000WEBPVP8 ', 'ascii'))).toBe('image/webp');
    expect(sniffImageType(Buffer.from('GIF89a'))).toBeNull();
    expect(sniffImageType(Buffer.from('<svg></svg>'))).toBeNull();
  });
});

describe('environment safety rails', () => {
  const base = { DATABASE_URL: 'postgres://x', NODE_ENV: 'production', SIMULATED_GATEWAY_SECRET: 'a-unique-production-secret' };
  it('refuses the Auth Emulator in production', () => {
    expect(() => loadEnv({ ...base, FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9099' })).toThrow(/must not be set in production/);
  });
  it('refuses the default simulated-gateway secret in production', () => {
    expect(() => loadEnv({ ...base, SIMULATED_GATEWAY_SECRET: 'change-me-local-simulated-secret' })).toThrow(/SIMULATED_GATEWAY_SECRET/);
  });
  it('requires Razorpay keys when Razorpay is selected', () => {
    expect(() => loadEnv({ ...base, PAYMENT_PROVIDER: 'razorpay' })).toThrow(/RAZORPAY_KEY_ID/);
  });
  it('accepts a valid production configuration', () => {
    expect(loadEnv(base).NODE_ENV).toBe('production');
  });
});
