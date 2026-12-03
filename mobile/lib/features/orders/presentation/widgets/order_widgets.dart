import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/tokens.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_image.dart';
import '../../../../core/widgets/osm_map.dart';
import '../../../../core/widgets/price.dart';
import '../../domain/order.dart';

class OrderStatusPill extends StatelessWidget {
  const OrderStatusPill({super.key, required this.status});
  final OrderStatus status;

  @override
  Widget build(BuildContext context) => Pill(label: status.label, color: status.color, background: status.background, icon: status.icon);
}

/// Card for order lists (customer and merchant).
class OrderSummaryCard extends StatelessWidget {
  const OrderSummaryCard({super.key, required this.order, required this.onTap, this.showCustomer = false});
  final OrderSummary order;
  final VoidCallback onTap;
  final bool showCustomer;

  @override
  Widget build(BuildContext context) {
    final title = showCustomer ? (order.customerName ?? 'Customer') : order.storeName;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(title, style: AppText.headline, overflow: TextOverflow.ellipsis)),
                  OrderStatusPill(status: order.status),
                ],
              ),
              const SizedBox(height: 4),
              Text('${order.orderNumber} · ${formatRelativeDateTime(order.placedAt ?? order.createdAt)}', style: AppText.caption),
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  for (final url in order.previewImages.take(4))
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: SizedBox(width: 40, height: 40, child: AppImage(url: url, borderRadius: BorderRadius.circular(6))),
                    ),
                  if (order.itemCount > 4) Text('+${order.itemCount - 4}', style: AppText.caption),
                  const Spacer(),
                  Text(formatPaise(order.totalPaise), style: AppText.price),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Vertical tracking timeline: placed → accepted → packed → out for delivery → delivered.
class OrderTimeline extends StatelessWidget {
  const OrderTimeline({super.key, required this.order});
  final OrderDetail order;

  @override
  Widget build(BuildContext context) {
    final status = order.status;
    if (status == OrderStatus.cancelled || status == OrderStatus.expired) {
      final at = order.timeOf(status);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(status.icon, color: status.color),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(status == OrderStatus.expired ? 'Payment window expired' : 'Order cancelled', style: AppText.bodyStrong),
                if (order.cancelReason != null) Text(order.cancelReason!, style: AppText.small),
                if (at != null) Text(formatRelativeDateTime(at), style: AppText.caption),
              ],
            ),
          ),
        ],
      );
    }

    final steps = OrderStatus.fulfilmentSteps;
    final currentIndex = status == OrderStatus.pendingPayment ? -1 : steps.indexOf(status);
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          _TimelineStep(
            label: steps[i].label,
            time: order.timeOf(steps[i]),
            icon: steps[i].icon,
            done: i <= currentIndex,
            current: i == currentIndex,
            isLast: i == steps.length - 1,
          ),
      ],
    );
  }
}

class _TimelineStep extends StatelessWidget {
  const _TimelineStep({required this.label, required this.icon, required this.done, required this.current, required this.isLast, this.time});
  final String label;
  final IconData icon;
  final bool done;
  final bool current;
  final bool isLast;
  final DateTime? time;

  @override
  Widget build(BuildContext context) {
    final color = done ? AppColors.brand : AppColors.line;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 32,
            child: Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: done ? AppColors.brand : AppColors.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 2),
                    boxShadow: current ? [BoxShadow(color: AppColors.brand.withValues(alpha: 0.25), blurRadius: 0, spreadRadius: 4)] : null,
                  ),
                  child: Icon(done ? (current ? icon : Icons.check_rounded) : icon, size: 15, color: done ? Colors.white : AppColors.inkTertiary),
                ),
                if (!isLast) Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 2), color: color)),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 4, bottom: isLast ? 0 : Space.lg),
              child: Row(
                children: [
                  Expanded(
                    child: Text(label, style: done ? AppText.bodyStrong : AppText.body.copyWith(color: AppColors.inkTertiary)),
                  ),
                  if (time != null) Text(formatTime(time!), style: AppText.caption),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Line items of an order (snapshot at purchase time).
class OrderItemsList extends StatelessWidget {
  const OrderItemsList({super.key, required this.items});
  final List<OrderItem> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final i in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                SizedBox(width: 44, height: 44, child: AppImage(url: i.imageUrl, borderRadius: BorderRadius.circular(6))),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(i.productName, style: AppText.label, maxLines: 2, overflow: TextOverflow.ellipsis),
                      Text('${i.quantity} × ${formatPaise(i.unitPricePaise)} · ${i.unitLabel}', style: AppText.caption),
                    ],
                  ),
                ),
                Text(formatPaise(i.lineTotalPaise), style: AppText.label),
              ],
            ),
          ),
      ],
    );
  }
}

/// Store-to-door map for an order in progress (hidden if either point lacks coordinates).
class OrderDeliveryMap extends StatelessWidget {
  const OrderDeliveryMap({super.key, required this.order});
  final OrderDetail order;

  @override
  Widget build(BuildContext context) {
    final storeLat = order.store.latitude, storeLng = order.store.longitude;
    final lat = (order.deliveryAddress['latitude'] as num?)?.toDouble();
    final lng = (order.deliveryAddress['longitude'] as num?)?.toDouble();
    if (order.status.isTerminal || storeLat == null || storeLng == null || lat == null || lng == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: DeliveryMap(store: LatLng(storeLat, storeLng), destination: LatLng(lat, lng)),
    );
  }
}
