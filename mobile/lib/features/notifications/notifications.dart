import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../core/utils/json.dart';
import '../auth/application/session.dart';

class AppNotification {
  const AppNotification({required this.id, required this.type, required this.title, required this.body, required this.data, required this.createdAt, this.readAt});

  final String id;
  final String type; // order_status | merchant_order | low_stock
  final String title;
  final String body;
  final Json data;
  final DateTime createdAt;
  final DateTime? readAt;

  bool get isRead => readAt != null;
  String? get orderId => data['order_id'] as String?;

  AppNotification markedRead() =>
      AppNotification(id: id, type: type, title: title, body: body, data: data, createdAt: createdAt, readAt: readAt ?? DateTime.now());

  factory AppNotification.fromJson(Json j) => AppNotification(
    id: j['id'] as String,
    type: j['type'] as String,
    title: j['title'] as String,
    body: j['body'] as String,
    data: j['data'] is Map ? asJson(j['data']) : const {},
    createdAt: asDate(j['created_at'])!,
    readAt: asDate(j['read_at']),
  );
}

class NotificationFeed {
  const NotificationFeed({required this.items, required this.unreadCount, required this.total});
  final List<AppNotification> items;
  final int unreadCount;
  final int total;
}

class NotificationRepository {
  NotificationRepository(this._api);
  final ApiClient _api;

  Future<NotificationFeed> list({int limit = 50}) async {
    final res = await _api.get<Json>('/notifications', query: {'limit': limit});
    return NotificationFeed(
      items: asJsonList(res['data']).map(AppNotification.fromJson).toList(),
      unreadCount: (res['unread_count'] as num?)?.toInt() ?? 0,
      total: (res['total'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> markRead(String id) => _api.post<Object?>('/notifications/$id/read');
  Future<void> markAllRead() => _api.post<Object?>('/notifications/read-all');
}

final notificationRepositoryProvider = Provider((ref) => NotificationRepository(ref.watch(apiClientProvider)));

class NotificationsNotifier extends AsyncNotifier<NotificationFeed> {
  @override
  Future<NotificationFeed> build() async {
    if (ref.watch(sessionUserIdProvider) == null) return const NotificationFeed(items: [], unreadCount: 0, total: 0);
    return ref.watch(notificationRepositoryProvider).list();
  }

  Future<void> refresh() async => state = AsyncData(await ref.read(notificationRepositoryProvider).list());

  Future<void> markRead(AppNotification n) async {
    final feed = state.value;
    if (feed == null || n.isRead) return;
    state = AsyncData(NotificationFeed(
      items: [for (final i in feed.items) i.id == n.id ? i.markedRead() : i],
      unreadCount: (feed.unreadCount - 1).clamp(0, feed.total),
      total: feed.total,
    ));
    await ref.read(notificationRepositoryProvider).markRead(n.id);
  }

  Future<void> markAllRead() async {
    final feed = state.value;
    if (feed == null) return;
    state = AsyncData(NotificationFeed(items: [for (final i in feed.items) i.markedRead()], unreadCount: 0, total: feed.total));
    await ref.read(notificationRepositoryProvider).markAllRead();
  }
}

final notificationsProvider = AsyncNotifierProvider<NotificationsNotifier, NotificationFeed>(NotificationsNotifier.new);

final unreadNotificationCountProvider = Provider<int>((ref) => ref.watch(notificationsProvider).value?.unreadCount ?? 0);
