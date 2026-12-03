import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/states.dart';
import '../../auth/application/session.dart';
import '../notifications.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    // Always show fresh data when the screen opens.
    Future.microtask(() => ref.invalidate(notificationsProvider));
  }

  IconData _icon(AppNotification n) => switch (n.data['status']) {
    'delivered' => Icons.check_circle_outline_rounded,
    'out_for_delivery' => Icons.delivery_dining_rounded,
    'packed' => Icons.inventory_2_outlined,
    'cancelled' || 'expired' => Icons.cancel_outlined,
    _ => n.type == 'low_stock' ? Icons.warning_amber_rounded : Icons.receipt_long_outlined,
  };

  void _open(AppNotification n) {
    ref.read(notificationsProvider.notifier).markRead(n).ignore();
    final orderId = n.orderId;
    if (orderId == null) return;
    final isMerchant = ref.read(currentUserProvider).isMerchant;
    context.push(isMerchant ? '/merchant/orders/$orderId' : '/orders/$orderId');
  }

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(notificationsProvider);
    final hasUnread = (feed.value?.unreadCount ?? 0) > 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (hasUnread)
            TextButton(onPressed: () => ref.read(notificationsProvider.notifier).markAllRead(), child: const Text('Mark all read')),
        ],
      ),
      body: feed.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(notificationsProvider)),
        data: (f) => f.items.isEmpty
            ? const EmptyState(icon: Icons.notifications_none_rounded, title: 'No notifications yet', message: 'Order updates will show up here.')
            : RefreshIndicator(
                onRefresh: () => ref.read(notificationsProvider.notifier).refresh(),
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: Space.xs),
                  itemCount: f.items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
                  itemBuilder: (_, i) {
                    final n = f.items[i];
                    return ListTile(
                      onTap: () => _open(n),
                      tileColor: n.isRead ? null : AppColors.brandSoft.withValues(alpha: 0.5),
                      leading: CircleAvatar(
                        backgroundColor: n.isRead ? AppColors.surfaceMuted : AppColors.brandSoft,
                        child: Icon(_icon(n), color: n.isRead ? AppColors.inkSecondary : AppColors.brand, size: 22),
                      ),
                      title: Text(n.title, style: n.isRead ? AppText.body : AppText.bodyStrong),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 2),
                          Text(n.body, style: AppText.small),
                          const SizedBox(height: 4),
                          Text(formatRelativeDateTime(n.createdAt), style: AppText.caption.copyWith(color: AppColors.inkTertiary)),
                        ],
                      ),
                      isThreeLine: true,
                    );
                  },
                ),
              ),
      ),
    );
  }
}
