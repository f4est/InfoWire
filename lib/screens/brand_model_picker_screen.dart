import 'package:flutter/material.dart';
import '../models/car_model.dart';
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
  String? _selectedBrand;
  String _query = '';

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final all = widget.appState.allModels;
        final normQuery = normalizeText(_query);

        // Group models by brand for StarLine-style brand grid
        final brandCounts = <String, int>{};
        for (final m in all) {
          final b = m.brand.trim();
          if (b.isEmpty) continue;
          brandCounts[b] = (brandCounts[b] ?? 0) + 1;
        }
        final sortedBrands = brandCounts.keys.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

        // Direct search across models (e.g. "creta") or models inside selected brand
        final List<CarModel> matchingModels;
        if (_selectedBrand != null) {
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
              if (_selectedBrand != null || _query.isNotEmpty)
                TextButton.icon(
                  onPressed: () {
                    _queryCtrl.clear();
                    setState(() {
                      _selectedBrand = null;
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
                        ? 'Быстрый поиск модели (например: Creta, Camry)...'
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
                      Chip(
                        backgroundColor: colors.primaryContainer,
                        label: Text(
                          '$_selectedBrand (${matchingModels.length})',
                          style: TextStyle(
                            color: colors.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: (_selectedBrand == null && normQuery.isEmpty)
                    ? _buildBrandsGrid(context, sortedBrands, brandCounts)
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
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 2.6,
      ),
      itemCount: brands.length,
      itemBuilder: (context, index) {
        final brand = brands[index];
        final count = counts[brand] ?? 0;
        return Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.6)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _selectedBrand = brand),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: colors.primaryContainer,
                    child: Text(
                      brand.isNotEmpty ? brand[0].toUpperCase() : '?',
                      style: TextStyle(
                        color: colors.onPrimaryContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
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
