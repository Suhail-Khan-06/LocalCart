import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/tokens.dart';
import '../../auth/application/session.dart';
import '../../merchant/presentation/store_settings_card.dart';

/// Profile + settings for both roles.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(maybeCurrentUserProvider);
    if (user == null) return const Scaffold(); // signing out: the router is about to redirect
    final initials = (user.displayName?.trim().isNotEmpty ?? false)
        ? user.displayName!.trim().split(RegExp(r'\s+')).take(2).map((p) => p[0].toUpperCase()).join()
        : '?';

    Future<void> confirmSignOut() async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Sign out?'),
          content: const Text('You can sign back in any time.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sign out')),
          ],
        ),
      );
      if (ok == true) await ref.read(sessionProvider.notifier).signOut();
    }

    return Scaffold(
      appBar: AppBar(title: Text(user.isMerchant ? 'Store' : 'Account')),
      body: ListView(
        padding: const EdgeInsets.all(Space.md),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(Space.md),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: AppColors.brandSoft,
                    child: Text(initials, style: AppText.headline.copyWith(color: AppColors.brandDark)),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(user.displayName ?? 'LocalCart user', style: AppText.headline),
                        const SizedBox(height: 2),
                        Text(user.email ?? '', style: AppText.small),
                        if (user.isMerchant) ...[
                          const SizedBox(height: Space.xxs),
                          Text(user.merchant!.name, style: AppText.label.copyWith(color: AppColors.brand)),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Space.md),
          if (!user.isMerchant)
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.location_on_outlined),
                    title: const Text('Saved addresses'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/addresses'),
                  ),
                  const Divider(indent: Space.md, endIndent: Space.md),
                  ListTile(
                    leading: const Icon(Icons.favorite_border_rounded),
                    title: const Text('Wishlist'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/wishlist'),
                  ),
                  const Divider(indent: Space.md, endIndent: Space.md),
                  ListTile(
                    leading: const Icon(Icons.notifications_none_rounded),
                    title: const Text('Notifications'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/notifications'),
                  ),
                ],
              ),
            ),
          if (user.isMerchant) ...[const StoreSettingsCard(), const SizedBox(height: Space.md)],
          if (!user.isMerchant) const SizedBox(height: Space.md),
          Card(
            child: ListTile(
              leading: const Icon(Icons.logout_rounded, color: AppColors.danger),
              title: Text('Sign out', style: AppText.bodyStrong.copyWith(color: AppColors.danger)),
              onTap: confirmSignOut,
            ),
          ),
          const SizedBox(height: Space.xl),
          Center(
            child: Text(
              'LocalCart 1.0 · ${AppConfig.useAuthEmulator ? 'local emulator' : 'cloud'} · API ${AppConfig.apiBaseUrl}',
              style: AppText.caption,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
