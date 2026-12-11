import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../l10n/app_strings.dart';
import '../models/car_model.dart';
import '../state/app_state.dart';
import '../utils/wire_colors.dart';
import '../widgets/security_watermark.dart';
import '../widgets/wire_capsule.dart';
import 'model_form_screen.dart';

class ModelDetailScreen extends StatefulWidget {
  final AppState appState;
  final CarModel car;
  final bool readOnlyPreview;

  const ModelDetailScreen({
    super.key,
    required this.appState,
    required this.car,
    this.readOnlyPreview = false,
  });

  @override
  State<ModelDetailScreen> createState() => _ModelDetailScreenState();
}

class _ModelDetailScreenState extends State<ModelDetailScreen> {
  // 0 = Основные провода, 1 = Подключение CAN
  int _wireTabIndex = 0;
  int _photoPageIndex = 0;

  @override
  void initState() {
    super.initState();
    if (!widget.readOnlyPreview) {
      widget.appState.recordCardView(widget.car.displayTitle);
    }
  }

  void _switchWireTab(int nextIndex) {
    if (nextIndex == _wireTabIndex || nextIndex < 0 || nextIndex > 2) return;
    setState(() => _wireTabIndex = nextIndex);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final current = widget.appState.allModels.firstWhere(
          (m) => m.docId == widget.car.docId,
          orElse: () => widget.car,
        );
        final colors = Theme.of(context).colorScheme;
        final user = widget.appState.currentUser;
        final perms = widget.appState.permissions;
        final canEdit = !widget.readOnlyPreview &&
            ((user?.isAdminOrAbove ?? false) ||
                perms.canDirectEdit ||
                perms.canProposeEdit);
        final canDelete = !widget.readOnlyPreview &&
            ((user?.isAdminOrAbove ?? false) || perms.canDeleteCar);

        final canCopy = (user?.isAdminOrAbove ?? false) || perms.canCopyData;

        return Scaffold(
          body: ExcludeSemantics(
            excluding: !canCopy,
            child: SecurityWatermark(
              login: user?.login ?? '',
              enabled: widget.appState.effectiveWatermarkEnabled,
              child: CustomScrollView(
                slivers: [
                  SliverAppBar(
                    pinned: true,
                    expandedHeight: current.hasMainPhoto ? 250 : null,
                    backgroundColor: current.hasMainPhoto
                        ? colors.surfaceContainerLow
                        : colors.surface,
                    foregroundColor: current.hasMainPhoto
                        ? Colors.white
                        : colors.onSurface,
                    title: Text(
                      current.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    actions: [
                      if (canEdit)
                        IconButton(
                          tooltip: 'Редактировать',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ModelFormScreen(
                                  appState: widget.appState,
                                  existingCar: current,
                                ),
                              ),
                            );
                          },
                        ),
                      if (canDelete)
                        IconButton(
                          tooltip: 'Удалить',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _confirmDelete(context, current),
                        ),
                    ],
                    flexibleSpace: current.hasMainPhoto
                        ? FlexibleSpaceBar(
                            background: Stack(
                              fit: StackFit.expand,
                              children: [
                                PageView.builder(
                                  itemCount: current.allPhotos.length,
                                  onPageChanged: (p) =>
                                      setState(() => _photoPageIndex = p),
                                  itemBuilder: (_, idx) {
                                    final url = current.allPhotos[idx];
                                    final img = CachedNetworkImage(
                                      imageUrl: url,
                                      memCacheWidth: 1080,
                                      fit: BoxFit.cover,
                                      placeholder: (_, _) => Container(
                                        color: colors.surfaceContainerHighest,
                                        child: const Center(
                                          child: CircularProgressIndicator(),
                                        ),
                                      ),
                                      errorWidget: (_, _, _) => Container(
                                        color: colors.surfaceContainerHighest,
                                        child: const Center(
                                          child: Text(
                                            'Не удалось загрузить фото',
                                          ),
                                        ),
                                      ),
                                    );
                                    return GestureDetector(
                                      onTap: () => _openFullScreenGallery(
                                        context,
                                        current.allPhotos,
                                        initialIndex: idx,
                                        title: current.displayTitle,
                                      ),
                                      child: idx == 0
                                          ? Hero(
                                              tag:
                                                  'car-photo-${current.docId}',
                                              child: img,
                                            )
                                          : img,
                                    );
                                  },
                                ),
                                IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.black.withValues(alpha: 0.55),
                                          Colors.transparent,
                                          Colors.black.withValues(alpha: 0.55),
                                        ],
                                        stops: const [0.0, 0.45, 1.0],
                                      ),
                                    ),
                                  ),
                                ),
                                if (current.allPhotos.length > 1)
                                  Positioned(
                                    right: 12,
                                    bottom: 12,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.black.withValues(alpha: 0.65),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        '${_photoPageIndex + 1} / ${current.allPhotos.length}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (current.isAutoPhoto)
                                  Positioned(
                                    left: 12,
                                    bottom: 12,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.black.withValues(alpha: 0.65),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Text(
                                        'Автофото (из сети)',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  )
                                else if (_photoPageIndex == 0 &&
                                    current.allPhotos.length > 1)
                                  Positioned(
                                    left: 12,
                                    bottom: 12,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.black.withValues(alpha: 0.65),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.star,
                                            size: 13,
                                            color: Colors.amber,
                                          ),
                                          SizedBox(width: 4),
                                          Text(
                                            'Главное',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          )
                        : null,
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                    sliver: SliverList.list(
                      children: [
                        Text(
                          '${current.brand} ${current.model}',
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                fontSize: 21,
                                height: 1.22,
                                letterSpacing: -0.3,
                              ),
                        ),
                        if (current.year.isNotEmpty ||
                            current.hasCanData ||
                            current.hasStarlineData) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (current.year.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: colors.outlineVariant.withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.calendar_today_rounded,
                                        size: 13.5,
                                        color: colors.primary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        current.year,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: colors.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (current.hasCanData || current.hasStarlineData)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.primaryContainer,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    current.hasStarlineData ? 'CAN / StarLine' : 'CAN',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: colors.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        if (current.side.isNotEmpty) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primaryContainer
                                  .withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: colors.primary.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: colors.primary
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    Icons.place_rounded,
                                    size: 20,
                                    color: colors.primary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.appState.tr('side_location'),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: colors.onPrimaryContainer
                                              .withValues(alpha: 0.75),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        AppStrings.translateWireText(
                                          widget.appState.languageCode,
                                          current.side.raw,
                                        ),
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w700,
                                          color: colors.onPrimaryContainer,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        // Swipeable wires block (Main <-> CAN <-> StarLine)
                        _WireCategorySwitcher(
                          selectedIndex: _wireTabIndex,
                          hasCanData: current.hasCanData,
                          hasStarlineData: current.hasStarlineData,
                          mainLabel: widget.appState.tr('tab_main_wires'),
                          onChanged: _switchWireTab,
                        ),
                        const SizedBox(height: 10),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onHorizontalDragEnd: (details) {
                            final vx = details.primaryVelocity ?? 0;
                            if (vx < -180 && _wireTabIndex < 2) {
                              _switchWireTab(_wireTabIndex + 1);
                            } else if (vx > 180 && _wireTabIndex > 0) {
                              _switchWireTab(_wireTabIndex - 1);
                            }
                          },
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: switch (_wireTabIndex) {
                              0 => Column(
                                  key: const ValueKey<int>(0),
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    ..._buildWireCards(context, [
                                      (
                                        title: widget.appState.tr('wire_starter'),
                                        icon: Icons.bolt_outlined,
                                        field: current.starter,
                                      ),
                                      (
                                        title: widget.appState.tr('wire_fuel_pump'),
                                        icon: Icons.local_gas_station_outlined,
                                        field: current.fuelPump,
                                      ),
                                      (
                                        title: widget.appState.tr('wire_ignition'),
                                        icon: Icons.key_outlined,
                                        field: current.ignition,
                                      ),
                                      (
                                        title: widget.appState.tr('wire_plus'),
                                        icon: Icons.add_circle_outline,
                                        field: current.plus,
                                      ),
                                      (
                                        title: widget.appState.tr('wire_minus'),
                                        icon: Icons.remove_circle_outline,
                                        field: current.minus,
                                      ),
                                    ]),
                                    if (current.mainBy.isNotEmpty ||
                                        (user?.isAdminOrAbove ?? false))
                                      _SectionAuthorBadge(
                                        author: current.mainBy,
                                        isAdmin: user?.isAdminOrAbove ?? false,
                                        onEdit: () => _editSectionAuthor(
                                          context,
                                          current,
                                          isCan: false,
                                        ),
                                      ),
                                  ],
                                ),
                              1 => Builder(
                                  key: const ValueKey<int>(1),
                                  builder: (context) {
                                    final canPhotos =
                                        _extractCanTabPhotos(current);
                                    final mainCanPhoto =
                                        canPhotos.mainPhoto.isNotEmpty
                                            ? canPhotos.mainPhoto
                                            : current.mainPhotoUrl;
                                    WireField withCanPhoto(
                                      WireField f,
                                      String fallbackPhoto,
                                    ) =>
                                        f.isEmpty ||
                                                f.hasPhoto ||
                                                fallbackPhoto.isEmpty
                                            ? f
                                            : WireField(
                                                raw: f.raw,
                                                normalized: f.normalized,
                                                variants: f.variants,
                                                photoUrl: fallbackPhoto,
                                              );

                                    return Column(
                                      children: [
                                        if (mainCanPhoto.isNotEmpty)
                                          _CanMainPhotoCard(
                                            photoUrl: mainCanPhoto,
                                            photoCount: canPhotos.allPhotos.isNotEmpty
                                                ? canPhotos.allPhotos.length
                                                : current.allPhotos.length,
                                            title: canPhotos.mainPhoto.isNotEmpty
                                                ? widget.appState.tr('main_can_photo')
                                                : widget.appState.tr('main_photo'),
                                            onTap: () => _openFullScreenGallery(
                                              context,
                                              canPhotos.allPhotos.isNotEmpty
                                                  ? canPhotos.allPhotos
                                                  : current.allPhotos,
                                              title:
                                                  '${current.displayTitle} — CAN',
                                            ),
                                          ),
                                        if (canPhotos.locations.isNotEmpty)
                                          _CanLocationsCard(
                                            locations: canPhotos.locations,
                                            languageCode:
                                                widget.appState.languageCode,
                                          ),
                                        ..._buildWireCards(context, [
                                          (
                                            title: 'CAN-H',
                                            icon: Icons.hub_outlined,
                                            field: withCanPhoto(
                                              current.canH,
                                              canPhotos.canHPhoto,
                                            ),
                                          ),
                                          (
                                            title: 'CAN-L',
                                            icon: Icons.account_tree_outlined,
                                            field: withCanPhoto(
                                              current.canL,
                                              canPhotos.canLPhoto,
                                            ),
                                          ),
                                          (
                                            title: widget.appState.tr('can_plus'),
                                            icon: Icons.add_circle_outline,
                                            field: withCanPhoto(
                                              current.canPlus,
                                              canPhotos.canPlusPhoto,
                                            ),
                                          ),
                                          (
                                            title: widget.appState.tr('can_minus'),
                                            icon: Icons.remove_circle_outline,
                                            field: withCanPhoto(
                                              current.canMinus,
                                              canPhotos.canMinusPhoto,
                                            ),
                                          ),
                                        ]),
                                        if (current.canBy.isNotEmpty ||
                                            (user?.isAdminOrAbove ?? false))
                                          _SectionAuthorBadge(
                                            author: current.canBy,
                                            isAdmin:
                                                user?.isAdminOrAbove ?? false,
                                            onEdit: () => _editSectionAuthor(
                                              context,
                                              current,
                                              isCan: true,
                                            ),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              _ => Column(
                                  key: const ValueKey<int>(2),
                                  children: _buildStarlineCards(
                                    context,
                                    current.starlineSections,
                                  ),
                                ),
                            },
                          ),
                        ),
                        if (current.notes.trim().isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            widget.appState.tr('notes'),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                AppStrings.translateWireText(
                                  widget.appState.languageCode,
                                  current.notes,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _editSectionAuthor(
    BuildContext context,
    CarModel current, {
    required bool isCan,
  }) async {
    final ctrl = TextEditingController(
      text: isCan ? current.canBy : current.mainBy,
    );
    final updatedAuthor = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isCan ? 'Автор раздела CAN' : 'Автор основных проводов'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Имя / логин (будет показано: by ...)',
                hintText: 'Оставьте пустым, чтобы скрыть',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  label: const Text('Admin'),
                  onPressed: () => ctrl.text = 'Admin',
                ),
                ActionChip(
                  label: const Text('Очистить'),
                  onPressed: () => ctrl.clear(),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (updatedAuthor == null) return;
    final nextCar = isCan
        ? current.copyWith(
            canBy: updatedAuthor,
            updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
          )
        : current.copyWith(
            mainBy: updatedAuthor,
            updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
          );
    final err = await widget.appState.saveModel(nextCar);
    if (!context.mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
    }
  }

  Future<void> _confirmDelete(BuildContext context, CarModel current) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить модель?'),
        content: Text('«${current.displayTitle}» будет удалена из базы.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    final err = await widget.appState.deleteModel(
      current.docId,
      title: current.displayTitle,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err ?? 'Модель удалена')),
    );
    Navigator.pop(context);
  }

  ({
    String mainPhoto,
    String canHPhoto,
    String canLPhoto,
    String canPlusPhoto,
    String canMinusPhoto,
    List<String> allPhotos,
    List<({String label, String description, String commentary, String wiresSummary})>
        locations,
  }) _extractCanTabPhotos(CarModel car) {
    final sections = car.starlineSections;
    if (sections.isEmpty) {
      return (
        mainPhoto: '',
        canHPhoto: '',
        canLPhoto: '',
        canPlusPhoto: '',
        canMinusPhoto: '',
        allPhotos: const [],
        locations: const [],
      );
    }
    final ordered = [
      ...sections.where(
        (s) => (s['title'] ?? '').toString().toLowerCase().contains('can-a'),
      ),
      ...sections.where((s) {
        final t = (s['title'] ?? '').toString().toLowerCase();
        return t.contains('can') && !t.contains('can-a');
      }),
      ...sections.where((s) {
        final t = (s['title'] ?? '').toString().toLowerCase();
        return !t.contains('can');
      }),
    ];

    String mainPhoto = '';
    String canHPhoto = '';
    String canLPhoto = '';
    String canPlusPhoto = '';
    String canMinusPhoto = '';
    List<String> allPhotos = const [];
    final locations = <({
      String label,
      String description,
      String commentary,
      String wiresSummary,
    })>[];

    final canHRawLower = car.canH.raw.trim().toLowerCase();

    for (final sec in ordered) {
      final secTitleRaw = (sec['title'] ?? '').toString().trim();
      final secTitle = secTitleRaw.toLowerCase();
      final pts = sec['points'];
      if (pts is! List) continue;

      final isCanSection = secTitle.contains('can');
      if (isCanSection && locations.isEmpty) {
        for (int pIdx = 0; pIdx < pts.length; pIdx++) {
          final pt = pts[pIdx];
          if (pt is! Map) continue;
          final desc = (pt['description'] ?? '').toString().trim();
          final comm = (pt['commentary'] ?? '').toString().trim();
          final wiresList = pt['wires'] is List
              ? (pt['wires'] as List)
                  .whereType<Map>()
                  .map((w) => '${w['name'] ?? ''}: ${w['description'] ?? ''}'.trim())
                  .where((s) => s.length > 1)
                  .toList()
              : <String>[];
          if (desc.isNotEmpty || comm.isNotEmpty || wiresList.isNotEmpty) {
            locations.add((
              label: pts.length > 1
                  ? '$secTitleRaw • Вариант ${pIdx + 1}'
                  : secTitleRaw,
              description: desc,
              commentary: comm,
              wiresSummary: wiresList.join(' • '),
            ));
          }
        }
      }

      // If current.canH matches a specific variant, prioritize that point for photos
      final sortedPts = List.of(pts);
      if (canHRawLower.isNotEmpty && sortedPts.length > 1) {
        sortedPts.sort((a, b) {
          bool matches(dynamic pt) {
            if (pt is! Map || pt['wires'] is! List) return false;
            return (pt['wires'] as List).any(
              (w) =>
                  w is Map &&
                  (w['description'] ?? '')
                      .toString()
                      .trim()
                      .toLowerCase() ==
                      canHRawLower,
            );
          }

          final mA = matches(a) ? 0 : 1;
          final mB = matches(b) ? 0 : 1;
          return mA.compareTo(mB);
        });
      }

      for (final pt in sortedPts) {
        if (pt is! Map) continue;
        final rawPhotos = pt['photos'];
        final urls = rawPhotos is List
            ? rawPhotos
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty)
                .toList()
            : <String>[];
        if (urls.isEmpty) continue;

        if (mainPhoto.isEmpty && isCanSection) {
          mainPhoto = urls.first;
          allPhotos = urls;
        }

        final wires = pt['wires'];
        if (wires is! List) continue;
        for (int i = 0; i < wires.length; i++) {
          final w = wires[i];
          if (w is! Map) continue;
          final wName = (w['name'] ?? '').toString().toLowerCase();
          final wireUrl = urls.length > 1 + i
              ? urls[1 + i]
              : (urls.length > 1 ? urls[1] : urls.first);
          if (canHPhoto.isEmpty &&
              (wName.contains('can-h') || wName == 'can h')) {
            canHPhoto = wireUrl;
          } else if (canLPhoto.isEmpty &&
              (wName.contains('can-l') || wName == 'can l')) {
            canLPhoto = wireUrl;
          } else if (canPlusPhoto.isEmpty &&
              (wName.contains('питание +') ||
                  wName.contains('питание (+') ||
                  wName.contains('+12') ||
                  wName == 'can+' ||
                  wName == 'can +' ||
                  wName == 'плюс (+)')) {
            canPlusPhoto = wireUrl;
          } else if (canMinusPhoto.isEmpty &&
              (wName.contains('масса') ||
                  wName.contains('минус') ||
                  wName.contains('питание (-') ||
                  wName == 'can-' ||
                  wName == 'can -' ||
                  wName == 'gnd')) {
            canMinusPhoto = wireUrl;
          }
        }
      }
    }

    return (
      mainPhoto: mainPhoto,
      canHPhoto: canHPhoto,
      canLPhoto: canLPhoto,
      canPlusPhoto: canPlusPhoto,
      canMinusPhoto: canMinusPhoto,
      allPhotos: allPhotos,
      locations: locations,
    );
  }

  List<Widget> _buildStarlineCards(
    BuildContext context,
    List<Map<String, dynamic>> sections,
  ) {
    final lang = widget.appState.languageCode;
    if (sections.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: Text(
              widget.appState.tr('no_starline_data'),
              style: const TextStyle(color: Colors.grey),
            ),
          ),
        ),
      ];
    }

    final colors = Theme.of(context).colorScheme;
    final showColors = widget.appState.showWireColors;

    return sections.map((sec) {
      final title = (sec['title'] ?? 'Подключение').toString();
      final rawPoints = (sec['points'] is List) ? sec['points'] as List : [];
      return Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.hub_outlined, size: 18, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      AppStrings.translateWireText(lang, title),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              for (int ptIdx = 0; ptIdx < rawPoints.length; ptIdx++) ...[
                if (rawPoints[ptIdx] is Map) ...[
                  if (ptIdx > 0) const Divider(height: 18),
                  if (rawPoints.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${widget.appState.tr('variant_n')} ${ptIdx + 1}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                  if ((rawPoints[ptIdx]['description'] ?? '')
                      .toString()
                      .trim()
                      .isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.place_outlined,
                            size: 16,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${widget.appState.tr('where_label')}: ${AppStrings.translateWireText(lang, rawPoints[ptIdx]['description'].toString())}',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: colors.primary,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if ((rawPoints[ptIdx]['commentary'] ?? '')
                      .toString()
                      .trim()
                      .isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '${widget.appState.tr('how_note_label')}: ${AppStrings.translateWireText(lang, rawPoints[ptIdx]['commentary'].toString())}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                      ),
                    ),
                  if (rawPoints[ptIdx]['wires'] is List)
                    for (final w in rawPoints[ptIdx]['wires'] as List)
                      if (w is Map) ...[
                        Builder(
                          builder: (_) {
                            final spec = showColors
                                ? parseWireColorSpec(
                                    (w['description'] ?? '').toString(),
                                  )
                                : null;
                            final hex1 = (w['primaryColor'] ?? '').toString();
                            final hex2 = (w['secondaryColor'] ?? '').toString();
                            Color? parseHex(String h) {
                              final clean = h.replaceFirst('#', '').trim();
                              if (clean.length != 6) return null;
                              final val = int.tryParse('FF$clean', radix: 16);
                              return val != null ? Color(val) : null;
                            }

                            final c1 = parseHex(hex1);
                            final c2 = parseHex(hex2);
                            final effectiveSpec = spec ??
                                (showColors && c1 != null
                                    ? WireColorSpec(
                                        primary: c1,
                                        stripe: c2 != null && c2 != c1
                                            ? c2
                                            : null,
                                      )
                                    : null);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${AppStrings.translateWireText(lang, (w['name'] ?? '').toString())}: ${AppStrings.translateWireText(lang, (w['description'] ?? '').toString())}',
                                      style: const TextStyle(fontSize: 13.5),
                                    ),
                                  ),
                                  if (effectiveSpec != null) ...[
                                    const SizedBox(width: 8),
                                    WireColorCapsule(
                                      spec: effectiveSpec,
                                      width: 40,
                                      height: 13,
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                  if (rawPoints[ptIdx]['photos'] is List &&
                      (rawPoints[ptIdx]['photos'] as List).isNotEmpty) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 120,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: (rawPoints[ptIdx]['photos'] as List).length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, pIdx) {
                          final urls = (rawPoints[ptIdx]['photos'] as List)
                              .map((e) => e.toString())
                              .where((e) => e.isNotEmpty)
                              .toList();
                          final pUrl = urls[pIdx];
                          return GestureDetector(
                            onTap: () => _openFullScreenGallery(
                              context,
                              urls,
                              initialIndex: pIdx,
                              title: title,
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: CachedNetworkImage(
                                imageUrl: pUrl,
                                width: 155,
                                height: 120,
                                memCacheWidth: 400,
                                fit: BoxFit.cover,
                                placeholder: (_, _) => Container(
                                  width: 155,
                                  height: 120,
                                  color: colors.surfaceContainerHighest,
                                  child: const Center(
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                ),
                                errorWidget: (_, _, _) => Container(
                                  width: 155,
                                  height: 120,
                                  color: colors.surfaceContainerHighest,
                                  child: const Icon(Icons.broken_image_outlined),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  const Divider(height: 16),
                ],
              ],
            ],
          ),
        ),
      );
    }).toList();
  }

  List<Widget> _buildWireCards(
    BuildContext context,
    List<({String title, IconData icon, WireField field})> items,
  ) {
    final hideEmpty = widget.appState.hideEmptyWires;
    final showColors = widget.appState.showWireColors;
    final filtered = hideEmpty
        ? items.where((i) => i.field.hasAnyContent).toList()
        : items;

    if (filtered.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: Text(
              'Нет заполненных проводов в этой категории',
              style: TextStyle(color: Colors.grey),
            ),
          ),
        ),
      ];
    }

    return filtered
        .map(
          (i) => _WireCard(
            title: i.title,
            icon: i.icon,
            field: i.field,
            showColorCapsule: showColors,
            languageCode: widget.appState.languageCode,
            onPhotoTap: (url, title) =>
                _openFullScreenPhoto(context, url, title: title),
          ),
        )
        .toList();
  }

  void _openFullScreenPhoto(
    BuildContext context,
    String url, {
    String? title,
  }) {
    _openFullScreenGallery(context, [url], initialIndex: 0, title: title);
  }

  void _openFullScreenGallery(
    BuildContext context,
    List<String> urls, {
    int initialIndex = 0,
    String? title,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _FullScreenPhotoViewer(
          urls: urls,
          initialIndex: initialIndex,
          title: title,
          watermarkLogin: widget.appState.currentUser?.login ?? '',
          watermarkEnabled: widget.appState.effectiveWatermarkEnabled,
        ),
      ),
    );
  }
}

class _WireCategorySwitcher extends StatelessWidget {
  final int selectedIndex;
  final bool hasCanData;
  final bool hasStarlineData;
  final String mainLabel;
  final ValueChanged<int> onChanged;

  const _WireCategorySwitcher({
    required this.selectedIndex,
    required this.hasCanData,
    required this.hasStarlineData,
    this.mainLabel = 'Основные',
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SwitcherPill(
              label: mainLabel,
              icon: Icons.cable_outlined,
              selected: selectedIndex == 0,
              onTap: () => onChanged(0),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _SwitcherPill(
              label: 'CAN',
              icon: Icons.memory_outlined,
              selected: selectedIndex == 1,
              showDot: hasCanData,
              onTap: () => onChanged(1),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _SwitcherPill(
              label: 'StarLine',
              icon: Icons.hub_outlined,
              selected: selectedIndex == 2,
              showDot: hasStarlineData,
              onTap: () => onChanged(2),
            ),
          ),
        ],
      ),
    );
  }
}

class _SwitcherPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool showDot;
  final VoidCallback onTap;

  const _SwitcherPill({
    required this.label,
    required this.icon,
    required this.selected,
    this.showDot = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? colors.surfaceContainerLow : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? colors.primary : colors.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? colors.onSurface : colors.onSurfaceVariant,
                ),
              ),
            ),
            if (showDot) ...[
              const SizedBox(width: 5),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FullScreenPhotoViewer extends StatefulWidget {
  final List<String> urls;
  final int initialIndex;
  final String? title;
  final String watermarkLogin;
  final bool watermarkEnabled;

  const _FullScreenPhotoViewer({
    required this.urls,
    this.initialIndex = 0,
    this.title,
    this.watermarkLogin = '',
    this.watermarkEnabled = true,
  });

  @override
  State<_FullScreenPhotoViewer> createState() => _FullScreenPhotoViewerState();
}

class _FullScreenPhotoViewerState extends State<_FullScreenPhotoViewer> {
  late final PageController _pageCtrl;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageCtrl = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final counter = widget.urls.length > 1
        ? ' (${_currentIndex + 1}/${widget.urls.length})'
        : '';
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(
          '${widget.title ?? 'Фото'}$counter',
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
        backgroundColor: Colors.black45,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: SecurityWatermark(
        login: widget.watermarkLogin,
        enabled: widget.watermarkEnabled,
        child: PageView.builder(
          controller: _pageCtrl,
          itemCount: widget.urls.length,
          onPageChanged: (i) => setState(() => _currentIndex = i),
          itemBuilder: (_, idx) => _ZoomablePhotoPage(url: widget.urls[idx]),
        ),
      ),
    );
  }
}

class _ZoomablePhotoPage extends StatefulWidget {
  final String url;

  const _ZoomablePhotoPage({required this.url});

  @override
  State<_ZoomablePhotoPage> createState() => _ZoomablePhotoPageState();
}

class _ZoomablePhotoPageState extends State<_ZoomablePhotoPage> {
  final TransformationController _transformCtrl = TransformationController();

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _toggleZoom(TapDownDetails details) {
    if (_transformCtrl.value != Matrix4.identity()) {
      _transformCtrl.value = Matrix4.identity();
      return;
    }
    final pos = details.localPosition;
    const scale = 2.5;
    _transformCtrl.value = Matrix4.identity()
      ..translateByDouble(-pos.dx * (scale - 1), -pos.dy * (scale - 1), 0.0, 1.0)
      ..scaleByDouble(scale, scale, 1.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: GestureDetector(
        onDoubleTapDown: _toggleZoom,
        onDoubleTap: () {},
        child: InteractiveViewer(
          transformationController: _transformCtrl,
          minScale: 0.8,
          maxScale: 6.0,
          boundaryMargin: const EdgeInsets.all(double.infinity),
          clipBehavior: Clip.none,
          child: SizedBox.expand(
            child: CachedNetworkImage(
              imageUrl: widget.url,
              fit: BoxFit.contain,
              placeholder: (_, _) => const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WireCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final WireField field;
  final bool showColorCapsule;
  final String languageCode;
  final void Function(String url, String title) onPhotoTap;

  const _WireCard({
    required this.title,
    required this.icon,
    required this.field,
    this.showColorCapsule = true,
    this.languageCode = 'ru',
    required this.onPhotoTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorSpec = showColorCapsule ? parseWireColorSpec(field.raw) : null;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.06)
              : colors.outlineVariant.withValues(alpha: 0.3),
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.035),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, size: 18, color: colors.primary),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                if (colorSpec != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest
                          .withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: colors.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ),
                    child: WireColorCapsule(
                      spec: colorSpec,
                      width: 52,
                      height: 16,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              field.isNotEmpty
                  ? AppStrings.translateWireText(languageCode, field.raw)
                  : AppStrings.get(languageCode, 'not_specified'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: field.isNotEmpty
                    ? FontWeight.w600
                    : FontWeight.normal,
                color: field.isNotEmpty ? null : colors.onSurfaceVariant,
              ),
            ),
            if (field.variants.length > 1) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: field.variants
                    .map(
                      (v) => Chip(
                        label: Text(
                          v,
                          style: const TextStyle(fontSize: 12),
                        ),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize:
                            MaterialTapTargetSize.shrinkWrap,
                      ),
                    )
                    .toList(),
              ),
            ],
            if (field.hasPhoto) ...[
              const SizedBox(height: 10),
              GestureDetector(
                onTap: () => onPhotoTap(field.photoUrl, title),
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: CachedNetworkImage(
                        imageUrl: field.photoUrl,
                        height: 195,
                        width: double.infinity,
                        memCacheWidth: 900,
                        fit: BoxFit.cover,
                        placeholder: (_, _) => Container(
                          height: 195,
                          color: colors.surfaceContainerHighest,
                          child: const Center(
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          ),
                        ),
                        errorWidget: (_, _, _) => Container(
                          height: 100,
                          color: colors.surfaceContainerHighest,
                          child: const Center(
                            child: Text('Не удалось загрузить фото провода'),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.62),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.zoom_in,
                              size: 15,
                              color: Colors.white,
                            ),
                            SizedBox(width: 4),
                            Text(
                              'Увеличить',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CanMainPhotoCard extends StatelessWidget {
  final String photoUrl;
  final int photoCount;
  final String title;
  final VoidCallback onTap;

  const _CanMainPhotoCard({
    required this.photoUrl,
    required this.photoCount,
    this.title = 'Главное фото',
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.06)
              : colors.outlineVariant.withValues(alpha: 0.3),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.photo_outlined, size: 17, color: colors.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    photoCount > 1 ? '$title ($photoCount)' : title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: onTap,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CachedNetworkImage(
                  imageUrl: photoUrl,
                  width: double.infinity,
                  height: 170,
                  memCacheWidth: 900,
                  fit: BoxFit.cover,
                  placeholder: (_, _) => Container(
                    height: 170,
                    color: colors.surfaceContainerHighest,
                    child: const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CanLocationsCard extends StatelessWidget {
  final List<
      ({
        String label,
        String description,
        String commentary,
        String wiresSummary,
      })> locations;
  final String languageCode;

  const _CanLocationsCard({
    required this.locations,
    this.languageCode = 'ru',
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.06)
              : colors.outlineVariant.withValues(alpha: 0.3),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.place_outlined, size: 17, color: colors.primary),
                const SizedBox(width: 6),
                Text(
                  AppStrings.get(languageCode, 'where_to_connect_can'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (int i = 0; i < locations.length; i++) ...[
              if (i > 0) const Divider(height: 14),
              if (locations[i].label.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    AppStrings.translateWireText(
                      languageCode,
                      locations[i].label.replaceAll(
                        'Вариант',
                        AppStrings.get(languageCode, 'variant_n'),
                      ),
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              if (locations[i].description.isNotEmpty)
                Text(
                  '${AppStrings.get(languageCode, 'where_label')}: ${AppStrings.translateWireText(languageCode, locations[i].description)}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              if (locations[i].commentary.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '${AppStrings.get(languageCode, 'how_note_label')}: ${AppStrings.translateWireText(languageCode, locations[i].commentary)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              if (locations[i].wiresSummary.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    AppStrings.translateWireText(
                      languageCode,
                      locations[i].wiresSummary,
                    ),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: colors.primary,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionAuthorBadge extends StatelessWidget {
  final String author;
  final bool isAdmin;
  final VoidCallback onEdit;

  const _SectionAuthorBadge({
    required this.author,
    required this.isAdmin,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasAuthor = author.trim().isNotEmpty;
    if (!hasAuthor && !isAdmin) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Align(
        alignment: Alignment.centerRight,
        child: InkWell(
          onTap: isAdmin ? onEdit : null,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  hasAuthor ? 'by ${author.trim()}' : '+ Указать автора',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: hasAuthor
                        ? colors.onSurfaceVariant
                        : colors.primary,
                  ),
                ),
                if (isAdmin) ...[
                  const SizedBox(width: 5),
                  Icon(
                    Icons.edit_outlined,
                    size: 13,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
