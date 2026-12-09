import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../models/car_model.dart';
import '../utils/wire_colors.dart';
import 'brand_logo_avatar.dart';
import 'wire_capsule.dart';

class CarCard extends StatelessWidget {
  final CarModel car;
  final String brandLogoUrl;
  final bool compact;
  final VoidCallback onTap;

  const CarCard({
    super.key,
    required this.car,
    this.brandLogoUrl = '',
    this.compact = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final wireEntries = <({String label, WireField field})>[
      if (car.starter.isNotEmpty) (label: 'Ст', field: car.starter),
      if (car.fuelPump.isNotEmpty) (label: 'Бн', field: car.fuelPump),
      if (car.ignition.isNotEmpty) (label: 'Заж', field: car.ignition),
      if (car.plus.isNotEmpty) (label: '+', field: car.plus),
      if (car.minus.isNotEmpty) (label: '-', field: car.minus),
      if (car.canH.isNotEmpty) (label: 'CAN-H', field: car.canH),
      if (car.canL.isNotEmpty) (label: 'CAN-L', field: car.canL),
    ];

    return Card(
      margin: EdgeInsets.symmetric(horizontal: 12, vertical: compact ? 3 : 5),
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(compact ? 12 : 16),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(compact ? 12 : 16),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(compact ? 8 : 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CarThumbnail(
                photoUrl: car.mainPhotoUrl,
                photoCount: car.allPhotos.length,
                brand: car.brand,
                brandLogoUrl: brandLogoUrl,
                size: compact ? 54 : 68,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text(
                            '${car.brand} ${car.model}',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (car.hasCanData) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'CAN',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onPrimaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                        if (car.year.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            flex: 0,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 92),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.secondaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  car.year,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.onSecondaryContainer,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (car.side.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.place_outlined,
                            size: 14,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              car.side.raw,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (wireEntries.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: wireEntries.take(3).map((e) {
                          final spec = parseWireColorSpec(e.field.raw);
                          return ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 195),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHighest
                                    .withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (spec != null) ...[
                                    WireColorCapsule(
                                      spec: spec,
                                      width: 18,
                                      height: 8,
                                    ),
                                    const SizedBox(width: 5),
                                  ],
                                  Flexible(
                                    child: Text(
                                      '${e.label}: ${e.field.raw}',
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ] else if (car.isIncomplete) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Провода не заполнены',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.amber.shade700,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CarThumbnail extends StatelessWidget {
  final String photoUrl;
  final int photoCount;
  final String brand;
  final String brandLogoUrl;
  final double size;

  const _CarThumbnail({
    required this.photoUrl,
    required this.photoCount,
    required this.brand,
    required this.brandLogoUrl,
    this.size = 68,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (photoUrl.trim().isEmpty) {
      return BrandLogoAvatar(
        brand: brand,
        logoUrl: brandLogoUrl,
        size: size,
        borderRadius: BorderRadius.circular(12),
      );
    }

    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: CachedNetworkImage(
            imageUrl: photoUrl,
            width: size,
            height: size,
            fit: BoxFit.cover,
            placeholder: (_, _) => Container(
              width: size,
              height: size,
              color: colors.surfaceContainerHighest,
              child: const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
            errorWidget: (_, _, _) => BrandLogoAvatar(
              brand: brand,
              logoUrl: brandLogoUrl,
              size: size,
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        if (photoCount > 1)
          Positioned(
            right: 4,
            bottom: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '$photoCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
