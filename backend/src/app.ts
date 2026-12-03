import cors from 'cors';
import express, { Router } from 'express';
import helmet from 'helmet';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { pinoHttp } from 'pino-http';
import { randomUUID } from 'node:crypto';
import type { AppDeps } from './deps.js';
import { authenticate, requireRole } from './middleware/auth.js';
import { errorHandler, notFoundHandler } from './middleware/error-handler.js';
import { addressesRouter } from './modules/addresses/routes.js';
import { cartRouter } from './modules/cart/routes.js';
import { pricingFromEnv } from './modules/cart/cart-service.js';
import { catalogRouter } from './modules/catalog/routes.js';
import { merchantRouter } from './modules/merchant/routes.js';
import { NotificationService } from './modules/notifications/notification-service.js';
import { notificationsRouter } from './modules/notifications/routes.js';
import { OrderService } from './modules/orders/order-service.js';
import { ordersRouter } from './modules/orders/routes.js';
import { usersRouter } from './modules/users/routes.js';
import { wishlistRouter } from './modules/wishlist/routes.js';

const BACKEND_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

export function createServices(deps: AppDeps) {
  const notifications = new NotificationService(deps.db, deps.push, deps.logger);
  const orders = new OrderService({
    db: deps.db,
    payments: deps.payments,
    notifications,
    pricing: pricingFromEnv(deps.env),
    paymentWindowMinutes: deps.env.PAYMENT_WINDOW_MINUTES,
    logger: deps.logger,
  });
  return { notifications, orders };
}

export function createApp(deps: AppDeps, services = createServices(deps)) {
  const app = express();
  app.disable('x-powered-by');
  app.set('trust proxy', 1); // behind Render/other proxies: correct client IPs in logs

  app.use(
    pinoHttp({
      logger: deps.logger,
      genReqId: (req, res) => {
        const id = (req.headers['x-request-id'] as string) || randomUUID();
        res.setHeader('X-Request-Id', id);
        return id;
      },
      autoLogging: { ignore: (req) => req.url === '/health' },
      redact: ['req.headers.authorization'],
    }),
  );
  app.use(helmet({ crossOriginResourcePolicy: { policy: 'cross-origin' } }));
  const origins = deps.env.CORS_ORIGINS.split(',').map((s) => s.trim());
  app.use(cors({ origin: origins.includes('*') ? true : origins, exposedHeaders: ['X-Request-Id'] }));
  app.use(express.json({ limit: '100kb' }));

  // Static files: uploaded product images and bundled seed images.
  app.use('/uploads', express.static(path.resolve(BACKEND_ROOT, deps.env.UPLOAD_DIR), { maxAge: '7d', immutable: true }));
  app.use('/static', express.static(path.join(BACKEND_ROOT, 'public'), { maxAge: '7d' }));

  app.get('/health', async (_req, res) => {
    await deps.db.query('SELECT 1');
    res.json({ status: 'ok', payment_provider: deps.payments.name, push_provider: deps.push.name });
  });

  const api = Router();
  // Public catalogue — browsing does not require an account.
  api.use(catalogRouter(deps));

  // Authentication: everything below requires a verified Firebase ID token.
  api.use(authenticate(deps.db, deps.tokenVerifier));
  api.use(usersRouter(deps), notificationsRouter(deps));

  // Authorization: role guards scoped to path prefixes, checked before any handler runs.
  api.use(['/cart', '/wishlist', '/addresses', '/orders', '/payments', '/simulated-gateway'], requireRole('customer'));
  api.use('/merchant', requireRole('merchant'));
  api.use(
    cartRouter(deps),
    wishlistRouter(deps),
    addressesRouter(deps),
    ordersRouter(deps, services.orders),
    merchantRouter(deps, services.orders),
  );

  app.use('/api/v1', api);
  app.use(notFoundHandler);
  app.use(errorHandler);
  return app;
}
