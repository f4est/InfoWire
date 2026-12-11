import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/car_model.dart';
import '../services/cloudinary_service.dart';
import '../state/app_state.dart';
import '../utils/normalizer.dart';
import '../widgets/brand_logo_avatar.dart';
import '../widgets/car_card.dart';
import 'model_detail_screen.dart';

class BrandModelPickerScreen extends StatefulWidget {
  final AppState appState;

  const BrandModelPickerScreen({super.key, required this.appState});

  @override
  State<BrandModelPickerScreen> createState() => BrandModelPickerScreenState();
}

class BrandModelPickerScreenState extends State<BrandModelPickerScreen> {
  final TextEditingController _queryCtrl = TextEditingController();
  final ScrollController _gridScrollCtrl = ScrollController();
  final _picker = ImagePicker();
  final _cloudinary = CloudinaryService();
  Timer? _searchDebounce;

  String? _selectedBrand;
  bool _showIncompleteOnly = false;
  bool _uploadingBrandLogo = false;
  String _query = '';
  double _savedGridOffset = 0.0;

  void _openBrand(String brand) {
    if (_gridScrollCtrl.hasClients) {
      _savedGridOffset = _gridScrollCtrl.offset;
    }
    setState(() => _selectedBrand = brand);
  }

  void _openIncomplete() {
    if (_gridScrollCtrl.hasClients) {
      _savedGridOffset = _gridScrollCtrl.offset;
    }
    setState(() => _showIncompleteOnly = true);
  }

  void _backToBrands({bool clearQuery = false}) {
    if (clearQuery) _queryCtrl.clear();
    setState(() {
      _selectedBrand = null;
      _showIncompleteOnly = false;
      if (clearQuery) _query = '';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _gridScrollCtrl.hasClients && _savedGridOffset > 0) {
        final max = _gridScrollCtrl.position.maxScrollExtent;
        _gridScrollCtrl.jumpTo(_savedGridOffset.clamp(0.0, max));
      }
    });
  }

  void _onQueryChanged(String value) {
    _searchDebounce?.cancel();
    if (value.isEmpty) {
      _backToBrands(clearQuery: false);
      setState(() => _query = '');
      return;
    }
    if (_selectedBrand == null && !_showIncompleteOnly && _gridScrollCtrl.hasClients) {
      _savedGridOffset = _gridScrollCtrl.offset;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (mounted) {
        setState(() => _query = value);
      }
    });
  }

  bool handleBack() {
    if (_selectedBrand != null || _showIncompleteOnly || _query.isNotEmpty) {
      _backToBrands(clearQuery: true);
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _queryCtrl.dispose();
    _gridScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _uploadBrandLogo(String brand) async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 80,
    );
    if (picked == null) return;

    setState(() => _uploadingBrandLogo = true);
    try {
      final cfg = await widget.appState.cacheService.getCloudinaryConfig();
      final url = await _cloudinary.compressAndUpload(
        sourceFile: File(picked.path),
        cloudName: cfg.cloudName,
        uploadPreset: cfg.uploadPreset,
        maxDimension: 360,
        quality: 65,
      );
      await widget.appState.saveBrandLogo(brand, url);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Логотип для $brand обновлён')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка загрузки: $e')),
      );
    } finally {
      if (mounted) setState(() => _uploadingBrandLogo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final state = widget.appState;
        final all = state.allModels;
        final incomplete = state.incompleteModels;
        final normQuery = normalizeText(_query);

        final brandCounts = state.brandCounts;
        final sortedBrands = state.brands;

        final List<CarModel> matchingModels;
        if (_showIncompleteOnly) {
          matchingModels = incomplete
              .where((m) => normQuery.isEmpty || m.matchesQuery(normQuery))
              .toList();
        } else if (_selectedBrand != null) {
          final normBrand = normalizeText(_selectedBrand);
          matchingModels = all.where((m) {
            if (m.brandNormalized != normBrand) return false;
            if (normQuery.isNotEmpty) {
              return m.modelNormalized.contains(normQuery) ||
                  m.yearNormalized.contains(normQuery) ||
                  m.matchesQuery(normQuery);
            }
            return true;
          }).toList();
        } else if (normQuery.isNotEmpty) {
          matchingModels = all.where((m) => m.matchesQuery(normQuery)).toList();
        } else {
          matchingModels = const [];
        }

        return Scaffold(
          appBar: AppBar(
            leading: (_selectedBrand != null || _showIncompleteOnly)
                ? IconButton(
                    tooltip: 'Назад к маркам',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: handleBack,
                  )
                : null,
            title: Text(
              _selectedBrand ??
                  (_showIncompleteOnly
                      ? state.tr('incomplete_cards')
                      : state.tr('picker_title')),
            ),
            actions: [
              if (_selectedBrand != null || _showIncompleteOnly || _query.isNotEmpty)
                TextButton.icon(
                  onPressed: () {
                    _queryCtrl.clear();
                    setState(() {
                      _selectedBrand = null;
                      _showIncompleteOnly = false;
                      _query = '';
                    });
                  },
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(state.tr('reset')),
                ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: TextField(
                  controller: _queryCtrl,
                  onChanged: _onQueryChanged,
                  decoration: InputDecoration(
                    hintText: _selectedBrand == null
                        ? state.tr('picker_search_hint')
                        : '$_selectedBrand...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchDebounce?.cancel();
                              _queryCtrl.clear();
                              setState(() => _query = '');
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
              if (_selectedBrand == null && !_showIncompleteOnly && normQuery.isEmpty && incomplete.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Card(
                    elevation: 0,
                    color: Colors.amber.withValues(alpha: 0.10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: Colors.amber.withValues(alpha: 0.22),
                        width: 0.8,
                      ),
                    ),
                    child: ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 18,
                        backgroundColor: Colors.amber.withValues(alpha: 0.18),
                        child: Icon(
                          Icons.pending_actions_outlined,
                          size: 19,
                          color: Colors.amber.shade700,
                        ),
                      ),
                      title: Text(
                        '${state.tr('incomplete_cards')} (${incomplete.length})',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(state.tr('models_without_wires')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _openIncomplete,
                    ),
                  ),
                ),
              if (_showIncompleteOnly)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Row(
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.arrow_back, size: 16),
                        label: Text(state.tr('all_brands')),
                        onPressed: () => _backToBrands(),
                      ),
                      const SizedBox(width: 8),
                      Chip(
                        backgroundColor: Colors.amber.withValues(alpha: 0.2),
                        label: Text('${state.tr('incomplete_cards')} (${matchingModels.length})'),
                      ),
                    ],
                  ),
                ),
              if (_selectedBrand != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Row(
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.arrow_back, size: 16),
                        label: const Text('Все марки'),
                        onPressed: () => _backToBrands(),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Chip(
                          backgroundColor: colors.primaryContainer,
                          avatar: BrandLogoAvatar(
                            brand: _selectedBrand!,
                            logoUrl: state.resolveBrandLogo(_selectedBrand!),
                            size: 24,
                          ),
                          label: Text(
                            '$_selectedBrand (${matchingModels.length})',
                            style: TextStyle(
                              color: colors.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      if ((state.currentUser?.isAdminOrAbove ?? false) ||
                          state.permissions.canUploadPhotos) ...[
                        const SizedBox(width: 6),
                        IconButton.outlined(
                          tooltip: 'Загрузить значок марки',
                          onPressed: _uploadingBrandLogo
                              ? null
                              : () => _uploadBrandLogo(_selectedBrand!),
                          icon: _uploadingBrandLogo
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.add_photo_alternate_outlined, size: 20),
                        ),
                      ],
                    ],
                  ),
                ),
              Expanded(
                child: (_selectedBrand == null && !_showIncompleteOnly && normQuery.isEmpty)
                    ? _buildBrandsGrid(context, state, sortedBrands, brandCounts)
                    : _buildModelsList(context, matchingModels),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBrandsGrid(
    BuildContext context,
    AppState state,
    List<String> brands,
    Map<String, int> counts,
  ) {
    if (brands.isEmpty) {
      return const Center(
        child: Text('База пока пуста. Выполните синхронизацию в Настройках.'),
      );
    }
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topBrands = ([...brands]
          ..sort((a, b) => (counts[b] ?? 0).compareTo(counts[a] ?? 0)))
        .take(6)
        .toList();

    // Build sorted unique initial letters for A-Z quick jump
    final letterIndexMap = <String, int>{};
    for (int i = 0; i < brands.length; i++) {
      final b = brands[i].trim();
      if (b.isEmpty) continue;
      final letter = b[0].toUpperCase();
      letterIndexMap.putIfAbsent(letter, () => i);
    }
    final letters = letterIndexMap.keys.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (brands.length > 4) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
            child: Text(
              state.tr('frequent_brands'),
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: topBrands.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final b = topBrands[idx];
                return ActionChip(
                  avatar: BrandLogoAvatar(
                    brand: b,
                    logoUrl: state.resolveBrandLogo(b),
                    size: 22,
                  ),
                  label: Text(
                    '$b (${counts[b] ?? 0})',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => setState(() => _selectedBrand = b),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
        ],
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final showIndexBar = letters.length > 5;
              final barWidth = showIndexBar ? 26.0 : 0.0;
              final gridWidth =
                  (constraints.maxWidth - barWidth - 20).clamp(120.0, 2000.0);
              final itemWidth = (gridWidth - 8) / 2;
              final itemHeight = itemWidth / 2.5;
              final rowHeight = itemHeight + 8;

              return Row(
                children: [
                  Expanded(
                    child: GridView.builder(
                      key: const PageStorageKey<String>('picker_brands_grid'),
                      controller: _gridScrollCtrl,
                      padding: EdgeInsets.fromLTRB(
                        12,
                        4,
                        showIndexBar ? 4 : 12,
                        16,
                      ),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 2.5,
                      ),
                      itemCount: brands.length,
                      itemBuilder: (context, index) {
                        final brand = brands[index];
                        final count = counts[brand] ?? 0;
                        final logoUrl = state.resolveBrandLogo(brand);
                        return Container(
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.06)
                                  : colors.outlineVariant
                                      .withValues(alpha: 0.35),
                            ),
                            boxShadow: isDark
                                ? null
                                : [
                                    BoxShadow(
                                      color: const Color(0xFF0F172A)
                                          .withValues(alpha: 0.04),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _openBrand(brand),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  BrandLogoAvatar(
                                    brand: brand,
                                    logoUrl: logoUrl,
                                    size: 36,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          brand,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '$count мод.',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (showIndexBar)
                    Container(
                      width: 24,
                      margin:
                          const EdgeInsets.only(right: 4, top: 4, bottom: 16),
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest
                            .withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: LayoutBuilder(
                        builder: (_, barConstraints) {
                          return SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: barConstraints.maxHeight,
                              ),
                              child: Column(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: letters.map((letter) {
                                  return GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      final brandIdx =
                                          letterIndexMap[letter] ?? 0;
                                      final row = brandIdx ~/ 2;
                                      final target = (row * rowHeight).clamp(
                                        0.0,
                                        _gridScrollCtrl
                                            .position.maxScrollExtent,
                                      );
                                      _gridScrollCtrl.animateTo(
                                        target,
                                        duration:
                                            const Duration(milliseconds: 220),
                                        curve: Curves.easeOutCubic,
                                      );
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 1.5,
                                        horizontal: 4,
                                      ),
                                      child: Text(
                                        letter,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: colors.primary,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildModelsList(BuildContext context, List<CarModel> models) {
    if (models.isEmpty) {
      return const Center(
        child: Text('Подходящих моделей не найдено'),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: models.length,
      itemBuilder: (context, index) {
        final car = models[index];
        return CarCard(
          car: car,
          brandLogoUrl: widget.appState.resolveBrandLogo(car.brand),
          density: widget.appState.listDensity,
          showPhotos: widget.appState.showPhotosInList,
          showWireColors: widget.appState.showWireColors,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ModelDetailScreen(
                  appState: widget.appState,
                  car: car,
                ),
              ),
            );
          },
        );
      },
    );
  }
}
