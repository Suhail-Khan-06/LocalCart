import type { NewNotification } from '../notifications/notification-service.js';
import type { LockedOrder } from './order-service.js';
import type { Actor, OrderStatus } from './state-machine.js';

const rupees = (paise: number) => `₹${(paise / 100).toLocaleString('en-IN', { maximumFractionDigits: 2 })}`;

/** Human-readable notifications for each status change, addressed to the party that did NOT make it. */
export function notificationsForTransition(
  order: LockedOrder,
  from: OrderStatus,
  to: OrderStatus,
  actor: Actor,
  refunded: boolean,
): NewNotification[] {
  const data = { order_id: order.id, order_number: order.order_number, status: to };
  const toCustomer = (title: string, body: string): NewNotification => ({
    userId: order.customer_id,
    type: 'order_status',
    title,
    body,
    data,
  });
  const toMerchant = (title: string, body: string): NewNotification => ({
    userId: order.merchant_owner_id,
    type: 'merchant_order',
    title,
    body,
    data,
  });
  const refundNote = refunded ? ' Your payment will be refunded.' : '';

  switch (to) {
    case 'placed':
      return [
        toCustomer('Order placed', `${order.merchant_name} has received order ${order.order_number}.`),
        toMerchant(`New order ${order.order_number}`, `${order.item_count} item(s) · ${rupees(order.total_paise)}. Accept it to start packing.`),
      ];
    case 'accepted':
      return [toCustomer('Order accepted', `${order.merchant_name} is preparing your order ${order.order_number}.`)];
    case 'packed':
      return [toCustomer('Order packed', `Your order ${order.order_number} is packed and will be dispatched shortly.`)];
    case 'out_for_delivery':
      return [toCustomer('Out for delivery', `Your order ${order.order_number} is on the way.`)];
    case 'delivered':
      return [toCustomer('Delivered', `Order ${order.order_number} was delivered. Enjoy!`)];
    case 'expired':
      return [toCustomer('Payment window expired', `Order ${order.order_number} was not paid in time and has been cancelled.`)];
    case 'cancelled':
      if (actor === 'merchant') {
        return [toCustomer('Order cancelled by store', `${order.merchant_name} could not fulfil ${order.order_number}.${refundNote}`)];
      }
      // Only tell the merchant about orders they could see (i.e. paid ones).
      return from === 'pending_payment'
        ? []
        : [toMerchant(`Order ${order.order_number} cancelled`, 'The customer cancelled this order. Reserved stock has been restored.')];
    default:
      return [];
  }
}
