import 'package:material_ui/material_ui.dart';

/// LocalCart design tokens. Every screen uses these instead of ad-hoc values,
/// which keeps colour, spacing and type consistent across the app.
abstract final class AppColors {
  // Brand — a deep basil green (fresh, local, trustworthy) with a saffron accent.
  static const brand = Color(0xFF0E7C66);
  static const brandDark = Color(0xFF0A5C4C);
  static const brandSoft = Color(0xFFE6F3EF);
  static const accent = Color(0xFFF5A524);
  static const accentSoft = Color(0xFFFFF4DE);
  static const onAccent = Color(0xFF3D2800);

  // Neutrals
  static const ink = Color(0xFF101418);
  static const inkSecondary = Color(0xFF5B6570);
  static const inkTertiary = Color(0xFF8C96A0);
  static const line = Color(0xFFE3E7EA);
  static const divider = Color(0xFFEEF0F2);
  static const background = Color(0xFFF6F7F8);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceMuted = Color(0xFFF1F3F5);

  // Semantic
  static const success = Color(0xFF12805C);
  static const successSoft = Color(0xFFE7F6EF);
  static const warning = Color(0xFFA35F00);
  static const warningSoft = Color(0xFFFFF3E0);
  static const danger = Color(0xFFC92A2A);
  static const dangerSoft = Color(0xFFFDECEC);
  static const info = Color(0xFF1D5FD1);
  static const infoSoft = Color(0xFFEAF1FF);
}

/// 4-point spacing scale.
abstract final class Space {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 20.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

abstract final class Radii {
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const pill = 999.0;
  static final card = BorderRadius.circular(md);
  static final button = BorderRadius.circular(10);
}

/// Type scale (Inter). Tabular figures for prices so digits line up.
abstract final class AppText {
  static const _family = 'Inter';
  static const display = TextStyle(fontFamily: _family, fontSize: 26, height: 32 / 26, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: AppColors.ink);
  static const title = TextStyle(fontFamily: _family, fontSize: 20, height: 26 / 20, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: AppColors.ink);
  static const headline = TextStyle(fontFamily: _family, fontSize: 16, height: 22 / 16, fontWeight: FontWeight.w600, letterSpacing: -0.2, color: AppColors.ink);
  static const body = TextStyle(fontFamily: _family, fontSize: 15, height: 21 / 15, fontWeight: FontWeight.w400, color: AppColors.ink);
  static const bodyStrong = TextStyle(fontFamily: _family, fontSize: 15, height: 21 / 15, fontWeight: FontWeight.w600, color: AppColors.ink);
  static const small = TextStyle(fontFamily: _family, fontSize: 13, height: 18 / 13, fontWeight: FontWeight.w400, color: AppColors.inkSecondary);
  static const label = TextStyle(fontFamily: _family, fontSize: 13, height: 18 / 13, fontWeight: FontWeight.w600, color: AppColors.ink);
  static const caption = TextStyle(fontFamily: _family, fontSize: 12, height: 16 / 12, fontWeight: FontWeight.w500, color: AppColors.inkSecondary);
  static const overline = TextStyle(fontFamily: _family, fontSize: 11, height: 14 / 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.inkTertiary);
  static const price = TextStyle(fontFamily: _family, fontSize: 16, height: 20 / 16, fontWeight: FontWeight.w700, color: AppColors.ink, fontFeatures: [FontFeature.tabularFigures()]);
}
