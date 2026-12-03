import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/states.dart';
import '../application/address_providers.dart';
import '../domain/address.dart';

IconData addressIcon(String label) => switch (label.toLowerCase()) {
  'home' => Icons.home_outlined,
  'work' || 'office' => Icons.work_outline_rounded,
  _ => Icons.location_on_outlined,
};

/// Bottom sheet to choose the default delivery address (used by Home and Checkout).
/// Returns the chosen address, or null if dismissed.
Future<Address?> showAddressPicker(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<Address>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => Consumer(
      builder: (context, ref, _) {
        final async = ref.watch(addressesProvider);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.xs),
                  child: Text('Deliver to', style: AppText.title),
                ),
                Flexible(
                  child: async.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.all(Space.xl),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (e, _) => ErrorView(error: e, compact: true, onRetry: () => ref.invalidate(addressesProvider)),
                    data: (list) => RadioGroup<String>(
                      groupValue: list.where((x) => x.isDefault).firstOrNull?.id,
                      onChanged: (id) async {
                        final a = list.firstWhere((x) => x.id == id);
                        try {
                          if (!a.isDefault) await ref.read(addressesProvider.notifier).makeDefault(a.id!);
                          if (sheetContext.mounted) Navigator.pop(sheetContext, a);
                        } on ApiException catch (e) {
                          if (sheetContext.mounted) showAppSnack(sheetContext, e.message, error: true);
                        }
                      },
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final a in list)
                            RadioListTile<String>(
                              value: a.id!,
                              secondary: Icon(addressIcon(a.label), color: AppColors.inkSecondary),
                              title: Text(a.label, style: AppText.bodyStrong),
                              subtitle: Text(a.fullLine, maxLines: 2, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.add_rounded, color: AppColors.brand),
                  title: Text('Add new address', style: AppText.bodyStrong.copyWith(color: AppColors.brand)),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.push('/addresses/new');
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
