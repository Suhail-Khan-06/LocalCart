import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../theme/tokens.dart';

/// Resolves server-relative image paths ("/static/...", "/uploads/...") against the API origin.
String? resolveImageUrl(String? url) {
  if (url == null || url.isEmpty) return null;
  if (url.startsWith('http://') || url.startsWith('https://')) return url;
  return '${AppConfig.apiBaseUrl}$url';
}

/// Cached product/store image with a calm placeholder and graceful failure.
class AppImage extends StatelessWidget {
  const AppImage({super.key, required this.url, this.fit = BoxFit.cover, this.placeholderIcon = Icons.shopping_basket_outlined, this.borderRadius});

  final String? url;
  final BoxFit fit;
  final IconData placeholderIcon;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final resolved = resolveImageUrl(url);
    final placeholder = ColoredBox(
      color: AppColors.surfaceMuted,
      child: Center(child: Icon(placeholderIcon, color: AppColors.inkTertiary, size: 28)),
    );
    final Widget image = resolved == null
        ? placeholder
        : CachedNetworkImage(
            imageUrl: resolved,
            fit: fit,
            fadeInDuration: const Duration(milliseconds: 150),
            placeholder: (_, _) => const ColoredBox(color: AppColors.surfaceMuted),
            errorWidget: (_, _, _) => placeholder,
          );
    return borderRadius == null ? image : ClipRRect(borderRadius: borderRadius!, child: image);
  }
}
