import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/states.dart';
import '../../../core/widgets/text_input_dialog.dart';
import '../application/merchant_providers.dart';

/// Store settings shown on the merchant's Store tab: open/closed, prep time, delivery radius.
class StoreSettingsCard extends ConsumerWidget {
  const StoreSettingsCard({super.key});

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required String unit,
    required num current,
    required String field,
    required num min,
    required num max,
  }) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => TextInputDialog(
        title: title,
        initialValue: current is double && current % 1 != 0 ? current.toString() : current.toInt().toString(),
        keyboardType: TextInputType.numberWithOptions(decimal: field == 'delivery_radius_km'),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        suffixText: unit,
        helperText: 'Between $min and $max',
        confirmLabel: 'Save',
        validate: (v) {
          final n = num.tryParse(v);
          return n == null || n < min || n > max ? 'Enter a value between $min and $max' : null;
        },
      ),
    );
    if (text == null || !context.mounted) return;
    final parsed = num.parse(text);
    final num value = field == 'avg_prep_minutes' ? parsed.round() : parsed;
    try {
      await ref.read(merchantStoreProvider.notifier).save({field: value});
      if (context.mounted) showAppSnack(context, 'Store updated');
    } on ApiException catch (e) {
      if (context.mounted) showAppSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(merchantStoreProvider);
    final store = async.value;
    if (store == null) {
      return async.hasError
          ? ErrorView(error: async.error!, compact: true, onRetry: () => ref.invalidate(merchantStoreProvider))
          : const Card(
              child: Padding(
                padding: EdgeInsets.all(Space.lg),
                child: Center(child: CircularProgressIndicator()),
              ),
            );
    }
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            value: store.isOpen,
            onChanged: (v) async {
              try {
                await ref.read(merchantStoreProvider.notifier).setOpen(v);
              } on ApiException catch (e) {
                if (context.mounted) showAppSnack(context, e.message, error: true);
              }
            },
            secondary: const Icon(Icons.storefront_outlined),
            title: const Text('Accepting orders'),
            subtitle: Text(store.isOpen ? 'Open' : 'Closed'),
          ),
          const Divider(height: 1, indent: Space.md, endIndent: Space.md),
          ListTile(
            leading: const Icon(Icons.timer_outlined),
            title: const Text('Preparation time'),
            subtitle: Text('About ${store.avgPrepMinutes} min · used in delivery estimates'),
            trailing: const Icon(Icons.edit_outlined, size: 20),
            onTap: () => _edit(
              context,
              ref,
              title: 'Preparation time',
              unit: 'min',
              current: store.avgPrepMinutes,
              field: 'avg_prep_minutes',
              min: 5,
              max: 180,
            ),
          ),
          const Divider(height: 1, indent: Space.md, endIndent: Space.md),
          ListTile(
            leading: const Icon(Icons.radar_outlined),
            title: const Text('Delivery radius'),
            subtitle: Text('${store.deliveryRadiusKm} km from ${store.addressLine}'),
            trailing: const Icon(Icons.edit_outlined, size: 20),
            onTap: () => _edit(
              context,
              ref,
              title: 'Delivery radius',
              unit: 'km',
              current: store.deliveryRadiusKm,
              field: 'delivery_radius_km',
              min: 0.5,
              max: 30,
            ),
          ),
        ],
      ),
    );
  }
}
