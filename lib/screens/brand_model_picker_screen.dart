import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/car_model.dart';
import '../services/cloudinary_service.dart';
import '../state/app_state.dart';
import '../utils/normalizer.dart';
import '../widgets/car_card.dart';
import 'model_detail_screen.dart';

class BrandModelPickerScreen extends StatefulWidget {
  final AppState appState;

  const BrandModelPickerScreen({super.key, required this.appState});

  @override
  State<BrandModelPickerScreen> createState() => _BrandModelPickerScreenState();
}

class _BrandModelPickerScreenState extends State<BrandModelPickerScreen> {
  final TextEditingController _queryCtrl = TextEditingController();
  final _picker = ImagePicker();
  final _cloudinary = CloudinaryService();

  String? _selectedBrand;
  bool _showIncompleteOnly = false;
  bool _uploadingBrandLogo = false;
  String _query = '';

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _uploadBrandLogo(String brand) async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    setState(() => _uploadingBrandLogo = true);
    try {
      final cfg = await widget.appState.cacheService.getCloudinaryConfig();
      final url = await _cloudinary.compressAndUpload(
        sourceFile: File(picked.path),
        cloudName: cfg.cloudName,
        uploadPreset: cfg.uploadPreset,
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

        final brandCounts = <String, int>{};
        for (final m in all) {
          final b = m.brand.trim();
          if (b.isEmpty) continue;
          brandCounts[b] = (brandCounts[b] ?? 0) + 1;
        }
        final sortedBrands = brandCounts.keys.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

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
            title: const Text('Подбор по авто'),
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
                  label: const Text('Сбросить'),
                ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: TextField(
                  controller: _queryCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: _selectedBrand == null
                        ? 'Быстрый поиск (Creta, Camry, Solaris)...'
                        : 'Фильтр моделей $_selectedBrand...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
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
                    color: Colors.amber.withValues(alpha: 0.14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: Colors.amber.withValues(alpha: 0.4)),
                    ),
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.pending_actions_outlined, color: Colors.amber),
                      title: Text(
                        'Незаполненные карточки (${incomplete.length})',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text('Модели без указанных проводов'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => setState(() => _showIncompleteOnly = true),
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
                        label: const Text('Все марки'),
                        onPressed: () => setState(() => _showIncompleteOnly = false),
                      ),
                      const SizedBox(width: 8),
                      Chip(
                        backgroundColor: Colors.amber.withValues(alpha: 0.2),
                        label: Text('Незаполненные (${matchingModels.length})'),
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
                        onPressed: () => setState(() => _selectedBrand = null),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Chip(
                          backgroundColor: colors.primaryContainer,
                          avatar: _BrandLogoAvatar(
                            brand: _selectedBrand!,
                            logoUrl: state.resolveBrandLogo(_selectedBrand!),
                            radius: 12,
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
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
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
        return Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _selectedBrand = brand),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  _BrandLogoAvatar(brand: brand, logoUrl: logoUrl, radius: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          brand,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '$count мод.',
                          style: Theme.of(context).textTheme.bodySmall,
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
    );
  }

  Widget _buildModelsList(BuildContext context, List<CarModel> models) {
    if (models.isEmpty) {
      return const Center(
        child: Text('Подходящих моделей не найдено'),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: models.length,
      itemBuilder: (context, index) {
        final car = models[index];
        return CarCard(
          car: car,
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

class _BrandLogoAvatar extends StatelessWidget {
  final String brand;
  final String logoUrl;
  final double radius;

  const _BrandLogoAvatar({
    required this.brand,
    required this.logoUrl,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final letter = brand.isNotEmpty ? brand[0].toUpperCase() : '?';

    if (logoUrl.isEmpty) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: colors.primaryContainer,
        child: Text(
          letter,
          style: TextStyle(
            color: colors.onPrimaryContainer,
            fontWeight: FontWeight.bold,
            fontSize: radius * 0.85,
          ),
        ),
      );
    }

    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.all(3),
      child: CachedNetworkImage(
        imageUrl: logoUrl,
        fit: BoxFit.contain,
        errorWidget: (_, _, _) => Center(
          child: Text(
            letter,
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.bold,
              fontSize: radius * 0.85,
            ),
          ),
        ),
      ),
    );
  }
}
