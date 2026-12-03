import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import '../utils/formatters.dart';

/// Selling price with optional struck-through MRP.
class PriceTag extends StatelessWidget {
  const PriceTag({super.key, required this.pricePaise, this.mrpPaise, this.large = false});

  final int pricePaise;
  final int? mrpPaise;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final showMrp = mrpPaise != null && mrpPaise! > pricePaise;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: Space.xxs + 2,
      children: [
        Text(formatPaise(pricePaise), style: large ? AppText.price.copyWith(fontSize: 22, height: 1.2) : AppText.price),
        if (showMrp)
          Padding(
            padding: const EdgeInsets.only(bottom: 1),
            child: Text(
              formatPaise(mrpPaise!),
              style: AppText.caption.copyWith(
                decoration: TextDecoration.lineThrough,
                color: AppColors.inkTertiary,
                fontSize: large ? 14 : 12,
              ),
            ),
          ),
      ],
    );
  }
}

/// Small saffron badge, e.g. "18% OFF".
class DiscountBadge extends StatelessWidget {
  const DiscountBadge({super.key, required this.percent});
  final int percent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(4)),
      child: Text('$percent% OFF', style: AppText.overline.copyWith(color: AppColors.onAccent, letterSpacing: 0.2)),
    );
  }
}

/// Compact pill for statuses and flags.
class Pill extends StatelessWidget {
  const Pill({super.key, required this.label, required this.color, required this.background, this.icon});
  final String label;
  final Color color;
  final Color background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: 3),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(Radii.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 3)],
          Text(label, style: AppText.caption.copyWith(color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
