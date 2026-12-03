import 'package:material_ui/material_ui.dart';

import '../network/api_exception.dart';
import '../theme/tokens.dart';

/// Centered illustration-free empty state: icon, title, message and optional action.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action, this.actionLabel});

  final IconData icon;
  final String title;
  final String? message;
  final VoidCallback? action;
  final String? actionLabel;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(color: AppColors.brandSoft, shape: BoxShape.circle),
              child: Icon(icon, color: AppColors.brand, size: 30),
            ),
            const SizedBox(height: Space.md),
            Text(title, style: AppText.headline, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: Space.xxs),
              Text(message!, style: AppText.small, textAlign: TextAlign.center),
            ],
            if (action != null && actionLabel != null) ...[
              const SizedBox(height: Space.md),
              FilledButton(onPressed: action, style: FilledButton.styleFrom(minimumSize: const Size(140, 44)), child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Error state with a retry button. Shows a connectivity-specific icon for network failures.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry, this.compact = false});

  final Object error;
  final VoidCallback? onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isNetwork = error is ApiException && (error as ApiException).isNetwork;
    if (compact) {
      return Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Row(
          children: [
            Icon(isNetwork ? Icons.wifi_off_rounded : Icons.error_outline_rounded, color: AppColors.danger, size: 20),
            const SizedBox(width: Space.xs),
            Expanded(child: Text(errorMessage(error), style: AppText.small)),
            if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      );
    }
    return EmptyState(
      icon: isNetwork ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
      title: isNetwork ? 'You\'re offline' : 'Something went wrong',
      message: errorMessage(error),
      action: onRetry,
      actionLabel: 'Try again',
    );
  }
}

/// Neutral placeholder block used to build skeleton loaders that match the final layout.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 14, this.radius = Radii.sm});
  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(radius)),
    );
  }
}

/// Gently pulses its child — a lightweight alternative to shimmer.
class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.child});
  final Widget child;

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: Tween(begin: 0.55, end: 1.0).animate(_c), child: widget.child);
}

void showAppSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppColors.danger : AppColors.ink,
        duration: Duration(seconds: error ? 4 : 2),
      ),
    );
}

/// Makes an empty state pull-to-refreshable: [RefreshIndicator] needs a scrollable child,
/// and a plain [EmptyState] is not one. Fills the viewport so the content stays centred.
class ScrollableEmpty extends StatelessWidget {
  const ScrollableEmpty({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Center(child: child),
          ),
        ),
      );
}
