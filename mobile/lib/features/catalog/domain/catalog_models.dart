import '../../../core/utils/json.dart';

class Category {
  const Category({required this.id, required this.slug, required this.name, required this.icon});
  final int id;
  final String slug;
  final String name;
  final String icon;

  factory Category.fromJson(Json j) =>
      Category(id: j['id'] as int, slug: j['slug'] as String, name: j['name'] as String, icon: j['icon'] as String? ?? 'category');
}

/// A merchant's store as shown to customers.
class Store {
  const Store({
    required this.id,
    required this.name,
    required this.slug,
    required this.addressLine,
    required this.city,
    required this.latitude,
    required this.longitude,
    required this.deliveryRadiusKm,
    required this.avgPrepMinutes,
    required this.isOpen,
    required this.productCount,
    this.description,
    this.phone,
    this.pincode,
    this.coverImageUrl,
    this.distanceKm,
    this.deliversToLocation,
  });

  final String id;
  final String name;
  final String slug;
  final String? description;
  final String? phone;
  final String addressLine;
  final String city;
  final String? pincode;
  final double latitude;
  final double longitude;
  final double deliveryRadiusKm;
  final int avgPrepMinutes;
  final String? coverImageUrl;
  final bool isOpen;
  final int productCount;
  final double? distanceKm;
  final bool? deliversToLocation;

  /// Rough delivery estimate: prep time + ~4 min per km.
  int get etaMinutes => avgPrepMinutes + ((distanceKm ?? 2) * 4).round();

  factory Store.fromJson(Json j) => Store(
    id: j['id'] as String,
    name: j['name'] as String,
    slug: j['slug'] as String,
    description: j['description'] as String?,
    phone: j['phone'] as String?,
    addressLine: j['address_line'] as String,
    city: j['city'] as String,
    pincode: j['pincode'] as String?,
    latitude: asDouble(j['latitude'])!,
    longitude: asDouble(j['longitude'])!,
    deliveryRadiusKm: asDouble(j['delivery_radius_km'])!,
    avgPrepMinutes: j['avg_prep_minutes'] as int? ?? 20,
    coverImageUrl: j['cover_image_url'] as String?,
    isOpen: j['is_open'] as bool? ?? true,
    productCount: (j['product_count'] as num?)?.toInt() ?? 0,
    distanceKm: asDouble(j['distance_km']),
    deliversToLocation: j['delivers_to_location'] as bool?,
  );
}

class StoreRef {
  const StoreRef({required this.id, required this.name, required this.isOpen});
  final String id;
  final String name;
  final bool isOpen;
  factory StoreRef.fromJson(Json j) => StoreRef(id: j['id'] as String, name: j['name'] as String, isOpen: j['is_open'] as bool? ?? true);
}

class ProductImage {
  const ProductImage({required this.id, required this.url});
  final String id;
  final String url;
  factory ProductImage.fromJson(Json j) => ProductImage(id: j['id'] as String, url: j['url'] as String);
}

class Product {
  const Product({
    required this.id,
    required this.store,
    required this.categoryId,
    required this.categoryName,
    required this.categorySlug,
    required this.name,
    required this.description,
    required this.unitLabel,
    required this.pricePaise,
    required this.mrpPaise,
    required this.discountPercent,
    required this.stockQuantity,
    required this.lowStockThreshold,
    required this.maxPerOrder,
    required this.isActive,
    required this.isFeatured,
    required this.images,
  });

  final String id;
  final StoreRef store;
  final int categoryId;
  final String categoryName;
  final String categorySlug;
  final String name;
  final String description;
  final String unitLabel;
  final int pricePaise;
  final int mrpPaise;
  final int discountPercent;
  final int stockQuantity;
  final int lowStockThreshold;
  final int maxPerOrder;
  final bool isActive;
  final bool isFeatured;
  final List<ProductImage> images;

  bool get inStock => stockQuantity > 0;
  bool get isLowStock => inStock && stockQuantity <= lowStockThreshold;
  String? get imageUrl => images.isEmpty ? null : images.first.url;
  /// Most a customer can put in the cart right now.
  int get purchasableLimit => stockQuantity < maxPerOrder ? stockQuantity : maxPerOrder;

  factory Product.fromJson(Json j) {
    final category = asJson(j['category']);
    return Product(
      id: j['id'] as String,
      store: StoreRef.fromJson(asJson(j['merchant'])),
      categoryId: category['id'] as int,
      categoryName: category['name'] as String,
      categorySlug: category['slug'] as String,
      name: j['name'] as String,
      description: j['description'] as String? ?? '',
      unitLabel: j['unit_label'] as String? ?? '',
      pricePaise: j['price_paise'] as int,
      mrpPaise: j['mrp_paise'] as int,
      discountPercent: j['discount_percent'] as int? ?? 0,
      stockQuantity: j['stock_quantity'] as int,
      lowStockThreshold: j['low_stock_threshold'] as int? ?? 5,
      maxPerOrder: j['max_per_order'] as int? ?? 10,
      isActive: j['is_active'] as bool? ?? true,
      isFeatured: j['is_featured'] as bool? ?? false,
      images: asJsonList(j['images']).map(ProductImage.fromJson).toList(),
    );
  }
}

enum ProductSort {
  popular('Popular'),
  priceAsc('Price: low to high'),
  priceDesc('Price: high to low'),
  discount('Biggest discount'),
  newest('Newest'),
  relevance('Best match');

  const ProductSort(this.label);
  final String label;

  String get apiValue => switch (this) {
    priceAsc => 'price_asc',
    priceDesc => 'price_desc',
    _ => name,
  };
}

/// Immutable product list query (used as a provider family key, so it implements ==).
class ProductQuery {
  const ProductQuery({this.storeId, this.category, this.search, this.sort = ProductSort.popular, this.inStockOnly = false, this.featuredOnly = false});

  final String? storeId;
  final String? category;
  final String? search;
  final ProductSort sort;
  final bool inStockOnly;
  final bool featuredOnly;

  Map<String, dynamic> toQuery({int page = 1, int limit = 20}) => {
    'merchant_id': storeId,
    'category': category,
    'q': search,
    'sort': sort.apiValue,
    if (inStockOnly) 'in_stock': 'true',
    if (featuredOnly) 'featured': 'true',
    'page': page,
    'limit': limit,
  };

  ProductQuery copyWith({String? storeId, String? Function()? category, String? search, ProductSort? sort, bool? inStockOnly}) => ProductQuery(
    storeId: storeId ?? this.storeId,
    category: category != null ? category() : this.category,
    search: search ?? this.search,
    sort: sort ?? this.sort,
    inStockOnly: inStockOnly ?? this.inStockOnly,
    featuredOnly: featuredOnly,
  );

  @override
  bool operator ==(Object other) =>
      other is ProductQuery &&
      other.storeId == storeId &&
      other.category == category &&
      other.search == search &&
      other.sort == sort &&
      other.inStockOnly == inStockOnly &&
      other.featuredOnly == featuredOnly;

  @override
  int get hashCode => Object.hash(storeId, category, search, sort, inStockOnly, featuredOnly);
}
