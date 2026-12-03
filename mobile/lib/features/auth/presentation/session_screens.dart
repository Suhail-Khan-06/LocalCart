import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/states.dart';
import '../application/session.dart';
import 'auth_widgets.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.surface,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BrandMark(size: 52),
            SizedBox(height: Space.xl),
            SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)),
          ],
        ),
      ),
    );
  }
}

/// Signed in with Firebase, but the LocalCart API could not be reached.
class SessionErrorScreen extends ConsumerWidget {
  const SessionErrorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(
            children: [
              Expanded(child: ErrorView(error: session.error ?? 'Unknown error')),
              PrimaryButton(label: 'Try again', loading: session.isLoading, onPressed: () => ref.read(sessionProvider.notifier).reload()),
              const SizedBox(height: Space.sm),
              SecondaryButton(label: 'Sign out', onPressed: () => ref.read(sessionProvider.notifier).signOut()),
            ],
          ),
        ),
      ),
    );
  }
}
