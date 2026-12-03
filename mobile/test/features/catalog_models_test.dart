import 'package:flutter_test/flutter_test.dart';
import 'package:localcart/features/catalog/domain/catalog_models.dart';

import '../fixtures/fixtures.dart';

void main() {
  group('Product.fromJson (captured API response)', () {
    final product = Product.fromJson(fixtureData('product'));

    test('parses money as integer paise and nested store/category', () {
      expect(product.name, 'Thick Curd');
      expect(product.pricePaise, 4500);
      expect(product.mrpPaise, 5000);
      expect(product.discountPercent, 10);
      expect(product.store.name, 'FreshMart Koramangala');
      expect(product.categorySlug, 'dairy-eggs');
      expect(product.images, isEmpty);
      expect(product.imageUrl, isNull);
    });

    test('derives stock state from quantity and threshold', () {
      expect(product.inStock, isTrue);
      expect(product.isLowStock, isFalse); // 19 in stock, threshold 5
      expect(product.purchasableLimit, 10); // capped by max_per_order
    });
  });

  test('purchasableLimit is capped by stock when stock is below max_per_order', () {
    final json = fixtureData('product')
      ..['stock_quantity'] = 3
      ..['max_per_order'] = 10;
    final p = Product.fromJson(json);
    expect(p.purchasableLimit, 3);
    expect(p.isLowStock, isTrue);
  });

  test('out of stock products are neither in stock nor "low stock"', () {
    final p = Product.fromJson(fixtureData('product')..['stock_quantity'] = 0);
    expect(p.inStock, isFalse);
    expect(p.isLowStock, isFalse);
    expect(p.purchasableLimit, 0);
  });

  group('ProductQuery', () {
    test('equal queries are equal and hash alike (safe as a provider family key)', () {
      const a = ProductQuery(storeId: 's1', search: 'milk', sort: ProductSort.priceAsc, inStockOnly: true);
      const b = ProductQuery(storeId: 's1', search: 'milk', sort: ProductSort.priceAsc, inStockOnly: true);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == const ProductQuery(storeId: 's1', search: 'milk', sort: ProductSort.priceAsc), isFalse);
    });

    test('toQuery maps sort to the API value and only sends enabled flags', () {
      const q = ProductQuery(storeId: 's1', sort: ProductSort.priceDesc, inStockOnly: true);
      final params = q.toQuery(page: 2, limit: 10);
      expect(params['sort'], 'price_desc');
      expect(params['in_stock'], 'true');
      expect(params.containsKey('featured'), isFalse);
      expect(params['page'], 2);
      expect(params['limit'], 10);
    });

    test('copyWith can clear the category explicitly', () {
      const q = ProductQuery(category: 'dairy-eggs');
      expect(q.copyWith(category: () => null).category, isNull);
      expect(q.copyWith(search: 'x').category, 'dairy-eggs');
    });
  });
}
