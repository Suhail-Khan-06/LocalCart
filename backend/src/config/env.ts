import { z } from 'zod';

const bool = z
  .enum(['true', 'false', '1', '0', ''])
  .optional()
  .transform((v) => v === 'true' || v === '1');

const optionalString = z
  .string()
  .optional()
  .transform((v) => (v && v.trim() !== '' ? v.trim() : undefined));

const EnvSchema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  PORT: z.coerce.number().int().positive().default(8080),
  LOG_LEVEL: z.enum(['fatal', 'error', 'warn', 'info', 'debug', 'trace', 'silent']).default('info'),

  DATABASE_URL: z.string().min(1, 'DATABASE_URL is required'),
  DATABASE_SSL: bool,
  CORS_ORIGINS: z.string().default('*'),

  FIREBASE_PROJECT_ID: z.string().default('demo-localcart'),
  FIREBASE_AUTH_EMULATOR_HOST: optionalString,
  FIREBASE_SERVICE_ACCOUNT_PATH: optionalString,
  FIREBASE_SERVICE_ACCOUNT_BASE64: optionalString,

  PAYMENT_PROVIDER: z.enum(['simulated', 'razorpay']).default('simulated'),
  SIMULATED_GATEWAY_SECRET: z.string().min(16).default('change-me-local-simulated-secret'),
  RAZORPAY_KEY_ID: optionalString,
  RAZORPAY_KEY_SECRET: optionalString,
  PAYMENT_WINDOW_MINUTES: z.coerce.number().int().min(1).max(120).default(15),

  PUSH_PROVIDER: z.enum(['log', 'fcm']).default('log'),
  STORAGE_PROVIDER: z.enum(['local']).default('local'),
  UPLOAD_DIR: z.string().default('uploads'),

  DELIVERY_FEE_PAISE: z.coerce.number().int().min(0).default(2500),
  FREE_DELIVERY_THRESHOLD_PAISE: z.coerce.number().int().min(0).default(19900),
});

export type Env = z.infer<typeof EnvSchema>;

export function loadEnv(source: NodeJS.ProcessEnv = process.env): Env {
  const parsed = EnvSchema.safeParse(source);
  if (!parsed.success) {
    const issues = parsed.error.issues.map((i) => `  - ${i.path.join('.')}: ${i.message}`).join('\n');
    throw new Error(`Invalid environment configuration:\n${issues}`);
  }
  const env = parsed.data;

  // Safety rails: configurations that would be insecure in production.
  if (env.NODE_ENV === 'production') {
    if (env.FIREBASE_AUTH_EMULATOR_HOST) {
      throw new Error('FIREBASE_AUTH_EMULATOR_HOST must not be set in production (emulator tokens are unsigned).');
    }
    if (env.PAYMENT_PROVIDER === 'simulated' && env.SIMULATED_GATEWAY_SECRET === 'change-me-local-simulated-secret') {
      throw new Error('Set a unique SIMULATED_GATEWAY_SECRET when running the simulated provider in production.');
    }
  }
  if (env.PAYMENT_PROVIDER === 'razorpay' && (!env.RAZORPAY_KEY_ID || !env.RAZORPAY_KEY_SECRET)) {
    throw new Error('PAYMENT_PROVIDER=razorpay requires RAZORPAY_KEY_ID and RAZORPAY_KEY_SECRET.');
  }
  return env;
}
