import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/session.dart';
import '../data/address_repository.dart';
import '../domain/address.dart';

class AddressesNotifier extends AsyncNotifier<List<Address>> {
  AddressRepository get _repo => ref.read(addressRepositoryProvider);

  @override
  Future<List<Address>> build() async {
    if (ref.watch(sessionUserIdProvider) == null) return const [];
    return ref.watch(addressRepositoryProvider).list();
  }

  Future<Address> save(Address address) async {
    final saved = address.id == null ? await _repo.create(address) : await _repo.update(address.id!, address);
    state = AsyncData(await _repo.list());
    return saved;
  }

  Future<void> makeDefault(String id) async {
    await _repo.makeDefault(id);
    state = AsyncData(await _repo.list());
  }

  Future<void> delete(String id) async {
    await _repo.delete(id);
    state = AsyncData(await _repo.list());
  }
}

final addressesProvider = AsyncNotifierProvider<AddressesNotifier, List<Address>>(AddressesNotifier.new);

final defaultAddressProvider = Provider<Address?>((ref) {
  final list = ref.watch(addressesProvider).value ?? const [];
  return list.where((a) => a.isDefault).firstOrNull ?? list.firstOrNull;
});
