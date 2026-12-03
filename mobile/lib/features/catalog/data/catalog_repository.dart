import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../../core/utils/json.dart';
import '../domain/catalog_models.dart';

class CatalogRepository {
  CatalogRepository(this._api);
  final ApiClient _api;

  Future<List<Category>> categories() async {
    final res = await _api.get<Json>('/categories');
    return asJsonList(res['data']).map(Category.fromJson).toList();
  }

  Future<List<Store>> stores({double? lat, double? lng}) async {
    final res = await _api.get<Json>('/merchants', query: {'lat': lat, 'lng': lng});
    return asJsonList(res['data']).map(Store.fromJson).toList();
  }

  Future<Store> store(String id) async => Store.fromJson(asJson((await _api.get<Json>('/merchants/$id'))['data']));

  Future<Paged<Product>> products(ProductQuery query, {int page = 1, int limit = 20}) async {
    final res = await _api.get<Json>('/products', query: query.toQuery(page: page, limit: limit));
    return Paged.fromJson(res, Product.fromJson);
  }

  Future<Product> product(String id) async => Product.fromJson(asJson((await _api.get<Json>('/products/$id'))['data']));
}

final catalogRepositoryProvider = Provider((ref) => CatalogRepository(ref.watch(apiClientProvider)));
