import type { Logger } from 'pino';
import type { OrderService } from '../modules/orders/order-service.js';

/**
 * Periodically expires unpaid orders and returns their reserved stock.
 * In-process timer: fine for a single instance. With several instances it is
 * still safe — `FOR UPDATE SKIP LOCKED` means two sweepers never process the same order.
 */
export function startReservationSweeper(orders: OrderService, logger: Logger, intervalMs = 60_000) {
  let running = false;
  const tick = async () => {
    if (running) return;
    running = true;
    try {
      let expired: number;
      do {
        expired = await orders.expireStaleOrders(50);
        if (expired) logger.info({ expired }, 'expired unpaid orders and released stock');
      } while (expired === 50);
    } catch (err) {
      logger.error({ err }, 'reservation sweeper failed');
    } finally {
      running = false;
    }
  };
  const timer = setInterval(tick, intervalMs);
  timer.unref();
  void tick();
  return () => clearInterval(timer);
}
