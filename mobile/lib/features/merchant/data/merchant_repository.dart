import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../../core/utils/json.dart';
import '../../catalog/domain/catalog_models.dart';
import '../../orders/domain/order.dart';
import '../domain/merchant_models.dart';

/// Merchant endpoints. The server scopes every call to the signed-in merchant's own store.
class MerchantRepository {
  MerchantRepository(this._api);
  final ApiClient _api;

  Json _data(Json res) => asJson(res['data']);

  Future<MerchantAnalytics> analytics({int days = 7}) async =>
      MerchantAnalytics.fromJson(_data(await _api.get<Json>('/merchant/analytics', query: {'days': days})));

  Future<MerchantStore> store() async => MerchantStore.fromJson(_data(await _api.get<Json>('/merchant/store')));

  Future<MerchantStore> updateStore(Map<String, Object?> patch) async =>
      MerchantStore.fromJson(_data(await _api.patch<Json>('/merchant/store', body: patch)));

  /// [status]: "active" | "completed" | "cancelled" or a single order status.
  Future<Paged<OrderSummary>> orders({String? status, int page = 1}) async => Paged.fromJson(
    await _api.get<Json>('/merchant/orders', query: {'status': status, 'page': page, 'limit': 20}),
    OrderSummary.fromJson,
  );

  Future<OrderDetail> order(String id) async =>
      OrderDetail.fromJson(_data(await _api.get<Json>('/merchant/orders/$id')));

  /// The server validates the transition against the order state machine (409 if not allowed).
  Future<OrderDetail> transition(String id, OrderStatus to, {String? note}) async => OrderDetail.fromJson(
    _data(
      await _api.post<Json>(
        '/merchant/orders/$id/status',
        body: {'status': to.api, if (note != null && note.trim().isNotEmpty) 'note': note.trim()},
      ),
    ),
  );

  Future<Paged<Product>> products(MerchantProductQuery q, {int page = 1}) async =>
      Paged.fromJson(await _api.get<Json>('/merchant/products', query: q.toQuery(page: page)), Product.fromJson);

  Future<Product> product(String id) async => Product.fromJson(_data(await _api.get<Json>('/merchant/products/$id')));

  Future<Product> createProduct(Map<String, Object?> fields) async =>
      Product.fromJson(_data(await _api.post<Json>('/merchant/products', body: fields)));

  Future<Product> updateProduct(String id, Map<String, Object?> fields) async =>
      Product.fromJson(_data(await _api.patch<Json>('/merchant/products/$id', body: fields)));

  /// Stock changes go through a dedicated endpoint that applies them atomically in SQL.
  Future<Product> setStock(String id, int quantity) async => Product.fromJson(
    _data(
      await _api.post<Json>(
        '/merchant/products/$id/stock',
        body: {'mode': 'set', 'quantity': quantity, 'reason': 'Manual count'},
      ),
    ),
  );

  Future<Product> uploadImage(String id, String filePath) async {
    final form = FormData.fromMap({'image': await MultipartFile.fromFile(filePath)});
    return Product.fromJson(_data(await _api.post<Json>('/merchant/products/$id/images', body: form)));
  }

  Future<Product> deleteImage(String id, String imageId) async =>
      Product.fromJson(_data(await _api.delete<Json>('/merchant/products/$id/images/$imageId')));
}

final merchantRepositoryProvider = Provider<MerchantRepository>(
  (ref) => MerchantRepository(ref.watch(apiClientProvider)),
);
