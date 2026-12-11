import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../l10n/app_strings.dart';
import '../models/car_model.dart';
import '../state/app_state.dart';
import '../utils/wire_colors.dart';
import 'brand_logo_avatar.dart';
import 'wire_capsule.dart';

class CarCard extends StatelessWidget {
  final CarModel car;
  final String brandLogoUrl;
  final ListViewDensity density;
  final bool showPhotos;
  final bool showWireColors;
  final String languageCode;
  final VoidCallback onTap;

  const CarCard({
    super.key,
    required this.car,
    this.brandLogoUrl = '',
    this.density = ListViewDensity.standard,
    this.showPhotos = true,
    this.showWireColors = true,
    this.languageCode = 'ru',
    required this.onTap,
  });

  List<({String label, WireField field})> get _wireEntries => [
        if (car.starter.isNotEmpty)
          (label: AppStrings.get(languageCode, 'short_starter'), field: car.starter),
        if (car.fuelPump.isNotEmpty)
          (label: AppStrings.get(languageCode, 'short_fuel_pump'), field: car.fuelPump),
        if (car.ignition.isNotEmpty)
          (label: AppStrings.get(languageCode, 'short_ignition'), field: car.ignition),
        if (car.plus.isNotEmpty) (label: '+', field: car.plus),
        if (car.minus.isNotEmpty) (label: '-', field: car.minus),
        if (car.canH.isNotEmpty) (label: 'CAN-H', field: car.canH),
        if (car.canL.isNotEmpty) (label: 'CAN-L', field: car.canL),
      ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final decoration = BoxDecoration(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(
        density == ListViewDensity.compact ? 14 : 18,
      ),
      border: Border.all(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : colors.outlineVariant.withValues(alpha: 0.35),
        width: 1,
      ),
      boxShadow: isDark
          ? null
          : [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.045),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
    );

    if (density == ListViewDensity.large) {
      return _buildLargeCard(context, decoration);
    }
    return _buildRowCard(context, decoration);
  }

  Widget _buildLargeCard(BuildContext context, BoxDecoration decoration) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final wires = _wireEntries;

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 6, 14, 8),
      decoration: decoration,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showPhotos)
              Stack(
                children: [
                  SizedBox(
                    height: 175,
                    width: double.infinity,
                    child: car.mainPhotoUrl.isNotEmpty
                        ? Hero(
                            tag: 'car-photo-${car.docId}',
                            child: CachedNetworkImage(
                              imageUrl: car.mainPhotoUrl,
                              memCacheWidth: 900,
                              fit: BoxFit.cover,
                              placeholder: (_, _) => Container(
                                color: colors.surfaceContainerHighest,
                                child: const Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                              errorWidget: (_, _, _) => _LargeLogoBanner(
                                brand: car.brand,
                                brandLogoUrl: brandLogoUrl,
                              ),
                            ),
                          )
                        : _LargeLogoBanner(
                            brand: car.brand,
                            brandLogoUrl: brandLogoUrl,
                          ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.45),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 10,
                    top: 10,
                    child: Row(
                      children: [
                        if (car.hasCanData) _OverlayPill(label: 'CAN', color: colors.primary),
                        if (car.isAutoPhoto) ...[
                          if (car.hasCanData) const SizedBox(width: 6),
                          _OverlayPill(
                            label: AppStrings.get(languageCode, 'auto_photo_short'),
                            color: Colors.black.withValues(alpha: 0.65),
                          ),
                        ],
                        if (car.allPhotos.length > 1) ...[
                          if (car.hasCanData) const SizedBox(width: 6),
                          _OverlayPill(
                            label: '${car.allPhotos.length} фото',
                            color: Colors.black.withValues(alpha: 0.65),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (car.year.isNotEmpty)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: _OverlayPill(
                        label: car.year,
                        color: Colors.black.withValues(alpha: 0.7),
                      ),
                    ),
                ],
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          '${car.brand} ${car.model}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                            height: 1.25,
                          ),
                          maxLines: 3,
                        ),
                      ),
                      if (!showPhotos && car.year.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        _YearBadge(year: car.year),
                      ],
                    ],
                  ),
                  if (car.side.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Icon(
                          Icons.place_rounded,
                          size: 15,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            AppStrings.translateWireText(languageCode, car.side.raw),
                            style: theme.textTheme.bodyMedium?.copyWith(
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
                  if (wires.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _WireChipsWrap(
                      wires: wires.take(4).toList(),
                      showWireColors: showWireColors,
                      languageCode: languageCode,
                    ),
                  ] else if (car.isIncomplete) ...[
                    const SizedBox(height: 8),
                    _IncompleteBadge(
                      label: AppStrings.get(languageCode, 'wires_not_filled'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRowCard(BuildContext context, BoxDecoration decoration) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final compact = density == ListViewDensity.compact;
    final wires = _wireEntries;

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 12, vertical: compact ? 3.5 : 5.5),
      decoration: decoration,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(compact ? 9 : 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showPhotos) ...[
                if (car.mainPhotoUrl.isNotEmpty)
                  Hero(
                    tag: 'car-photo-${car.docId}',
                    child: _CarThumbnail(
                      photoUrl: car.mainPhotoUrl,
                      photoCount: car.allPhotos.length,
                      brand: car.brand,
                      brandLogoUrl: brandLogoUrl,
                      size: compact ? 52 : 68,
                    ),
                  )
                else
                  _CarThumbnail(
                    photoUrl: car.mainPhotoUrl,
                    photoCount: car.allPhotos.length,
                    brand: car.brand,
                    brandLogoUrl: brandLogoUrl,
                    size: compact ? 52 : 68,
                  ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${car.brand} ${car.model}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: compact ? 14 : 15.5,
                        height: 1.25,
                      ),
                      maxLines: 3,
                    ),
                    if (car.year.isNotEmpty || car.hasCanData) ...[
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (car.year.isNotEmpty) _YearBadge(year: car.year),
                          if (car.hasCanData)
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
                      ),
                    ],
                    if (car.side.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.place_rounded,
                            size: 14,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              AppStrings.translateWireText(languageCode, car.side.raw),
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
                    if (wires.isNotEmpty) ...[
                      SizedBox(height: compact ? 4 : 6),
                      _WireChipsWrap(
                        wires: wires.take(compact ? 2 : 3).toList(),
                        showWireColors: showWireColors,
                        languageCode: languageCode,
                      ),
                    ] else if (car.isIncomplete) ...[
                      const SizedBox(height: 6),
                      _IncompleteBadge(
                        label: AppStrings.get(languageCode, 'wires_not_filled'),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WireChipsWrap extends StatelessWidget {
  final List<({String label, WireField field})> wires;
  final bool showWireColors;
  final String languageCode;

  const _WireChipsWrap({
    required this.wires,
    required this.showWireColors,
    this.languageCode = 'ru',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: wires.map((e) {
        final spec = showWireColors ? parseWireColorSpec(e.field.raw) : null;
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 195),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (spec != null) ...[
                  WireColorCapsule(spec: spec, width: 18, height: 8),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    '${e.label}: ${AppStrings.translateWireText(languageCode, e.field.raw)}',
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
    );
  }
}

class _YearBadge extends StatelessWidget {
  final String year;

  const _YearBadge({required this.year});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 110),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: colors.secondaryContainer,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          year,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSecondaryContainer,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _IncompleteBadge extends StatelessWidget {
  final String label;
  const _IncompleteBadge({this.label = 'Провода не заполнены'});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Colors.amber.shade700,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

class _OverlayPill extends StatelessWidget {
  final String label;
  final Color color;

  const _OverlayPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _LargeLogoBanner extends StatelessWidget {
  final String brand;
  final String brandLogoUrl;

  const _LargeLogoBanner({
    required this.brand,
    required this.brandLogoUrl,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.primaryContainer.withValues(alpha: 0.45),
            colors.surfaceContainerHighest,
          ],
        ),
      ),
      child: Center(
        child: BrandLogoAvatar(
          brand: brand,
          logoUrl: brandLogoUrl,
          size: 72,
          borderRadius: BorderRadius.circular(18),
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
            memCacheWidth: (size * 2.5).round(),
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
