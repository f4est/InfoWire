import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../l10n/app_strings.dart';
import '../models/app_user.dart';
import '../models/car_model.dart';
import '../models/pending_change.dart';
import '../models/tracker_guide.dart';
import '../services/app_update_service.dart';
import '../services/auth_service.dart';
import '../services/brand_logo_service.dart';
import '../services/firestore_sync_service.dart';
import '../services/local_cache_service.dart';
import '../utils/contribution_scoring.dart';
import '../utils/normalizer.dart';

enum SortMode {
  nameAsc,
  nameDesc,
  newestFirst,
  oldestFirst,
}

enum ListViewDensity {
  compact,
  standard,
  large,
}

enum CanFilterMode {
  withoutCan,
  withCan,
  all,
}

class AppState extends ChangeNotifier {
  final LocalCacheService cacheService;
  final FirestoreSyncService syncService;
  final BrandLogoService brandLogoService = BrandLogoService();
  final AuthService authService = AuthService();
  final AppUpdateService _updateService = AppUpdateService();

  AppReleaseInfo? _availableUpdate;
  bool _updateDismissed = false;
  bool _isDownloadingUpdate = false;
  double _updateDownloadProgress = 0.0;
  String? _downloadedApkPath;
  String? _updateError;
  int _lastUpdateCheckMillis = 0;
  Timer? _updatePollTimer;

  AppUser? _currentUser;
  bool _isAuthChecking = true;
  int _pendingCount = 0;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _pendingSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _modelsSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _settingsSub;
  String _listeningLogin = '';
  bool _listeningPending = false;

  // Anti-scraping sliding window (5 minutes)
  final List<int> _recentCardViews = [];
  int _lastScrapingAlertMillis = 0;

  List<CarModel> _allModels = [];
  List<CarModel> _filteredModels = [];
  List<CarModel> _incompleteModels = [];
  List<TrackerGuide> _trackerGuides = [];
  List<String> _brands = [];
  Map<String, int> _brandCounts = {};
  Map<String, String> _brandLogos = {};
  Timer? _cacheSaveTimer;

  String _searchQuery = '';
  SortMode _sortMode = SortMode.nameAsc;
  ThemeMode _themeMode = ThemeMode.system;
  String _languageCode = 'ru';
  ListViewDensity _listDensity = ListViewDensity.standard;
  bool _showPhotosInList = true;
  bool _showWireColors = true;
  bool _hideEmptyWires = false;
  double _fontScale = 1.0;
  bool _autoSyncOnResume = false;
  int _lastSilentSyncMillis = 0;
  int _lastContribRefreshMillis = 0;
  bool _watermarkEnabled = false;
  double _discountPointsPerPercent = 1.5;
  List<PendingChange> _myApprovedContributions = [];
  bool _isOffline = false;

  // Multi-select include/exclude filters
  Set<String> _selectedBrands = {};
  bool _excludeBrands = false;

  Set<String> _selectedSides = {};
  bool _excludeSides = false;

  int _minAvailableYear = 1990;
  int _maxAvailableYear = DateTime.now().year + 1;
  int? _filterYearStart;
  int? _filterYearEnd;
  bool _excludeYearRange = false;
  bool _includeWithoutYear = true;

  bool _onlyWithPhoto = false;
  CanFilterMode _canFilterMode = CanFilterMode.withoutCan;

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
  List<CarModel> get incompleteModels => _incompleteModels;
  List<TrackerGuide> get trackerGuides => _trackerGuides;
  List<String> get brands => _brands;
  Map<String, int> get brandCounts => _brandCounts;
  Map<String, String> get brandLogos => _brandLogos;

  String get searchQuery => _searchQuery;
  SortMode get sortMode => _sortMode;
  ThemeMode get themeMode => _themeMode;
  String get languageCode => _languageCode;
  ListViewDensity get listDensity => _listDensity;
  bool get showPhotosInList => _showPhotosInList;
  bool get showWireColors => _showWireColors;
  bool get hideEmptyWires => _hideEmptyWires;
  double get fontScale => _fontScale;
  bool get autoSyncOnResume => _autoSyncOnResume;
  bool get isOffline => _isOffline;
  bool get isScreenProtected =>
      !((_currentUser?.isSuperAdmin ?? false) || permissions.canScreenshot);
  bool get effectiveWatermarkEnabled => _watermarkEnabled;
  bool get rawWatermarkEnabled => _watermarkEnabled;
  double get discountPointsPerPercent => _discountPointsPerPercent;
  List<PendingChange> get myApprovedContributions => _myApprovedContributions;
  List<PendingChange> get activeApprovedContributions {
    if (_allModels.isEmpty) return _myApprovedContributions;
    final existingIds = _allModels.map((m) => m.docId).toSet();
    return _myApprovedContributions
        .where(
          (c) =>
              existingIds.contains(c.targetDocId) ||
              existingIds.contains(c.car.docId),
        )
        .toList();
  }

  int get myContributionPoints => activeApprovedContributions.fold<int>(
        0,
        (total, c) => total + c.effectivePoints,
      );
  int get myDiscountPercent =>
      calculateDiscountPercent(myContributionPoints, _discountPointsPerPercent);

  String tr(String key) => AppStrings.get(_languageCode, key);

  Set<String> get selectedBrands => _selectedBrands;
  bool get excludeBrands => _excludeBrands;

  Set<String> get selectedSides => _selectedSides;
  bool get excludeSides => _excludeSides;

  int get minAvailableYear => _minAvailableYear;
  int get maxAvailableYear => _maxAvailableYear;
  int? get filterYearStart => _filterYearStart;
  int? get filterYearEnd => _filterYearEnd;
  bool get excludeYearRange => _excludeYearRange;
  bool get includeWithoutYear => _includeWithoutYear;

  bool get onlyWithPhoto => _onlyWithPhoto;

  bool get isInitialLoading => _isInitialLoading;
  bool get isAuthChecking => _isAuthChecking;
  bool get isLoggedIn => _currentUser != null;
  AppUser? get currentUser => _currentUser;
  UserPermissions get permissions =>
      _currentUser?.effectivePermissions ?? const UserPermissions();
  int get pendingCount => _pendingCount;
  bool get isSyncing => _isSyncing;
  int get lastSyncMillis => _lastSyncMillis;
  String? get lastSyncError => _lastSyncError;

  AppReleaseInfo? get availableUpdate => _availableUpdate;
  bool get showUpdateBanner =>
      _availableUpdate != null && _availableUpdate!.hasUpdate && !_updateDismissed;
  bool get isDownloadingUpdate => _isDownloadingUpdate;
  double get updateDownloadProgress => _updateDownloadProgress;
  bool get isUpdateReadyToInstall =>
      _downloadedApkPath != null && _downloadedApkPath!.isNotEmpty;
  String? get updateError => _updateError;

  int get activeFilterCount {
    int count = 0;
    if (_selectedBrands.isNotEmpty) count++;
    if (_selectedSides.isNotEmpty) count++;
    if (_filterYearStart != null || _filterYearEnd != null) count++;
    if (_onlyWithPhoto) count++;
    return count;
  }

  String resolveBrandLogo(String brand) =>
      brandLogoService.resolveLogoUrl(brand, _brandLogos);

  Future<void> init() async {
    try {
      final savedTheme = await cacheService.getThemeModeName();
      _themeMode = switch (savedTheme) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      _languageCode = await cacheService.getLanguageCode();
      final densityName = await cacheService.getListDensityName();
      _listDensity = switch (densityName) {
        'compact' => ListViewDensity.compact,
        'large' => ListViewDensity.large,
        _ => ListViewDensity.standard,
      };
      _showPhotosInList = await cacheService.getShowPhotosInList();
      _showWireColors = await cacheService.getShowWireColors();
      _hideEmptyWires = await cacheService.getHideEmptyWires();
      _fontScale = await cacheService.getFontScale();
      _autoSyncOnResume = await cacheService.getAutoSyncOnResume();
      _watermarkEnabled = await cacheService.getWatermarkEnabled();
      _discountPointsPerPercent =
          await cacheService.getDiscountPointsPerPercent();

      _allModels = await cacheService.loadCachedModels();
      _trackerGuides = await cacheService.loadCachedTrackers();
      _brandLogos = await brandLogoService.loadCachedLogos();
      _lastSyncMillis = await cacheService.getLastSyncMillis();
      _rebuildDerivedState();

      final savedLogin = await authService.getSavedLogin();
      if (savedLogin.isNotEmpty) {
        final cachedUser = await authService.loadCachedUser();
        if (cachedUser != null &&
            cachedUser.loginNormalized == savedLogin &&
            !cachedUser.isBlocked &&
            !cachedUser.isExpired) {
          _currentUser = cachedUser;
          _isOffline = true;
          _isAuthChecking = false;
          _isInitialLoading = false;
          notifyListeners();
          unawaited(authService.applyScreenProtection(isScreenProtected));
        }
      } else {
        _isAuthChecking = false;
        _isInitialLoading = false;
        notifyListeners();
      }

      final fbOk = await syncService.initFirebase();
      if (savedLogin.isNotEmpty) {
        if (fbOk) {
          final session = await authService.refreshSession(savedLogin);
          _currentUser = session.user;
          _isOffline = session.isOffline;
          if (_currentUser == null && !session.isOffline) {
            await authService.clearSessionLogin();
          }
        } else if (_currentUser == null) {
          _currentUser = await authService.loadCachedUser();
          _isOffline = true;
        }
      }
      await authService.applyScreenProtection(isScreenProtected);
    } catch (_) {
      // Never crash or hang on startup errors
    } finally {
      _isInitialLoading = false;
      _isAuthChecking = false;
      notifyListeners();
    }

    if (_currentUser != null && !_isOffline) {
      await syncNow(silent: true);
    }
    if (_currentUser != null && syncService.isFirebaseReady) {
      _startRealtimeListeners();
      unawaited(refreshMyContributions());
    }
    unawaited(checkForAppUpdate(silent: true));
  }

  Future<void> checkForAppUpdate({bool silent = true}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (silent && now - _lastUpdateCheckMillis < const Duration(hours: 2).inMilliseconds) {
      return;
    }
    _lastUpdateCheckMillis = now;
    try {
      final info = await _updateService.checkForUpdate(
        LocalCacheService.defaultGithubRepo,
      );
      _availableUpdate = info;
      if (info.hasUpdate) {
        _updateDismissed = false;
        final bg = await _updateService.getBackgroundDownloadStatus(
          info.latestVersion,
        );
        if (bg.status == 'completed' && bg.path.isNotEmpty) {
          _downloadedApkPath = bg.path;
          _isDownloadingUpdate = false;
          _updateDownloadProgress = 1.0;
        } else if (bg.status == 'running') {
          _isDownloadingUpdate = true;
          _updateDownloadProgress = bg.progress;
          _startUpdatePolling(info.latestVersion);
        } else {
          // Automatically start OS-level background download so APK is ready
          final started = await _updateService.startBackgroundDownload(info);
          if (started.status == 'completed' && started.path.isNotEmpty) {
            _downloadedApkPath = started.path;
            _isDownloadingUpdate = false;
            _updateDownloadProgress = 1.0;
          } else if (started.status == 'running') {
            _isDownloadingUpdate = true;
            _updateDownloadProgress = started.progress;
            _startUpdatePolling(info.latestVersion);
          }
        }
      }
      notifyListeners();
    } catch (_) {
      // Ignore background update check errors
    }
  }

  void _startUpdatePolling(String version) {
    _updatePollTimer?.cancel();
    _updatePollTimer = Timer.periodic(const Duration(milliseconds: 1500), (t) async {
      final bg = await _updateService.getBackgroundDownloadStatus(version);
      if (bg.status == 'completed' && bg.path.isNotEmpty) {
        t.cancel();
        _downloadedApkPath = bg.path;
        _isDownloadingUpdate = false;
        _updateDownloadProgress = 1.0;
        notifyListeners();
      } else if (bg.status == 'running') {
        _updateDownloadProgress = bg.progress;
        notifyListeners();
      } else if (bg.status == 'failed') {
        t.cancel();
        _isDownloadingUpdate = false;
        notifyListeners();
      }
    });
  }

  void dismissUpdateBanner() {
    _updateDismissed = true;
    notifyListeners();
  }

  Future<void> startOneTapUpdate() async {
    final info = _availableUpdate;
    if (info == null || !info.hasUpdate) return;
    _updateError = null;

    if (_downloadedApkPath != null && _downloadedApkPath!.isNotEmpty) {
      try {
        await _updateService.installApkFile(_downloadedApkPath!);
      } catch (e) {
        _updateError = 'Ошибка установки: $e';
        notifyListeners();
      }
      return;
    }

    if (_isDownloadingUpdate) return;

    final bg = await _updateService.startBackgroundDownload(info);
    if (bg.status == 'completed' && bg.path.isNotEmpty) {
      _downloadedApkPath = bg.path;
      _updateDownloadProgress = 1.0;
      notifyListeners();
      await _updateService.installApkFile(bg.path);
      return;
    }
    if (bg.status == 'running') {
      _isDownloadingUpdate = true;
      _updateDownloadProgress = bg.progress;
      notifyListeners();
      _startUpdatePolling(info.latestVersion);
      return;
    }

    // Fallback HTTP downloader with Range resume
    _isDownloadingUpdate = true;
    _updateDownloadProgress = 0.0;
    notifyListeners();
    try {
      await _updateService.downloadAndInstallApk(
        apkUrl: info.apkDownloadUrl,
        version: info.latestVersion,
        onProgress: (p) {
          _updateDownloadProgress = p;
          notifyListeners();
        },
      );
    } catch (e) {
      _updateError = 'Ошибка обновления: $e';
    } finally {
      _isDownloadingUpdate = false;
      notifyListeners();
    }
  }

  Future<void> setLanguageCode(String code) async {
    _languageCode = code;
    notifyListeners();
    await cacheService.setLanguageCode(code);
  }

  Future<void> setListDensity(ListViewDensity density) async {
    _listDensity = density;
    notifyListeners();
    await cacheService.setListDensityName(density.name);
  }

  Future<void> setShowPhotosInList(bool enabled) async {
    _showPhotosInList = enabled;
    notifyListeners();
    await cacheService.setShowPhotosInList(enabled);
  }

  Future<void> setShowWireColors(bool enabled) async {
    _showWireColors = enabled;
    notifyListeners();
    await cacheService.setShowWireColors(enabled);
  }

  Future<void> setHideEmptyWires(bool enabled) async {
    _hideEmptyWires = enabled;
    notifyListeners();
    await cacheService.setHideEmptyWires(enabled);
  }

  Future<void> setFontScale(double scale) async {
    final clamped = scale.clamp(0.85, 1.30);
    _fontScale = clamped;
    notifyListeners();
    await cacheService.setFontScale(clamped);
  }

  Future<void> setAutoSyncOnResume(bool enabled) async {
    _autoSyncOnResume = enabled;
    notifyListeners();
    await cacheService.setAutoSyncOnResume(enabled);
  }

  Future<void> setWatermarkEnabled(bool enabled) async {
    _watermarkEnabled = enabled;
    notifyListeners();
    await cacheService.setWatermarkEnabled(enabled);
    if (syncService.isFirebaseReady) {
      try {
        await FirebaseFirestore.instance
            .collection('app_settings')
            .doc('global')
            .set(
          {
            'watermarkEnabled': enabled,
            'updatedBy': _currentUser?.login ?? '',
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      } catch (_) {}
    }
  }

  Future<void> setDiscountPointsPerPercent(double k) async {
    final safeK = k > 0 ? k : 1.5;
    _discountPointsPerPercent = safeK;
    notifyListeners();
    await cacheService.setDiscountPointsPerPercent(safeK);
    if (syncService.isFirebaseReady) {
      try {
        await FirebaseFirestore.instance
            .collection('app_settings')
            .doc('global')
            .set(
          {
            'discountPointsPerPercent': safeK,
            'updatedBy': _currentUser?.login ?? '',
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      } catch (_) {}
    }
  }

  Future<void> refreshMyContributions({bool force = false}) async {
    final login = _currentUser?.login ?? '';
    if (login.isEmpty || !syncService.isFirebaseReady) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force &&
        _lastContribRefreshMillis > 0 &&
        now - _lastContribRefreshMillis <
            const Duration(minutes: 15).inMilliseconds) {
      return;
    }
    _lastContribRefreshMillis = now;
    final items = await authService.fetchApprovedContributions(proposedBy: login);
    _myApprovedContributions = items;
    notifyListeners();
  }

  Future<void> login(String loginText, String password) async {
    await syncService.initFirebase();
    final user = await authService.login(loginText, password);
    _currentUser = user;
    await authService.applyScreenProtection(isScreenProtected);
    notifyListeners();
    await syncNow(silent: true);
    _startRealtimeListeners();
    unawaited(refreshMyContributions());
  }

  Future<void> logout() async {
    final loginName = _currentUser?.login;
    await _stopRealtimeListeners();
    _currentUser = null;
    _pendingCount = 0;
    _myApprovedContributions = [];
    _lastSilentSyncMillis = 0;
    _lastContribRefreshMillis = 0;
    await authService.applyScreenProtection(true);
    notifyListeners();
    await authService.clearSessionLogin();
    if (loginName != null && loginName.isNotEmpty) {
      await authService.logAudit(
        actorLogin: loginName,
        action: 'Выход из приложения',
        target: '',
      );
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    final name = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await cacheService.setThemeModeName(name);
  }

  Future<int> syncNow({bool forceFull = false, bool silent = false}) async {
    if (_isSyncing) return 0;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (silent &&
        !forceFull &&
        _lastSilentSyncMillis > 0 &&
        nowMs - _lastSilentSyncMillis <
            const Duration(minutes: 5).inMilliseconds) {
      return 0;
    }
    if (silent && !forceFull) {
      _lastSilentSyncMillis = nowMs;
    }
    _isSyncing = true;
    if (!silent) _lastSyncError = null;
    notifyListeners();

    final result = await syncService.syncWithFirestore(
      currentModels: _allModels,
      forceFull: forceFull,
    );

    if (syncService.isFirebaseReady) {
      if (_currentUser != null) {
        final session = await authService.refreshSession(
          _currentUser!.loginNormalized,
        );
        _isOffline = session.isOffline;
        if (session.user == null && !session.isOffline) {
          _currentUser = null;
          _pendingCount = 0;
          await authService.clearSessionLogin();
          await authService.applyScreenProtection(true);
          _isSyncing = false;
          notifyListeners();
          return 0;
        }
        if (session.user != null) {
          _currentUser = session.user;
          await authService.applyScreenProtection(isScreenProtected);
        }
        if (!session.isOffline &&
            (_currentUser!.isAdminOrAbove ||
                _currentUser!.effectivePermissions.canApproveChanges)) {
          final pending = await authService.fetchPendingChanges();
          _pendingCount = pending.length;
        } else if (!session.isOffline) {
          _pendingCount = 0;
        }
      }
      if (result.brandLogos != null && result.brandLogos!.isNotEmpty) {
        _brandLogos = result.brandLogos!;
        await brandLogoService.saveCachedLogos(_brandLogos);
      } else if (!_isOffline && (forceFull || _brandLogos.isEmpty)) {
        _brandLogos = await brandLogoService.fetchFromFirestore();
      }
      if (result.trackers != null && result.trackers!.isNotEmpty) {
        _trackerGuides = List<TrackerGuide>.from(result.trackers!)
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
        await cacheService.saveCachedTrackers(_trackerGuides);
      } else if (!_isOffline && (forceFull || _trackerGuides.isEmpty)) {
        _trackerGuides = await syncService.fetchTrackerGuides();
      }
    } else {
      _isOffline = true;
    }

    _allModels = result.models;
    _lastSyncMillis = await cacheService.getLastSyncMillis();
    _lastSyncError = result.error;
    _isSyncing = false;
    _rebuildDerivedState();
    notifyListeners();
    if (_currentUser != null && syncService.isFirebaseReady) {
      _startRealtimeListeners();
      unawaited(refreshMyContributions());
    }
    return result.updatedCount;
  }

  void _startRealtimeListeners() {
    final user = _currentUser;
    if (user == null || !syncService.isFirebaseReady) return;
    final canApprove =
        user.isAdminOrAbove || user.effectivePermissions.canApproveChanges;

    if (_listeningLogin == user.loginNormalized &&
        _modelsSub != null &&
        _listeningPending == canApprove) {
      return;
    }

    _stopRealtimeListenersSync();
    _listeningLogin = user.loginNormalized;
    _listeningPending = canApprove;

    try {
      final db = FirebaseFirestore.instance;
      final sinceMs = _lastSyncMillis > 0
          ? (_lastSyncMillis - 5000).clamp(0, _lastSyncMillis)
          : DateTime.now().millisecondsSinceEpoch;
      final modelsQuery = db.collection('car_models').where(
            'updatedAt',
            isGreaterThan: Timestamp.fromMillisecondsSinceEpoch(sinceMs),
          );

      _modelsSub = modelsQuery.snapshots().listen(
        (snap) {
          if (snap.metadata.isFromCache && _allModels.isNotEmpty) return;
          if (snap.docChanges.isEmpty) return;
          final map = {for (final m in _allModels) m.docId: m};
          var changed = false;
          for (final change in snap.docChanges) {
            final data = change.doc.data();
            if (change.type == DocumentChangeType.removed) {
              if (map.remove(change.doc.id) != null) changed = true;
            } else if (data != null) {
              map[change.doc.id] =
                  CarModel.fromMap(data, fallbackId: change.doc.id);
              changed = true;
            }
          }
          if (changed) {
            _allModels = map.values.toList();
            _isOffline = false;
            _rebuildDerivedState();
            notifyListeners();
            _scheduleCacheSave();
          }
        },
        onError: (_) {},
      );

      _userSub = db
          .collection('app_users')
          .doc(user.loginNormalized)
          .snapshots()
          .listen(
        (doc) async {
          if (!doc.exists || doc.data() == null) return;
          final updated = AppUser.fromMap(doc.data()!);
          final dev = await authService.getDeviceIdentity();
          if (updated.isBlocked ||
              updated.isExpired ||
              !updated.isDeviceAllowed(dev.deviceId)) {
            await logout();
            return;
          }
          final prevProtected = isScreenProtected;
          _currentUser = updated;
          await authService.saveCachedUser(updated);
          if (prevProtected != isScreenProtected) {
            await authService.applyScreenProtection(isScreenProtected);
          }
          notifyListeners();
          final nowCanApprove = updated.isAdminOrAbove ||
              updated.effectivePermissions.canApproveChanges;
          if (nowCanApprove != _listeningPending) {
            _startRealtimeListeners();
          }
        },
        onError: (_) {},
      );

      if (canApprove) {
        _pendingSub = db
            .collection('pending_changes')
            .where('status', isEqualTo: 'pending')
            .snapshots()
            .listen(
          (snap) {
            if (_pendingCount != snap.docs.length) {
              _pendingCount = snap.docs.length;
              notifyListeners();
            }
          },
          onError: (_) {},
        );
      } else {
        _pendingCount = 0;
      }

      _settingsSub = db
          .collection('app_settings')
          .doc('global')
          .snapshots()
          .listen(
        (doc) async {
          if (!doc.exists || doc.data() == null) return;
          final data = doc.data()!;
          var changed = false;
          final enabled = data['watermarkEnabled'] == true;
          if (_watermarkEnabled != enabled) {
            _watermarkEnabled = enabled;
            await cacheService.setWatermarkEnabled(enabled);
            changed = true;
          }
          final rawK = data['discountPointsPerPercent'];
          if (rawK is num && rawK > 0) {
            final k = rawK.toDouble();
            if ((_discountPointsPerPercent - k).abs() > 0.0001) {
              _discountPointsPerPercent = k;
              await cacheService.setDiscountPointsPerPercent(k);
              changed = true;
            }
          }
          if (changed) notifyListeners();
        },
        onError: (_) {},
      );
    } catch (_) {
      // Ignore if Firestore is unavailable
    }
  }

  void _stopRealtimeListenersSync() {
    _pendingSub?.cancel();
    _pendingSub = null;
    _modelsSub?.cancel();
    _modelsSub = null;
    _userSub?.cancel();
    _userSub = null;
    _settingsSub?.cancel();
    _settingsSub = null;
    _listeningLogin = '';
    _listeningPending = false;
  }

  Future<void> _stopRealtimeListeners() async {
    await _pendingSub?.cancel();
    _pendingSub = null;
    await _modelsSub?.cancel();
    _modelsSub = null;
    await _userSub?.cancel();
    _userSub = null;
    await _settingsSub?.cancel();
    _settingsSub = null;
    _listeningLogin = '';
    _listeningPending = false;
  }

  @override
  void dispose() {
    _updatePollTimer?.cancel();
    _cacheSaveTimer?.cancel();
    _stopRealtimeListenersSync();
    super.dispose();
  }

  Future<void> saveBrandLogo(String brand, String photoUrl) async {
    await brandLogoService.saveBrandLogo(brand, photoUrl);
    _brandLogos[normalizeText(brand)] = photoUrl;
    notifyListeners();
  }

  Future<({bool submittedAsProposal, String? error})> saveModelOrPropose(
    CarModel model, {
    required bool isNew,
  }) async {
    final user = _currentUser;
    if (user == null) {
      return (submittedAsProposal: false, error: 'Необходимо войти в аккаунт');
    }

    if (user.isAdminOrAbove || permissions.canDirectEdit) {
      final prevIdx = _allModels.indexWhere((m) => m.docId == model.docId);
      final previous = prevIdx >= 0 ? _allModels[prevIdx] : null;
      final authorLabel = user.isAdminOrAbove ? 'Admin' : user.login;
      final preserveMain =
          model.mainBy.trim() != (previous?.mainBy.trim() ?? '');
      final preserveCan =
          model.canBy.trim() != (previous?.canBy.trim() ?? '');
      final attributed = applySectionAttribution(
        model,
        authorLabel: authorLabel,
        previous: previous,
        preserveMainBy: preserveMain,
        preserveCanBy: preserveCan,
      );
      final err = await saveModel(attributed);
      await authService.logAudit(
        actorLogin: user.login,
        action: isNew ? 'Добавил модель' : 'Отредактировал модель',
        target: attributed.displayTitle,
      );
      return (submittedAsProposal: false, error: err);
    }

    try {
      await authService.submitPendingChange(
        type: isNew ? 'add' : 'edit',
        car: model,
        proposedBy: user.login,
      );
      return (submittedAsProposal: true, error: null);
    } catch (e) {
      return (submittedAsProposal: false, error: 'Ошибка отправки заявки: $e');
    }
  }

  Future<String?> saveModel(CarModel model) async {
    final idx = _allModels.indexWhere((m) => m.docId == model.docId);
    if (idx >= 0) {
      _allModels[idx] = model;
    } else {
      _allModels.add(model);
    }
    _rebuildDerivedState();
    notifyListeners();
    await cacheService.saveCachedModels(_allModels);

    return syncService.upsertModel(model);
  }

  Future<String?> deleteModel(String docId, {String title = ''}) async {
    final idx = _allModels.indexWhere((m) => m.docId == docId);
    final deletedCar = idx >= 0 ? _allModels[idx] : null;
    _allModels.removeWhere((m) => m.docId == docId);
    _myApprovedContributions.removeWhere(
      (c) => c.targetDocId == docId || c.car.docId == docId,
    );
    _rebuildDerivedState();
    notifyListeners();
    await cacheService.saveCachedModels(_allModels);
    final err = await syncService.deleteModel(docId);
    if (err == null) {
      await authService.cleanupForDeletedCar(
        docId: docId,
        adminLogin: _currentUser?.login ?? '',
        deletedCar: deletedCar,
      );
    }
    if (_currentUser != null) {
      await authService.logAudit(
        actorLogin: _currentUser!.login,
        action: 'Удалил модель',
        target: title.isNotEmpty ? title : docId,
      );
    }
    return err;
  }

  void recordCardView(String title) {
    final user = _currentUser;
    if (user == null || user.isAdminOrAbove) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    const windowMs = 5 * 60 * 1000;
    _recentCardViews.add(now);
    _recentCardViews.removeWhere((t) => now - t > windowMs);

    if (_recentCardViews.length >= 80) {
      // Auto-block on mass scraping attempt
      _currentUser = null;
      _pendingCount = 0;
      notifyListeners();
      authService.clearSessionLogin();
      authService.autoBlockUser(
        user,
        'Открыто ${_recentCardViews.length} карточек за 5 мин',
      );
      return;
    }

    if (_recentCardViews.length >= 40 &&
        now - _lastScrapingAlertMillis > windowMs) {
      _lastScrapingAlertMillis = now;
      authService.logAudit(
        actorLogin: user.login,
        action: 'Подозрительная активность (анти-парсинг)',
        target: 'Открыто ${_recentCardViews.length} карточек за 5 мин (последняя: $title)',
      );
    }
  }

  Future<String?> saveTrackerGuide(TrackerGuide guide) async {
    final idx = _trackerGuides.indexWhere((g) => g.id == guide.id);
    if (idx >= 0) {
      _trackerGuides[idx] = guide;
    } else {
      _trackerGuides.add(guide);
    }
    _trackerGuides.sort(
      (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );
    notifyListeners();
    await cacheService.saveCachedTrackers(_trackerGuides);
    return syncService.upsertTrackerGuide(guide);
  }

  Future<String?> deleteTrackerGuide(String id) async {
    _trackerGuides.removeWhere((g) => g.id == id);
    notifyListeners();
    await cacheService.saveCachedTrackers(_trackerGuides);
    return syncService.deleteTrackerGuide(id);
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    _applyFilters();
    notifyListeners();
  }

  void setSortMode(SortMode mode) {
    _sortMode = mode;
    _applyFilters();
    notifyListeners();
  }

  void applyFilters({
    required Set<String> selectedBrands,
    required bool excludeBrands,
    required Set<String> selectedSides,
    required bool excludeSides,
    required int? yearStart,
    required int? yearEnd,
    required bool excludeYearRange,
    required bool includeWithoutYear,
    required bool onlyWithPhoto,
  }) {
    _selectedBrands = Set<String>.from(selectedBrands);
    _excludeBrands = excludeBrands;
    _selectedSides = Set<String>.from(selectedSides);
    _excludeSides = excludeSides;
    _filterYearStart = yearStart;
    _filterYearEnd = yearEnd;
    _excludeYearRange = excludeYearRange;
    _includeWithoutYear = includeWithoutYear;
    _onlyWithPhoto = onlyWithPhoto;
    _applyFilters();
    notifyListeners();
  }

  CanFilterMode get canFilterMode => _canFilterMode;

  void cycleCanFilterMode() {
    _canFilterMode = switch (_canFilterMode) {
      CanFilterMode.withoutCan => CanFilterMode.withCan,
      CanFilterMode.withCan => CanFilterMode.all,
      CanFilterMode.all => CanFilterMode.withoutCan,
    };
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
    _selectedBrands = {};
    _excludeBrands = false;
    _selectedSides = {};
    _excludeSides = false;
    _filterYearStart = null;
    _filterYearEnd = null;
    _excludeYearRange = false;
    _includeWithoutYear = true;
    _onlyWithPhoto = false;
    _applyFilters();
    notifyListeners();
  }

  void _scheduleCacheSave() {
    _cacheSaveTimer?.cancel();
    _cacheSaveTimer = Timer(const Duration(milliseconds: 1500), () {
      cacheService.saveCachedModels(_allModels);
    });
  }

  void _rebuildDerivedState() {
    final counts = <String, int>{};
    final incomplete = <CarModel>[];
    int minY = 2030;
    int maxY = 1980;
    bool foundAnyYear = false;

    for (final m in _allModels) {
      final b = m.brand.trim();
      if (b.isNotEmpty) {
        counts[b] = (counts[b] ?? 0) + 1;
      }
      if (m.isIncomplete) {
        incomplete.add(m);
      }
      final yr = m.yearRange;
      if (yr != null) {
        foundAnyYear = true;
        if (yr.min < minY) minY = yr.min;
        if (yr.max > maxY) maxY = yr.max;
      }
    }

    _brandCounts = counts;
    _incompleteModels = incomplete;
    _brands = counts.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    if (foundAnyYear && minY <= maxY) {
      _minAvailableYear = minY;
      _maxAvailableYear = maxY;
    } else {
      _minAvailableYear = 1995;
      _maxAvailableYear = DateTime.now().year + 1;
    }

    _applyFilters();
  }

  void _applyFilters() {
    final normQuery = normalizeText(_searchQuery);

    final list = _allModels.where((m) {
      // Cheapest O(1) checks first to skip 3000+ StarLine entries immediately
      if (_canFilterMode == CanFilterMode.withoutCan &&
          m.source == 'starline' &&
          !m.isManuallyEdited &&
          m.starter.isEmpty &&
          m.fuelPump.isEmpty &&
          m.ignition.isEmpty &&
          m.plus.isEmpty &&
          m.minus.isEmpty) {
        return false;
      }
      if (_canFilterMode == CanFilterMode.withCan &&
          !(m.hasCanData || m.hasStarlineData)) {
        return false;
      }
      if (_onlyWithPhoto && !m.hasPhoto) return false;

      // Brand include / exclude
      if (_selectedBrands.isNotEmpty) {
        final match = _selectedBrands.contains(m.brandNormalized);
        if (_excludeBrands && match) return false;
        if (!_excludeBrands && !match) return false;
      }

      if (normQuery.isNotEmpty && !m.matchesQuery(normQuery)) return false;

      // Side include / exclude
      if (_selectedSides.isNotEmpty) {
        final sideText = m.side.normalized;
        final match = _selectedSides.any((token) => sideText.contains(token));
        if (_excludeSides && match) return false;
        if (!_excludeSides && !match) return false;
      }

      // Year range include / exclude
      if (_filterYearStart != null && _filterYearEnd != null) {
        final yr = m.yearRange;
        if (yr == null) {
          if (!_includeWithoutYear) return false;
        } else {
          final overlaps =
              yr.max >= _filterYearStart! && yr.min <= _filterYearEnd!;
          if (_excludeYearRange && overlaps) return false;
          if (!_excludeYearRange && !overlaps) return false;
        }
      }

      return true;
    }).toList();

    list.sort((a, b) {
      switch (_sortMode) {
        case SortMode.nameAsc:
          final bCmp = a.brandNormalized.compareTo(b.brandNormalized);
          if (bCmp != 0) return bCmp;
          final mCmp = a.modelNormalized.compareTo(b.modelNormalized);
          if (mCmp != 0) return mCmp;
          return a.yearNormalized.compareTo(b.yearNormalized);
        case SortMode.nameDesc:
          final bCmp = b.brandNormalized.compareTo(a.brandNormalized);
          if (bCmp != 0) return bCmp;
          final mCmp = b.modelNormalized.compareTo(a.modelNormalized);
          if (mCmp != 0) return mCmp;
          return b.yearNormalized.compareTo(a.yearNormalized);
        case SortMode.newestFirst:
          final tA = a.createdAtMillis > 0 ? a.createdAtMillis : a.updatedAtMillis;
          final tB = b.createdAtMillis > 0 ? b.createdAtMillis : b.updatedAtMillis;
          final cmp = tB.compareTo(tA);
          if (cmp != 0) return cmp;
          return a.brandNormalized.compareTo(b.brandNormalized);
        case SortMode.oldestFirst:
          final tA = a.createdAtMillis > 0 ? a.createdAtMillis : a.updatedAtMillis;
          final tB = b.createdAtMillis > 0 ? b.createdAtMillis : b.updatedAtMillis;
          final cmp = tA.compareTo(tB);
          if (cmp != 0) return cmp;
          return a.brandNormalized.compareTo(b.brandNormalized);
      }
    });

    _filteredModels = list;
  }
}
