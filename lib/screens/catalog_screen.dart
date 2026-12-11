import 'dart:async';
import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../utils/normalizer.dart';
import '../widgets/car_card.dart';
import 'model_detail_screen.dart';
import 'model_form_screen.dart';

class CatalogScreen extends StatefulWidget {
  final AppState appState;

  const CatalogScreen({super.key, required this.appState});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    if (value.isEmpty) {
      widget.appState.setSearchQuery('');
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (mounted) {
        widget.appState.setSearchQuery(value);
      }
    });
  }

  Future<void> _openFilterSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _FilterSheet(appState: widget.appState),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final state = widget.appState;
        final models = state.filteredModels;
        final filterCount = state.activeFilterCount;

        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset(
                    'assets/icon.png',
                    width: 28,
                    height: 28,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.electrical_services_rounded,
                      size: 24,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Text('InfoWire'),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${state.allModels.length}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Вид списка',
                icon: Icon(
                  switch (state.listDensity) {
                    ListViewDensity.compact => Icons.view_headline_rounded,
                    ListViewDensity.standard => Icons.view_agenda_outlined,
                    ListViewDensity.large => Icons.view_day_rounded,
                  },
                ),
                onPressed: () {
                  final next = switch (state.listDensity) {
                    ListViewDensity.compact => ListViewDensity.standard,
                    ListViewDensity.standard => ListViewDensity.large,
                    ListViewDensity.large => ListViewDensity.compact,
                  };
                  state.setListDensity(next);
                },
              ),
              PopupMenuButton<SortMode>(
                tooltip: 'Сортировка',
                icon: const Icon(Icons.sort_rounded),
                initialValue: state.sortMode,
                onSelected: state.setSortMode,
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: SortMode.nameAsc,
                    child: Text('По имени (А–Я)'),
                  ),
                  PopupMenuItem(
                    value: SortMode.nameDesc,
                    child: Text('По имени (Я–А)'),
                  ),
                  PopupMenuItem(
                    value: SortMode.newestFirst,
                    child: Text('Сначала новые'),
                  ),
                  PopupMenuItem(
                    value: SortMode.oldestFirst,
                    child: Text('Сначала старые'),
                  ),
                ],
              ),
              if (state.isSyncing)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else
                IconButton(
                  tooltip: 'Синхронизировать',
                  icon: const Icon(Icons.sync),
                  onPressed: () async {
                    final count = await state.syncNow();
                    if (!context.mounted) return;
                    final msg = state.lastSyncError != null
                        ? 'Ошибка синхронизации'
                        : (count > 0
                            ? 'Обновлено записей: $count'
                            : 'Данные актуальны');
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(msg)),
                    );
                  },
                ),
            ],
          ),
          body: Column(
            children: [
              if (state.isOffline)
                Container(
                  width: double.infinity,
                  color: Colors.amber.withValues(alpha: 0.16),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.cloud_off_outlined,
                        size: 16,
                        color: Colors.amber,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          state.tr('offline_banner'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: _onSearchChanged,
                        decoration: InputDecoration(
                          hintText: state.tr('search_hint'),
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _searchDebounce?.cancel();
                                    _searchCtrl.clear();
                                    state.setSearchQuery('');
                                  },
                                )
                              : null,
                          isDense: true,
                          filled: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Badge(
                      isLabelVisible: filterCount > 0,
                      label: Text('$filterCount'),
                      child: IconButton.filledTonal(
                        tooltip: 'Фильтры',
                        onPressed: _openFilterSheet,
                        icon: const Icon(Icons.tune_rounded),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    FilterChip(
                      avatar: Icon(
                        Icons.photo_camera_outlined,
                        size: 16,
                        color: state.onlyWithPhoto
                            ? Theme.of(context).colorScheme.onPrimaryContainer
                            : null,
                      ),
                      label: Text(
                        state.tr('with_photo'),
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      selected: state.onlyWithPhoto,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => state.toggleOnlyWithPhoto(),
                    ),
                    const SizedBox(width: 6),
                    FilterChip(
                      avatar: Icon(
                        Icons.memory_outlined,
                        size: 16,
                        color: state.canFilterMode != CanFilterMode.withoutCan
                            ? Theme.of(context).colorScheme.onPrimaryContainer
                            : null,
                      ),
                      label: Text(
                        switch (state.canFilterMode) {
                          CanFilterMode.withoutCan => state.tr('without_can'),
                          CanFilterMode.withCan => state.tr('with_can'),
                          CanFilterMode.all => state.tr('all_plus_can'),
                        },
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      selected: state.canFilterMode != CanFilterMode.withoutCan,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => state.cycleCanFilterMode(),
                    ),
                    const SizedBox(width: 6),
                    ActionChip(
                      avatar: const Icon(Icons.filter_list_rounded, size: 16),
                      label: Text(
                        filterCount > 0
                            ? '${state.tr('filters')} ($filterCount)'
                            : state.tr('brand_year'),
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: _openFilterSheet,
                    ),
                    if (filterCount > 0 || state.searchQuery.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      ActionChip(
                        avatar: const Icon(Icons.close_rounded, size: 16),
                        label: Text(
                          state.tr('reset_filters'),
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          _searchCtrl.clear();
                          state.clearFilters();
                        },
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${state.tr('found')}: ${models.length}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: state.isInitialLoading
                    ? const Center(child: CircularProgressIndicator())
                    : RefreshIndicator(
                        onRefresh: () => state.syncNow(),
                        child: models.isEmpty
                            ? ListView(
                                children: [
                                  const SizedBox(height: 120),
                                  Center(
                                    child: Text(
                                      state.tr('models_not_found'),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ],
                              )
                            : ListView.builder(
                                key: const PageStorageKey<String>('catalog_list'),
                                padding: const EdgeInsets.only(bottom: 92),
                                itemCount: models.length,
                                itemBuilder: (context, index) {
                                  final item = models[index];
                                  return CarCard(
                                    car: item,
                                    brandLogoUrl: state.resolveBrandLogo(item.brand),
                                    density: state.listDensity,
                                    showPhotos: state.showPhotosInList,
                                    showWireColors: state.showWireColors,
                                    languageCode: state.languageCode,
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => ModelDetailScreen(
                                            appState: state,
                                            car: item,
                                          ),
                                        ),
                                      );
                                    },
                                  );
                                },
                              ),
                      ),
              ),
            ],
          ),
          floatingActionButton: ((state.currentUser?.isAdminOrAbove ?? false) ||
                  state.permissions.canDirectEdit ||
                  state.permissions.canProposeAdd)
              ? FloatingActionButton.extended(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ModelFormScreen(appState: state),
                      ),
                    );
                  },
                  icon: const Icon(Icons.add),
                  label: Text(state.tr('add')),
                )
              : null,
        );
      },
    );
  }
}

class _FilterSheet extends StatefulWidget {
  final AppState appState;

  const _FilterSheet({required this.appState});

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  static const _sideOptions = [
    'левый порог',
    'правый порог',
    'блок предохранителей',
    'замок зажигания',
  ];

  late Set<String> _brands;
  late bool _excludeBrands;
  late Set<String> _sides;
  late bool _excludeSides;
  late bool _useYearFilter;
  late RangeValues _yearRange;
  late bool _excludeYearRange;
  late bool _includeWithoutYear;
  late bool _onlyWithPhoto;

  @override
  void initState() {
    super.initState();
    final s = widget.appState;
    _brands = Set<String>.from(s.selectedBrands);
    _excludeBrands = s.excludeBrands;
    _sides = Set<String>.from(s.selectedSides);
    _excludeSides = s.excludeSides;
    _useYearFilter = s.filterYearStart != null && s.filterYearEnd != null;
    _yearRange = RangeValues(
      (s.filterYearStart ?? s.minAvailableYear).toDouble(),
      (s.filterYearEnd ?? s.maxAvailableYear).toDouble(),
    );
    _excludeYearRange = s.excludeYearRange;
    _includeWithoutYear = s.includeWithoutYear;
    _onlyWithPhoto = s.onlyWithPhoto;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.appState;
    final minY = s.minAvailableYear.toDouble();
    final maxY = s.maxAvailableYear > s.minAvailableYear
        ? s.maxAvailableYear.toDouble()
        : minY + 1;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (ctx, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Text(
                  'Фильтры',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _brands.clear();
                      _excludeBrands = false;
                      _sides.clear();
                      _excludeSides = false;
                      _useYearFilter = false;
                      _yearRange = RangeValues(minY, maxY);
                      _excludeYearRange = false;
                      _includeWithoutYear = true;
                      _onlyWithPhoto = false;
                    });
                  },
                  child: const Text('Сбросить'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(16),
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Только с фото'),
                  value: _onlyWithPhoto,
                  onChanged: (v) => setState(() => _onlyWithPhoto = v),
                ),
                const Divider(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Марки (${_brands.length})',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Оставить')),
                        ButtonSegment(value: true, label: Text('Убрать')),
                      ],
                      selected: {_excludeBrands},
                      onSelectionChanged: (v) =>
                          setState(() => _excludeBrands = v.first),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: s.brands.map((b) {
                    final norm = normalizeText(b);
                    final selected = _brands.contains(norm);
                    return FilterChip(
                      label: Text(b),
                      selected: selected,
                      onSelected: (v) {
                        setState(() {
                          if (v) {
                            _brands.add(norm);
                          } else {
                            _brands.remove(norm);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                const Divider(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Расположение',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Оставить')),
                        ButtonSegment(value: true, label: Text('Убрать')),
                      ],
                      selected: {_excludeSides},
                      onSelectionChanged: (v) =>
                          setState(() => _excludeSides = v.first),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: _sideOptions.map((side) {
                    final selected = _sides.contains(side);
                    return FilterChip(
                      label: Text(side),
                      selected: selected,
                      onSelected: (v) {
                        setState(() {
                          if (v) {
                            _sides.add(side);
                          } else {
                            _sides.remove(side);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Фильтр по году'),
                  value: _useYearFilter,
                  onChanged: (v) => setState(() => _useYearFilter = v),
                ),
                if (_useYearFilter) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${_yearRange.start.round()} – ${_yearRange.end.round()}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('Оставить')),
                          ButtonSegment(value: true, label: Text('Убрать')),
                        ],
                        selected: {_excludeYearRange},
                        onSelectionChanged: (v) =>
                            setState(() => _excludeYearRange = v.first),
                      ),
                    ],
                  ),
                  RangeSlider(
                    values: RangeValues(
                      _yearRange.start.clamp(minY, maxY),
                      _yearRange.end.clamp(minY, maxY),
                    ),
                    min: minY,
                    max: maxY,
                    divisions: (maxY - minY).round().clamp(1, 100),
                    labels: RangeLabels(
                      '${_yearRange.start.round()}',
                      '${_yearRange.end.round()}',
                    ),
                    onChanged: (v) => setState(() => _yearRange = v),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Показывать модели без года'),
                    value: _includeWithoutYear,
                    onChanged: (v) =>
                        setState(() => _includeWithoutYear = v ?? true),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  s.applyFilters(
                    selectedBrands: _brands,
                    excludeBrands: _excludeBrands,
                    selectedSides: _sides,
                    excludeSides: _excludeSides,
                    yearStart: _useYearFilter ? _yearRange.start.round() : null,
                    yearEnd: _useYearFilter ? _yearRange.end.round() : null,
                    excludeYearRange: _excludeYearRange,
                    includeWithoutYear: _includeWithoutYear,
                    onlyWithPhoto: _onlyWithPhoto,
                  );
                  Navigator.pop(context);
                },
                child: const Text('Применить фильтры'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
