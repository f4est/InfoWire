import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../state/app_state.dart';
import '../utils/normalizer.dart';

class _SheetPreviewRow {
  final String docId;
  final String brand;
  final String model;
  final String year;
  final String starter;
  final String fuelPump;
  final String ignition;
  final String plus;
  final String minus;
  final String side;

  const _SheetPreviewRow({
    required this.docId,
    required this.brand,
    required this.model,
    required this.year,
    required this.starter,
    required this.fuelPump,
    required this.ignition,
    required this.plus,
    required this.minus,
    required this.side,
  });

  factory _SheetPreviewRow.fromMap(Map<String, dynamic> map) {
    return _SheetPreviewRow(
      docId: (map['docId'] ?? '').toString(),
      brand: (map['brand'] ?? '').toString(),
      model: (map['model'] ?? '').toString(),
      year: (map['year'] ?? '').toString(),
      starter: (map['starter'] ?? '').toString(),
      fuelPump: (map['fuelPump'] ?? '').toString(),
      ignition: (map['ignition'] ?? '').toString(),
      plus: (map['plus'] ?? '').toString(),
      minus: (map['minus'] ?? '').toString(),
      side: (map['side'] ?? '').toString(),
    );
  }
}

class SheetImportTableScreen extends StatefulWidget {
  final AppState appState;

  const SheetImportTableScreen({super.key, required this.appState});

  @override
  State<SheetImportTableScreen> createState() => _SheetImportTableScreenState();
}

class _SheetImportTableScreenState extends State<SheetImportTableScreen> {
  static const _rawPreviewUrl =
      'https://raw.githubusercontent.com/f4est/InfoWire/media/sheet_preview.json';
  static const _cdnPreviewUrl =
      'https://cdn.jsdelivr.net/gh/f4est/InfoWire@media/sheet_preview.json';

  bool _loading = true;
  bool _saving = false;
  String _query = '';
  bool _onlyExcluded = false;

  List<_SheetPreviewRow> _rows = [];
  Set<String> _ignoredDocIds = {};
  Set<String> _ignoredBrands = {};
  bool _importStarter = true;
  bool _importFuelPump = true;
  bool _importIgnition = true;
  bool _importPlus = true;
  bool _importMinus = true;
  bool _importSide = true;
  bool _onlyFillEmpty = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    try {
      final cfgSnap = await FirebaseFirestore.instance
          .collection('app_settings')
          .doc('sheet_import_config')
          .get();
      final cfg = cfgSnap.exists ? (cfgSnap.data() ?? {}) : <String, dynamic>{};

      _importStarter = cfg['importStarter'] != false;
      _importFuelPump = cfg['importFuelPump'] != false;
      _importIgnition = cfg['importIgnition'] != false;
      _importPlus = cfg['importPlus'] != false;
      _importMinus = cfg['importMinus'] != false;
      _importSide = cfg['importSide'] != false;
      _onlyFillEmpty = cfg['onlyFillEmpty'] == true;
      _ignoredDocIds = (cfg['ignoredDocIds'] is List)
          ? (cfg['ignoredDocIds'] as List)
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toSet()
          : <String>{};
      _ignoredBrands = (cfg['ignoredBrands'] is List)
          ? (cfg['ignoredBrands'] as List)
              .map((e) => normalizeText(e.toString()))
              .where((e) => e.isNotEmpty)
              .toSet()
          : <String>{};

      List<_SheetPreviewRow> loadedRows = [];
      for (final url in [_rawPreviewUrl, _cdnPreviewUrl]) {
        try {
          final res = await http
              .get(Uri.parse(url))
              .timeout(const Duration(seconds: 8));
          if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
            final decoded = jsonDecode(utf8.decode(res.bodyBytes));
            if (decoded is Map && decoded['rows'] is List) {
              loadedRows = (decoded['rows'] as List)
                  .whereType<Map>()
                  .map(
                    (m) =>
                        _SheetPreviewRow.fromMap(Map<String, dynamic>.from(m)),
                  )
                  .toList();
              if (loadedRows.isNotEmpty) break;
            }
          }
        } catch (_) {}
      }

      // Fallback to local Google Sheet / manual models if sheet_preview.json not yet generated
      if (loadedRows.isEmpty) {
        loadedRows = widget.appState.allModels
            .where((m) => m.source != 'starline')
            .map(
              (m) => _SheetPreviewRow(
                docId: m.docId,
                brand: m.brand,
                model: m.model,
                year: m.year,
                starter: m.starter.raw,
                fuelPump: m.fuelPump.raw,
                ignition: m.ignition.raw,
                plus: m.plus.raw,
                minus: m.minus.raw,
                side: m.side.raw,
              ),
            )
            .toList();
      }

      if (mounted) {
        setState(() => _rows = loadedRows);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveConfig() async {
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance
          .collection('app_settings')
          .doc('sheet_import_config')
          .set({
        'importStarter': _importStarter,
        'importFuelPump': _importFuelPump,
        'importIgnition': _importIgnition,
        'importPlus': _importPlus,
        'importMinus': _importMinus,
        'importSide': _importSide,
        'onlyFillEmpty': _onlyFillEmpty,
        'ignoredDocIds': _ignoredDocIds.toList(),
        'ignoredBrands': _ignoredBrands.toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await widget.appState.authService.logAudit(
        actorLogin: widget.appState.currentUser?.login ?? 'admin',
        action: 'Обновил таблицу импорта Google Таблицы',
        target: 'исключено строк: ${_ignoredDocIds.length}',
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Настройки таблицы импорта сохранены')),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка сохранения: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openBrandsFilterDialog() async {
    final brands = _rows
        .map((r) => r.brand.trim())
        .where((b) => b.isNotEmpty)
        .toSet()
        .toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final temp = Set<String>.from(_ignoredBrands);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Марки для импорта'),
          content: SizedBox(
            width: 360,
            height: 380,
            child: ListView.builder(
              itemCount: brands.length,
              itemBuilder: (_, i) {
                final b = brands[i];
                final norm = normalizeText(b);
                final included = !temp.contains(norm);
                return CheckboxListTile(
                  dense: true,
                  title: Text(b),
                  value: included,
                  onChanged: (v) {
                    setLocal(() {
                      if (v == true) {
                        temp.remove(norm);
                      } else {
                        temp.add(norm);
                      }
                    });
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () {
                setState(() => _ignoredBrands = temp);
                Navigator.pop(ctx);
              },
              child: const Text('Применить'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final normQ = normalizeText(_query);
    final filtered = _rows.where((r) {
      final isExcluded = _ignoredDocIds.contains(r.docId) ||
          _ignoredBrands.contains(normalizeText(r.brand));
      if (_onlyExcluded && !isExcluded) return false;
      if (normQ.isEmpty) return true;
      final hay = normalizeText(
        '${r.brand} ${r.model} ${r.year} ${r.starter} ${r.side}',
      );
      return hay.contains(normQ);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text('Таблица импорта (${_rows.length})'),
        actions: [
          TextButton.icon(
            onPressed: _saving || _loading ? null : _saveConfig,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: const Text('Сохранить'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          onChanged: (v) => setState(() => _query = v),
                          decoration: InputDecoration(
                            hintText: 'Поиск по таблице...',
                            prefixIcon: const Icon(Icons.search),
                            isDense: true,
                            filled: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ActionChip(
                        avatar: const Icon(Icons.directions_car_outlined, size: 16),
                        label: Text(
                          _ignoredBrands.isEmpty
                              ? 'Марки'
                              : 'Марки (-${_ignoredBrands.length})',
                        ),
                        onPressed: _rows.isEmpty ? null : _openBrandsFilterDialog,
                      ),
                      const SizedBox(width: 6),
                      FilterChip(
                        label: Text('Скрытые (${_ignoredDocIds.length})'),
                        selected: _onlyExcluded,
                        onSelected: (v) => setState(() => _onlyExcluded = v),
                      ),
                    ],
                  ),
                ),
                // Column toggles (tap to include/exclude whole columns)
                SizedBox(
                  height: 38,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      _colChip('Стартер', _importStarter,
                          (v) => setState(() => _importStarter = v)),
                      _colChip('Бензонасос', _importFuelPump,
                          (v) => setState(() => _importFuelPump = v)),
                      _colChip('Зажигание', _importIgnition,
                          (v) => setState(() => _importIgnition = v)),
                      _colChip('Плюс (+)', _importPlus,
                          (v) => setState(() => _importPlus = v)),
                      _colChip('Минус (-)', _importMinus,
                          (v) => setState(() => _importMinus = v)),
                      _colChip('Сторона', _importSide,
                          (v) => setState(() => _importSide = v)),
                      _colChip('Только пустые', _onlyFillEmpty,
                          (v) => setState(() => _onlyFillEmpty = v)),
                    ],
                  ),
                ),
                const Divider(height: 8),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _rows.isEmpty
                                  ? 'Таблица пока пуста.\nЗапустите импорт Google Таблицы в Actions (после 13:00 по Алматы, когда сбросится лимит Firebase) — после этого здесь появятся все строки.'
                                  : 'Строки не найдены',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : SingleChildScrollView(
                          scrollDirection: Axis.vertical,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              headingRowHeight: 40,
                              dataRowMinHeight: 40,
                              dataRowMaxHeight: 54,
                              columnSpacing: 16,
                              columns: [
                                const DataColumn(label: Text('Импорт')),
                                const DataColumn(label: Text('Марка')),
                                const DataColumn(label: Text('Модель')),
                                const DataColumn(label: Text('Год')),
                                DataColumn(
                                  label: Text(
                                    'Стартер',
                                    style: TextStyle(
                                      color: _importStarter
                                          ? null
                                          : colors.error,
                                      decoration: _importStarter
                                          ? null
                                          : TextDecoration.lineThrough,
                                    ),
                                  ),
                                ),
                                DataColumn(
                                  label: Text(
                                    'Бензонасос',
                                    style: TextStyle(
                                      color: _importFuelPump
                                          ? null
                                          : colors.error,
                                      decoration: _importFuelPump
                                          ? null
                                          : TextDecoration.lineThrough,
                                    ),
                                  ),
                                ),
                                DataColumn(
                                  label: Text(
                                    'Зажигание',
                                    style: TextStyle(
                                      color: _importIgnition
                                          ? null
                                          : colors.error,
                                      decoration: _importIgnition
                                          ? null
                                          : TextDecoration.lineThrough,
                                    ),
                                  ),
                                ),
                                DataColumn(
                                  label: Text(
                                    'Плюс (+)',
                                    style: TextStyle(
                                      color: _importPlus ? null : colors.error,
                                      decoration: _importPlus
                                          ? null
                                          : TextDecoration.lineThrough,
                                    ),
                                  ),
                                ),
                                DataColumn(
                                  label: Text(
                                    'Минус (-)',
                                    style: TextStyle(
                                      color: _importMinus ? null : colors.error,
                                      decoration: _importMinus
                                          ? null
                                          : TextDecoration.lineThrough,
                                    ),
                                  ),
                                ),
                                DataColumn(
                                  label: Text(
                                    'Сторона',
                                    style: TextStyle(
                                      color: _importSide ? null : colors.error,
                                      decoration: _importSide
                                          ? null
                                          : TextDecoration.lineThrough,
                                    ),
                                  ),
                                ),
                              ],
                              rows: filtered.map((r) {
                                final included =
                                    !_ignoredDocIds.contains(r.docId) &&
                                        !_ignoredBrands
                                            .contains(normalizeText(r.brand));
                                TextStyle? cellStyle(bool colEnabled) {
                                  if (!included || !colEnabled) {
                                    return TextStyle(
                                      color: colors.onSurfaceVariant
                                          .withValues(alpha: 0.45),
                                      decoration: TextDecoration.lineThrough,
                                    );
                                  }
                                  return null;
                                }

                                return DataRow(
                                  selected: !included,
                                  cells: [
                                    DataCell(
                                      Checkbox(
                                        value: included,
                                        onChanged: (val) {
                                          setState(() {
                                            if (val == true) {
                                              _ignoredDocIds.remove(r.docId);
                                            } else {
                                              _ignoredDocIds.add(r.docId);
                                            }
                                          });
                                        },
                                      ),
                                    ),
                                    DataCell(
                                      Text(r.brand, style: cellStyle(true)),
                                    ),
                                    DataCell(
                                      Text(r.model, style: cellStyle(true)),
                                    ),
                                    DataCell(
                                      Text(r.year, style: cellStyle(true)),
                                    ),
                                    DataCell(
                                      Text(
                                        r.starter,
                                        style: cellStyle(_importStarter),
                                      ),
                                    ),
                                    DataCell(
                                      Text(
                                        r.fuelPump,
                                        style: cellStyle(_importFuelPump),
                                      ),
                                    ),
                                    DataCell(
                                      Text(
                                        r.ignition,
                                        style: cellStyle(_importIgnition),
                                      ),
                                    ),
                                    DataCell(
                                      Text(
                                        r.plus,
                                        style: cellStyle(_importPlus),
                                      ),
                                    ),
                                    DataCell(
                                      Text(
                                        r.minus,
                                        style: cellStyle(_importMinus),
                                      ),
                                    ),
                                    DataCell(
                                      Text(
                                        r.side,
                                        style: cellStyle(_importSide),
                                      ),
                                    ),
                                  ],
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _colChip(String label, bool active, ValueChanged<bool> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: active,
        visualDensity: VisualDensity.compact,
        onSelected: onChanged,
      ),
    );
  }
}
