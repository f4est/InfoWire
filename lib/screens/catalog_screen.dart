import 'package:flutter/material.dart';
import '../models/car_model.dart';
import '../state/app_state.dart';
import 'model_detail_screen.dart';
import 'model_form_screen.dart';
import 'settings_screen.dart';

class CatalogScreen extends StatefulWidget {
  final AppState appState;

  const CatalogScreen({super.key, required this.appState});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickBrand() async {
    final brands = widget.appState.brands;
    final selected = await showModalBottomSheet<String?>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('Все марки', style: TextStyle(fontWeight: FontWeight.bold)),
              onTap: () => Navigator.pop(ctx, ''),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: brands.length,
                itemBuilder: (_, i) {
                  final b = brands[i];
                  return ListTile(
                    title: Text(b),
                    trailing: widget.appState.selectedBrand == b
                        ? const Icon(Icons.check, color: Colors.blue)
                        : null,
                    onTap: () => Navigator.pop(ctx, b),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    if (selected.isEmpty) {
      if (widget.appState.selectedBrand != null) {
        widget.appState.setBrandFilter(widget.appState.selectedBrand);
      }
    } else {
      widget.appState.setBrandFilter(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final state = widget.appState;
        final models = state.filteredModels;

        return Scaffold(
          appBar: AppBar(
            title: const Text('InfoWire'),
            actions: [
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
                  tooltip: 'Синхронизировать с Firestore',
                  icon: const Icon(Icons.sync),
                  onPressed: () async {
                    final count = await state.syncNow();
                    if (!context.mounted) return;
                    final msg = state.lastSyncError ??
                        (count > 0
                            ? 'Обновлено записей: $count'
                            : 'Данные актуальны');
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(msg)),
                    );
                  },
                ),
              IconButton(
                tooltip: 'Настройки',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SettingsScreen(appState: state),
                    ),
                  );
                },
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: state.setSearchQuery,
                  decoration: InputDecoration(
                    hintText: 'Поиск: марка, модель, год, цвет провода...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchCtrl.clear();
                              state.setSearchQuery('');
                            },
                          )
                        : null,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    FilterChip(
                      label: Text(state.selectedBrand ?? 'Марка'),
                      selected: state.selectedBrand != null,
                      onSelected: (_) => _pickBrand(),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Левый порог'),
                      selected: state.selectedSide == 'левый',
                      onSelected: (_) => state.setSideFilter('левый'),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Правый порог'),
                      selected: state.selectedSide == 'правый',
                      onSelected: (_) => state.setSideFilter('правый'),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('С фото'),
                      selected: state.onlyWithPhoto,
                      onSelected: (_) => state.toggleOnlyWithPhoto(),
                    ),
                    if (state.selectedBrand != null ||
                        state.selectedSide != null ||
                        state.onlyWithPhoto ||
                        state.searchQuery.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      ActionChip(
                        label: const Text('Сбросить'),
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
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Найдено: ${models.length}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (state.lastSyncError != null)
                      Flexible(
                        child: Text(
                          'Оффлайн / ошибка сети',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: Colors.orange),
                          overflow: TextOverflow.ellipsis,
                        ),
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
                                children: const [
                                  SizedBox(height: 120),
                                  Center(
                                    child: Text(
                                      'Модели не найдены.\nПотяните вниз для синхронизации или добавьте вручную.',
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ],
                              )
                            : ListView.builder(
                                itemCount: models.length,
                                itemBuilder: (context, index) {
                                  final item = models[index];
                                  return _CarListTile(
                                    car: item,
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
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ModelFormScreen(appState: state),
                ),
              );
            },
            icon: const Icon(Icons.add),
            label: const Text('Добавить'),
          ),
        );
      },
    );
  }
}

class _CarListTile extends StatelessWidget {
  final CarModel car;
  final VoidCallback onTap;

  const _CarListTile({required this.car, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final wirePreview = [
      if (car.starter.isNotEmpty) 'Ст: ${car.starter.raw}',
      if (car.fuelPump.isNotEmpty) 'Бн: ${car.fuelPump.raw}',
    ].join(' • ');

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        onTap: onTap,
        title: Text(
          car.displayTitle,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (car.side.isNotEmpty)
              Text(
                car.side.raw,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            if (wirePreview.isNotEmpty)
              Text(
                wirePreview,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (car.hasPhoto)
              const Padding(
                padding: EdgeInsets.only(right: 6),
                child: Icon(Icons.photo_outlined, size: 20, color: Colors.teal),
              ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}
