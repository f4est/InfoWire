import 'package:flutter/foundation.dart';
import '../models/car_model.dart';
import '../services/firestore_sync_service.dart';
import '../services/local_cache_service.dart';
import '../utils/normalizer.dart';

class AppState extends ChangeNotifier {
  final LocalCacheService cacheService;
  final FirestoreSyncService syncService;

  List<CarModel> _allModels = [];
  List<CarModel> _filteredModels = [];
  List<String> _brands = [];

  String _searchQuery = '';
  String? _selectedBrand;
  String? _selectedSide;
  bool _onlyWithPhoto = false;

  bool _isInitialLoading = true;
  bool _isSyncing = false;
  int _lastSyncMillis = 0;
  String? _lastSyncError;

  AppState({
    required this.cacheService,
    required this.syncService,
  });

  List<CarModel> get filteredModels => _filteredModels;
  List<CarModel> get allModels => _allModels;
  List<String> get brands => _brands;

  String get searchQuery => _searchQuery;
  String? get selectedBrand => _selectedBrand;
  String? get selectedSide => _selectedSide;
  bool get onlyWithPhoto => _onlyWithPhoto;

  bool get isInitialLoading => _isInitialLoading;
  bool get isSyncing => _isSyncing;
  int get lastSyncMillis => _lastSyncMillis;
  String? get lastSyncError => _lastSyncError;

  Future<void> init() async {
    _allModels = await cacheService.loadCachedModels();
    _lastSyncMillis = await cacheService.getLastSyncMillis();
    _rebuildDerivedState();
    _isInitialLoading = false;
    notifyListeners();

    // Pull latest changes from Firestore in the background
    await syncNow(silent: true);
  }

  Future<int> syncNow({bool forceFull = false, bool silent = false}) async {
    if (_isSyncing) return 0;
    _isSyncing = true;
    if (!silent) _lastSyncError = null;
    notifyListeners();

    final result = await syncService.syncWithFirestore(
      currentModels: _allModels,
      forceFull: forceFull,
    );

    _allModels = result.models;
    _lastSyncMillis = await cacheService.getLastSyncMillis();
    _lastSyncError = result.error;
    _isSyncing = false;
    _rebuildDerivedState();
    notifyListeners();
    return result.updatedCount;
  }

  Future<String?> saveModel(CarModel model) async {
    // Optimistic local update for instant responsiveness
    final idx = _allModels.indexWhere((m) => m.docId == model.docId);
    if (idx >= 0) {
      _allModels[idx] = model;
    } else {
      _allModels.add(model);
    }
    _allModels.sort((a, b) {
      final bCmp = a.brandNormalized.compareTo(b.brandNormalized);
      if (bCmp != 0) return bCmp;
      return a.modelNormalized.compareTo(b.modelNormalized);
    });
    _rebuildDerivedState();
    notifyListeners();
    await cacheService.saveCachedModels(_allModels);

    final err = await syncService.upsertModel(model);
    return err;
  }

  Future<String?> deleteModel(String docId) async {
    _allModels.removeWhere((m) => m.docId == docId);
    _rebuildDerivedState();
    notifyListeners();
    await cacheService.saveCachedModels(_allModels);
    return syncService.deleteModel(docId);
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    _applyFilters();
    notifyListeners();
  }

  void setBrandFilter(String? brand) {
    _selectedBrand = (_selectedBrand == brand) ? null : brand;
    _applyFilters();
    notifyListeners();
  }

  void setSideFilter(String? side) {
    _selectedSide = (_selectedSide == side) ? null : side;
    _applyFilters();
    notifyListeners();
  }

  void toggleOnlyWithPhoto() {
    _onlyWithPhoto = !_onlyWithPhoto;
    _applyFilters();
    notifyListeners();
  }

  void clearFilters() {
    _searchQuery = '';
    _selectedBrand = null;
    _selectedSide = null;
    _onlyWithPhoto = false;
    _applyFilters();
    notifyListeners();
  }

  void _rebuildDerivedState() {
    final brandSet = <String>{};
    for (final m in _allModels) {
      if (m.brand.trim().isNotEmpty) brandSet.add(m.brand.trim());
    }
    _brands = brandSet.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    _applyFilters();
  }

  void _applyFilters() {
    final normQuery = normalizeText(_searchQuery);
    final normBrand = _selectedBrand != null ? normalizeText(_selectedBrand) : null;
    final normSide = _selectedSide != null ? normalizeText(_selectedSide) : null;

    _filteredModels = _allModels.where((m) {
      if (normBrand != null && m.brandNormalized != normBrand) return false;
      if (normSide != null && !m.side.normalized.contains(normSide)) return false;
      if (_onlyWithPhoto && !m.hasPhoto) return false;
      if (normQuery.isNotEmpty && !m.matchesQuery(normQuery)) return false;
      return true;
    }).toList();
  }
}
