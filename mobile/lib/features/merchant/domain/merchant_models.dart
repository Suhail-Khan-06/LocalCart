import '../../../core/utils/json.dart';
import '../../orders/domain/order.dart';

class DailyPoint {
  const DailyPoint({required this.date, required this.revenuePaise, required this.orders});
  final DateTime date;
  final int revenuePaise;
  final int orders;

  factory DailyPoint.fromJson(Json j) => DailyPoint(
    date: DateTime.parse(j['date'] as String),
    revenuePaise: j['revenue_paise'] as int,
    orders: j['orders'] as int,
  );
}

class TopProduct {
  const TopProduct({required this.productId, required this.name, required this.units, required this.revenuePaise});
  final String productId;
  final String name;
  final int units;
  final int revenuePaise;

  factory TopProduct.fromJson(Json j) => TopProduct(
    productId: j['product_id'] as String,
    name: j['name'] as String,
    units: (j['units'] as num).toInt(),
    revenuePaise: (j['revenue_paise'] as num).toInt(),
  );
}

class LowStockItem {
  const LowStockItem({
    required this.id,
    required this.name,
    required this.unitLabel,
    required this.stock,
    required this.threshold,
  });
  final String id;
  final String name;
  final String unitLabel;
  final int stock;
  final int threshold;

  bool get isOut => stock == 0;

  factory LowStockItem.fromJson(Json j) => LowStockItem(
    id: j['id'] as String,
    name: j['name'] as String,
    unitLabel: j['unit_label'] as String? ?? '',
    stock: j['stock_quantity'] as int,
    threshold: j['low_stock_threshold'] as int,
  );
}

/// Store dashboard numbers. Revenue counts paid orders that were not cancelled (computed in SQL).
class MerchantAnalytics {
  const MerchantAnalytics({
    required this.rangeDays,
    required this.revenuePaise,
    required this.orders,
    required this.avgOrderPaise,
    required this.cancelled,
    required this.todayRevenuePaise,
    required this.todayOrders,
    required this.daily,
    required this.topProducts,
    required this.openOrders,
    required this.lowStock,
  });

  final int rangeDays;
  final int revenuePaise;
  final int orders;
  final int avgOrderPaise;
  final int cancelled;
  final int todayRevenuePaise;
  final int todayOrders;
  final List<DailyPoint> daily;
  final List<TopProduct> topProducts;
  final Map<OrderStatus, int> openOrders;
  final List<LowStockItem> lowStock;

  int get openOrderCount => openOrders.values.fold(0, (a, b) => a + b);
  int get peakRevenuePaise => daily.fold(0, (m, d) => d.revenuePaise > m ? d.revenuePaise : m);

  factory MerchantAnalytics.fromJson(Json j) {
    final summary = asJson(j['summary']);
    final today = asJson(j['today']);
    final open = asJson(j['open_orders']);
    return MerchantAnalytics(
      rangeDays: j['range_days'] as int,
      revenuePaise: (summary['revenue_paise'] as num).toInt(),
      orders: (summary['orders'] as num).toInt(),
      avgOrderPaise: (summary['avg_order_paise'] as num).toInt(),
      cancelled: (summary['cancelled'] as num).toInt(),
      todayRevenuePaise: (today['revenue_paise'] as num).toInt(),
      todayOrders: (today['orders'] as num).toInt(),
      daily: asJsonList(j['daily']).map(DailyPoint.fromJson).toList(),
      topProducts: asJsonList(j['top_products']).map(TopProduct.fromJson).toList(),
      openOrders: {
        for (final s in [OrderStatus.placed, OrderStatus.accepted, OrderStatus.packed, OrderStatus.outForDelivery])
          s: (open[s.api] as num?)?.toInt() ?? 0,
      },
      lowStock: asJsonList(j['low_stock']).map(LowStockItem.fromJson).toList(),
    );
  }
}

class MerchantStore {
  const MerchantStore({
    required this.id,
    required this.name,
    required this.addressLine,
    required this.isOpen,
    required this.deliveryRadiusKm,
    required this.avgPrepMinutes,
    required this.productCount,
    this.description,
    this.phone,
  });

  final String id;
  final String name;
  final String? description;
  final String? phone;
  final String addressLine;
  final bool isOpen;
  final double deliveryRadiusKm;
  final int avgPrepMinutes;
  final int productCount;

  MerchantStore copyWith({bool? isOpen}) => MerchantStore(
    id: id,
    name: name,
    description: description,
    phone: phone,
    addressLine: addressLine,
    isOpen: isOpen ?? this.isOpen,
    deliveryRadiusKm: deliveryRadiusKm,
    avgPrepMinutes: avgPrepMinutes,
    productCount: productCount,
  );

  factory MerchantStore.fromJson(Json j) => MerchantStore(
    id: j['id'] as String,
    name: j['name'] as String,
    description: j['description'] as String?,
    phone: j['phone'] as String?,
    addressLine: j['address_line'] as String? ?? '',
    isOpen: j['is_open'] as bool? ?? true,
    deliveryRadiusKm: asDouble(j['delivery_radius_km']) ?? 5,
    avgPrepMinutes: j['avg_prep_minutes'] as int? ?? 20,
    productCount: (j['product_count'] as num?)?.toInt() ?? 0,
  );
}

enum StockFilter {
  all('All'),
  lowStock('Low stock'),
  outOfStock('Out of stock'),
  inactive('Hidden');

  const StockFilter(this.label);
  final String label;

  String get apiValue => switch (this) {
    all => 'all',
    lowStock => 'low_stock',
    outOfStock => 'out_of_stock',
    inactive => 'inactive',
  };
}

/// Merchant catalogue query; a provider family key, so it implements ==.
class MerchantProductQuery {
  const MerchantProductQuery({this.search = '', this.filter = StockFilter.all});
  final String search;
  final StockFilter filter;

  Map<String, dynamic> toQuery({int page = 1, int limit = 30}) => {
    if (search.isNotEmpty) 'q': search,
    'status': filter.apiValue,
    'page': page,
    'limit': limit,
  };

  @override
  bool operator ==(Object other) => other is MerchantProductQuery && other.search == search && other.filter == filter;

  @override
  int get hashCode => Object.hash(search, filter);
}
