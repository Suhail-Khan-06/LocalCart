import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../../core/utils/json.dart';
import '../domain/address.dart';

class AddressRepository {
  AddressRepository(this._api);
  final ApiClient _api;

  Future<List<Address>> list() async => asJsonList((await _api.get<Json>('/addresses'))['data']).map(Address.fromJson).toList();

  Future<Address> create(Address a) async => Address.fromJson(asJson((await _api.post<Json>('/addresses', body: a.toJson()))['data']));

  Future<Address> update(String id, Address a) async {
    final body = a.toJson();
    // A default address is replaced by choosing another one, never "un-set".
    if (body['is_default'] == false) body.remove('is_default');
    return Address.fromJson(asJson((await _api.patch<Json>('/addresses/$id', body: body))['data']));
  }

  Future<void> makeDefault(String id) => _api.patch<Json>('/addresses/$id', body: {'is_default': true});

  Future<void> delete(String id) => _api.delete<Object?>('/addresses/$id');
}

final addressRepositoryProvider = Provider((ref) => AddressRepository(ref.watch(apiClientProvider)));
