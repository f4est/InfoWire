import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Displays a brand emblem on a high-contrast light backdrop so dark logos
/// (Changan, Geely, Jetour, Kia, etc.) remain sharp in both dark and light themes.
class BrandLogoAvatar extends StatelessWidget {
  final String brand;
  final String logoUrl;
  final double size;
  final BorderRadius? borderRadius;

  const BrandLogoAvatar({
    super.key,
    required this.brand,
    required this.logoUrl,
    this.size = 36,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final letter = brand.isNotEmpty ? brand[0].toUpperCase() : '?';

    // Always use a soft light surface behind logos so dark emblems stay visible
    final backdropColor = isDark ? const Color(0xFFF1F5F9) : Colors.white;
    final shape = borderRadius != null ? BoxShape.rectangle : BoxShape.circle;

    Widget fallback() => Center(
          child: Text(
            letter,
            style: TextStyle(
              color: const Color(0xFF1E293B),
              fontWeight: FontWeight.w700,
              fontSize: size * 0.42,
            ),
          ),
        );

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backdropColor,
        shape: shape,
        borderRadius: borderRadius,
        border: isDark
            ? null
            : Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.4),
                width: 0.8,
              ),
      ),
      clipBehavior: Clip.antiAlias,
      padding: EdgeInsets.all(size * 0.14),
      child: logoUrl.trim().isEmpty
          ? fallback()
          : CachedNetworkImage(
              imageUrl: logoUrl,
              memCacheWidth: (size * 2.5).round(),
              fit: BoxFit.contain,
              placeholder: (_, _) => fallback(),
              errorWidget: (_, _, _) => fallback(),
            ),
    );
  }
}
