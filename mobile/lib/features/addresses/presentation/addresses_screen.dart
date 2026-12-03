import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/price.dart';
import '../../../core/widgets/states.dart';
import '../application/address_providers.dart';
import '../domain/address.dart';
import 'address_picker.dart';

class AddressesScreen extends ConsumerWidget {
  const AddressesScreen({super.key});

  Future<void> _delete(BuildContext context, WidgetRef ref, Address a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete address?'),
        content: Text('${a.label} · ${a.shortLine}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(addressesProvider.notifier).delete(a.id!);
    } on ApiException catch (e) {
      if (context.mounted) showAppSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(addressesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Saved addresses')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/addresses/new'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add address'),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(addressesProvider)),
        data: (list) => list.isEmpty
            ? EmptyState(
                icon: Icons.location_off_outlined,
                title: 'No saved addresses',
                message: 'Add one to see stores that deliver to you.',
                actionLabel: 'Add address',
                action: () => context.push('/addresses/new'),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(Space.md, Space.md, Space.md, 96),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: Space.sm),
                itemBuilder: (_, i) {
                  final a = list[i];
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.xs, Space.sm),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(padding: const EdgeInsets.only(top: 2), child: Icon(addressIcon(a.label), color: AppColors.brand)),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  Text(a.label, style: AppText.headline),
                                  if (a.isDefault) ...[
                                    const SizedBox(width: Space.xs),
                                    const Pill(label: 'Default', color: AppColors.brand, background: AppColors.brandSoft),
                                  ],
                                ]),
                                const SizedBox(height: 4),
                                Text(a.fullLine, style: AppText.small),
                                const SizedBox(height: 4),
                                Text('${a.recipientName} · ${a.phone}', style: AppText.caption),
                              ],
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Address actions',
                            onSelected: (v) async {
                              switch (v) {
                                case 'edit':
                                  await context.push('/addresses/${a.id}/edit', extra: a);
                                case 'default':
                                  try {
                                    await ref.read(addressesProvider.notifier).makeDefault(a.id!);
                                  } on ApiException catch (e) {
                                    if (context.mounted) showAppSnack(context, e.message, error: true);
                                  }
                                case 'delete':
                                  await _delete(context, ref, a);
                              }
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(value: 'edit', child: Text('Edit')),
                              if (!a.isDefault) const PopupMenuItem(value: 'default', child: Text('Set as default')),
                              const PopupMenuItem(value: 'delete', child: Text('Delete')),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
