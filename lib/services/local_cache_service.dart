import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/car_model.dart';
import '../models/tracker_guide.dart';
import '../utils/local_cipher.dart';

List<CarModel> _decodeModelsIsolate(Map<String, String> payload) {
  final raw = payload['raw'] ?? '';
  final secret = payload['secret'] ?? '';
  final content = LocalCipher.decryptText(raw, secret);
  if (content == null || content.trim().isEmpty) return [];
  final decoded = jsonDecode(content);
  if (decoded is! List) return [];
  return decoded
      .whereType<Map>()
      .map((e) => CarModel.fromMap(Map<String, dynamic>.from(e)))
      .toList();
}

String _encodeModelsIsolate(Map<String, dynamic> payload) {
  final modelsJson = payload['modelsJson'] as List<Map<String, dynamic>>;
  final secret = payload['secret'] as String;
  final encoded = jsonEncode(modelsJson);
  return LocalCipher.encryptText(encoded, secret);
}

class LocalCacheService {
  static const _cacheFileName = 'car_models_cache.json';
  static const _trackersCacheFileName = 'tracker_guides_cache.json';
  static const _keyLastSyncMillis = 'last_sync_millis';
  static const _keyGithubRepo = 'github_repo';
  static const _keyCloudinaryCloud = 'cloudinary_cloud_name';
  static const _keyCloudinaryPreset = 'cloudinary_upload_preset';
  static const _keyNightAutoUpdate = 'night_auto_update';
  static const _keyLastNightCheckDay = 'last_night_check_day';
  static const _keyThemeMode = 'app_theme_mode';
  static const _keyLanguageCode = 'app_language_code';
  static const _keyCompactMode = 'app_compact_mode';
  static const _keyListDensity = 'app_list_density';
  static const _keyShowPhotosInList = 'app_show_photos_in_list';
  static const _keyShowWireColors = 'app_show_wire_colors';
  static const _keyHideEmptyWires = 'app_hide_empty_wires';
  static const _keyLargeText = 'app_large_text';
  static const _keyFontScale = 'app_font_scale';
  static const _keyAutoSyncOnResume = 'app_auto_sync_resume';
  static const _keyWatermarkEnabled = 'app_watermark_enabled';
  static const _keyDiscountK = 'app_discount_k';

  Future<String> _getDeviceSecret() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('auth_device_install_id');
    if (id == null || id.isEmpty) {
      final rand = Random.secure();
      final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
      id = sha256.convert(bytes).toString().substring(0, 16);
      await prefs.setString('auth_device_install_id', id);
    }
    return id;
  }

  Future<File> _getCacheFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_cacheFileName');
  }

  Future<List<CarModel>> loadCachedModels() async {
    try {
      final file = await _getCacheFile();
      if (!await file.exists()) return [];
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return [];
      final secret = await _getDeviceSecret();
      return await compute(
        _decodeModelsIsolate,
        {'raw': raw, 'secret': secret},
      );
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCachedModels(List<CarModel> models) async {
    try {
      final file = await _getCacheFile();
      final secret = await _getDeviceSecret();
      final modelsJson = models.map((m) => m.toCacheJson()).toList();
      final encrypted = await compute(
        _encodeModelsIsolate,
        {'modelsJson': modelsJson, 'secret': secret},
      );
      await file.writeAsString(encrypted, flush: true);
    } catch (_) {
      // Ignore cache write errors so UI never blocks
    }
  }

  Future<int> getLastSyncMillis() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_keyLastSyncMillis) ?? 0;
  }

  Future<void> setLastSyncMillis(int millis) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyLastSyncMillis, millis);
  }

  static const defaultGithubRepo = 'f4est/InfoWire';
  static const defaultCloudinaryCloudName = 'ugo29luh';
  static const defaultCloudinaryPreset = 'infowire_unsigned';

  Future<String> getGithubRepo() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_keyGithubRepo);
    if (saved == null || saved.trim().isEmpty) {
      return defaultGithubRepo;
    }
    return saved;
  }

  Future<void> setGithubRepo(String repo) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyGithubRepo, repo.trim());
  }

  Future<({String cloudName, String uploadPreset})> getCloudinaryConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final cloud = prefs.getString(_keyCloudinaryCloud);
    final preset = prefs.getString(_keyCloudinaryPreset);
    return (
      cloudName: (cloud == null || cloud.trim().isEmpty)
          ? defaultCloudinaryCloudName
          : cloud,
      uploadPreset: (preset == null || preset.trim().isEmpty)
          ? defaultCloudinaryPreset
          : preset,
    );
  }

  Future<void> setCloudinaryConfig({
    required String cloudName,
    required String uploadPreset,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyCloudinaryCloud, cloudName.trim());
    await prefs.setString(_keyCloudinaryPreset, uploadPreset.trim());
  }

  Future<bool> getNightAutoUpdate() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyNightAutoUpdate) ?? true;
  }

  Future<void> setNightAutoUpdate(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyNightAutoUpdate, enabled);
  }

  Future<String> getLastNightCheckDay() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyLastNightCheckDay) ?? '';
  }

  Future<void> setLastNightCheckDay(String dayKey) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLastNightCheckDay, dayKey);
  }

  Future<String> getThemeModeName() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyThemeMode) ?? 'system';
  }

  Future<void> setThemeModeName(String modeName) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyThemeMode, modeName);
  }

  Future<String> getLanguageCode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyLanguageCode) ?? 'ru';
  }

  Future<void> setLanguageCode(String code) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLanguageCode, code);
  }

  Future<String> getListDensityName() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_keyListDensity);
    if (saved != null) return saved;
    final legacyCompact = prefs.getBool(_keyCompactMode) ?? false;
    return legacyCompact ? 'compact' : 'standard';
  }

  Future<void> setListDensityName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyListDensity, name);
  }

  Future<bool> getShowPhotosInList() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyShowPhotosInList) ?? true;
  }

  Future<void> setShowPhotosInList(bool v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowPhotosInList, v);
  }

  Future<bool> getShowWireColors() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyShowWireColors) ?? true;
  }

  Future<void> setShowWireColors(bool v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowWireColors, v);
  }

  Future<bool> getHideEmptyWires() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyHideEmptyWires) ?? false;
  }

  Future<void> setHideEmptyWires(bool v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyHideEmptyWires, v);
  }

  Future<double> getFontScale() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keyFontScale)) {
      final v = prefs.getDouble(_keyFontScale) ?? 1.0;
      return v.clamp(0.85, 1.30);
    }
    return (prefs.getBool(_keyLargeText) ?? false) ? 1.15 : 1.0;
  }

  Future<void> setFontScale(double v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyFontScale, v.clamp(0.85, 1.30));
  }

  Future<bool> getAutoSyncOnResume() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyAutoSyncOnResume) ?? false;
  }

  Future<void> setAutoSyncOnResume(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoSyncOnResume, enabled);
  }

  Future<bool> getWatermarkEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyWatermarkEnabled) ?? false;
  }

  Future<void> setWatermarkEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyWatermarkEnabled, enabled);
  }

  Future<double> getDiscountPointsPerPercent() async {
    final prefs = await SharedPreferences.getInstance();
    final v = prefs.getDouble(_keyDiscountK) ?? 1.5;
    return v > 0 ? v : 1.5;
  }

  Future<void> setDiscountPointsPerPercent(double k) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyDiscountK, k > 0 ? k : 1.5);
  }

  Future<File> _getTrackersCacheFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_trackersCacheFileName');
  }

  Future<List<TrackerGuide>> loadCachedTrackers() async {
    try {
      final file = await _getTrackersCacheFile();
      if (!await file.exists()) return [];
      final raw = await file.readAsString();
      final secret = await _getDeviceSecret();
      final content = LocalCipher.decryptText(raw, secret);
      if (content == null || content.trim().isEmpty) return [];
      final decoded = jsonDecode(content);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => TrackerGuide.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCachedTrackers(List<TrackerGuide> guides) async {
    try {
      final file = await _getTrackersCacheFile();
      final secret = await _getDeviceSecret();
      final encoded = jsonEncode(guides.map((g) => g.toCacheJson()).toList());
      final encrypted = LocalCipher.encryptText(encoded, secret);
      await file.writeAsString(encrypted, flush: true);
    } catch (_) {}
  }
}
