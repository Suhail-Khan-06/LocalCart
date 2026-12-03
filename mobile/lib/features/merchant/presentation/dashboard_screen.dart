import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/price.dart';
import '../../../core/widgets/states.dart';
import '../../notifications/presentation/notification_bell.dart';
import '../../orders/domain/order.dart';
import '../application/merchant_providers.dart';
import '../domain/merchant_models.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  int _days = 7;

  @override
  Widget build(BuildContext context) {
    final analytics = ref.watch(merchantAnalyticsProvider(_days));
    final store = ref.watch(merchantStoreProvider).value;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Dashboard'),
            if (store != null) Text(store.name, style: AppText.caption),
          ],
        ),
        actions: const [
          NotificationBell(route: '/merchant/notifications'),
          SizedBox(width: Space.xs),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(merchantStoreProvider);
          try {
            final _ = await ref.refresh(merchantAnalyticsProvider(_days).future);
          } catch (_) {
            // The error state is rendered by the body.
          }
        },
        child: analytics.when(
          skipLoadingOnReload: true,
          loading: () => const _DashboardSkeleton(),
          error: (e, _) => ListView(
            children: [ErrorView(error: e, onRetry: () => ref.invalidate(merchantAnalyticsProvider(_days)))],
          ),
          data: (a) => ListView(
            padding: const EdgeInsets.all(Space.md),
            children: [
              if (store != null) _StoreStatusCard(isOpen: store.isOpen),
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Expanded(
                    child: _KpiTile(
                      label: 'Revenue today',
                      value: formatPaise(a.todayRevenuePaise),
                      icon: Icons.currency_rupee_rounded,
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: _KpiTile(label: 'Orders today', value: '${a.todayOrders}', icon: Icons.receipt_long_rounded),
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              _OpenOrdersCard(analytics: a),
              const SizedBox(height: Space.sm),
              _RevenueCard(analytics: a, days: _days, onDays: (d) => setState(() => _days = d)),
              const SizedBox(height: Space.sm),
              _LowStockCard(items: a.lowStock),
              const SizedBox(height: Space.sm),
              _TopProductsCard(items: a.topProducts, days: a.rangeDays),
              const SizedBox(height: Space.xl),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoreStatusCard extends ConsumerWidget {
  const _StoreStatusCard({required this.isOpen});
  final bool isOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      color: isOpen ? AppColors.successSoft : AppColors.dangerSoft,
      child: SwitchListTile(
        key: const Key('store-open-switch'),
        value: isOpen,
        onChanged: (v) async {
          try {
            await ref.read(merchantStoreProvider.notifier).setOpen(v);
          } on ApiException catch (e) {
            if (context.mounted) showAppSnack(context, e.message, error: true);
          }
        },
        secondary: Icon(
          isOpen ? Icons.storefront_rounded : Icons.store_mall_directory_outlined,
          color: isOpen ? AppColors.success : AppColors.danger,
        ),
        title: Text(isOpen ? 'Store is open' : 'Store is closed', style: AppText.bodyStrong),
        subtitle: Text(isOpen ? 'Customers nearby can order now' : 'Hidden from new orders until you reopen'),
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: AppColors.brand),
            const SizedBox(height: Space.xs),
            Text(value, style: AppText.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(label, style: AppText.caption),
          ],
        ),
      ),
    );
  }
}

class _OpenOrdersCard extends StatelessWidget {
  const _OpenOrdersCard({required this.analytics});
  final MerchantAnalytics analytics;

  @override
  Widget build(BuildContext context) {
    final newOrders = analytics.openOrders[OrderStatus.placed] ?? 0;
    return Card(
      child: InkWell(
        borderRadius: Radii.card,
        onTap: () => context.go('/merchant/orders'),
        child: Padding(
          padding: const EdgeInsets.all(Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(child: Text('Open orders', style: AppText.headline)),
                  if (newOrders > 0)
                    Pill(label: '$newOrders new', color: AppColors.onAccent, background: AppColors.accent),
                  const Icon(Icons.chevron_right_rounded, color: AppColors.inkTertiary),
                ],
              ),
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  for (final e in analytics.openOrders.entries)
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            '${e.value}',
                            style: AppText.title.copyWith(color: e.value > 0 ? e.key.color : AppColors.inkTertiary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            e.key == OrderStatus.placed ? 'New' : e.key.label,
                            style: AppText.caption,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RevenueCard extends StatelessWidget {
  const _RevenueCard({required this.analytics, required this.days, required this.onDays});
  final MerchantAnalytics analytics;
  final int days;
  final ValueChanged<int> onDays;

  @override
  Widget build(BuildContext context) {
    final a = analytics;
    final peak = a.peakRevenuePaise == 0 ? 100 : a.peakRevenuePaise;
    final labelEvery = a.daily.length <= 7 ? 1 : (a.daily.length / 6).ceil();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: Text('Revenue', style: AppText.headline)),
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: const [
                    ButtonSegment(value: 7, label: Text('7d')),
                    ButtonSegment(value: 14, label: Text('14d')),
                    ButtonSegment(value: 30, label: Text('30d')),
                  ],
                  selected: {days},
                  onSelectionChanged: (s) => onDays(s.first),
                ),
              ],
            ),
            const SizedBox(height: Space.xs),
            Text(formatPaise(a.revenuePaise), style: AppText.display.copyWith(fontSize: 26)),
            Text(
              '${a.orders} orders · avg ${formatPaise(a.avgOrderPaise)} · ${a.cancelled} cancelled',
              style: AppText.small,
            ),
            const SizedBox(height: Space.md),
            SizedBox(
              height: 160,
              child: BarChart(
                BarChartData(
                  maxY: peak * 1.15,
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => AppColors.ink,
                      getTooltipItem: (group, _, rod, _) {
                        final d = a.daily[group.x];
                        return BarTooltipItem(
                          '${DateFormat('d MMM').format(d.date)}\n${formatPaise(d.revenuePaise)} · ${d.orders} orders',
                          AppText.caption.copyWith(color: Colors.white),
                        );
                      },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    leftTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    topTitles: const AxisTitles(),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 22,
                        getTitlesWidget: (value, meta) {
                          final i = value.toInt();
                          if (i % labelEvery != 0 || i >= a.daily.length) return const SizedBox.shrink();
                          final d = a.daily[i].date;
                          return SideTitleWidget(
                            meta: meta,
                            child: Text(
                              a.daily.length <= 7 ? DateFormat('E').format(d) : DateFormat('d/M').format(d),
                              style: AppText.caption,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: [
                    for (final (i, d) in a.daily.indexed)
                      BarChartGroupData(
                        x: i,
                        barRods: [
                          BarChartRodData(
                            toY: d.revenuePaise.toDouble(),
                            width: a.daily.length <= 7 ? 22 : (a.daily.length <= 14 ? 12 : 6),
                            color: i == a.daily.length - 1 ? AppColors.brand : AppColors.brand.withValues(alpha: 0.45),
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LowStockCard extends StatelessWidget {
  const _LowStockCard({required this.items});
  final List<LowStockItem> items;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.md, Space.md, Space.md, Space.xs),
            child: Row(
              children: [
                const Icon(Icons.inventory_2_outlined, size: 20, color: AppColors.warning),
                const SizedBox(width: Space.xs),
                const Expanded(child: Text('Low stock', style: AppText.headline)),
                TextButton(onPressed: () => context.go('/merchant/products'), child: const Text('Catalogue')),
              ],
            ),
          ),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.md),
              child: Text('Everything is well stocked.', style: AppText.small),
            )
          else
            for (final item in items)
              ListTile(
                dense: true,
                title: Text(item.name, style: AppText.bodyStrong),
                subtitle: Text(item.unitLabel),
                trailing: item.isOut
                    ? const Pill(label: 'Out of stock', color: AppColors.danger, background: AppColors.dangerSoft)
                    : Pill(label: '${item.stock} left', color: AppColors.warning, background: AppColors.warningSoft),
                onTap: () => context.push('/merchant/products/${item.id}/edit'),
              ),
          const SizedBox(height: Space.xs),
        ],
      ),
    );
  }
}

class _TopProductsCard extends StatelessWidget {
  const _TopProductsCard({required this.items, required this.days});
  final List<TopProduct> items;
  final int days;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Top sellers · last $days days', style: AppText.headline),
            const SizedBox(height: Space.xs),
            if (items.isEmpty) const Text('No sales in this period yet.', style: AppText.small),
            for (final (i, p) in items.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xxs),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text('${i + 1}', style: AppText.label.copyWith(color: AppColors.inkTertiary)),
                    ),
                    Expanded(
                      child: Text(p.name, style: AppText.body, overflow: TextOverflow.ellipsis),
                    ),
                    Text('${p.units} sold', style: AppText.small),
                    const SizedBox(width: Space.sm),
                    SizedBox(
                      width: 72,
                      child: Text(formatPaise(p.revenuePaise), style: AppText.label, textAlign: TextAlign.right),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(Space.md),
      children: const [
        Pulse(child: SkeletonBox(height: 72)),
        SizedBox(height: Space.sm),
        Row(
          children: [
            Expanded(child: Pulse(child: SkeletonBox(height: 96))),
            SizedBox(width: Space.sm),
            Expanded(child: Pulse(child: SkeletonBox(height: 96))),
          ],
        ),
        SizedBox(height: Space.sm),
        Pulse(child: SkeletonBox(height: 110)),
        SizedBox(height: Space.sm),
        Pulse(child: SkeletonBox(height: 260)),
      ],
    );
  }
}
