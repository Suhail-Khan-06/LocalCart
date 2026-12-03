import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';

/// Brand mark used on auth screens and the splash.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 44});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(size * 0.28)),
          child: Icon(Icons.storefront_rounded, color: Colors.white, size: size * 0.56),
        ),
        const SizedBox(width: Space.sm),
        Text('LocalCart', style: AppText.title.copyWith(fontSize: size * 0.5, letterSpacing: -0.8)),
      ],
    );
  }
}

class OrDivider extends StatelessWidget {
  const OrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        Expanded(child: Divider()),
        Padding(padding: EdgeInsets.symmetric(horizontal: Space.sm), child: Text('or', style: AppText.caption)),
        Expanded(child: Divider()),
      ],
    );
  }
}

/// Simple multi-colour "G" so we don't ship third-party logo assets.
class GoogleGlyph extends StatelessWidget {
  const GoogleGlyph({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.line)),
      child: const Text('G', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF4285F4))),
    );
  }
}

String? validateEmail(String? v) {
  final s = v?.trim() ?? '';
  if (s.isEmpty) return 'Enter your email';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s)) return 'Enter a valid email';
  return null;
}
