import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/car_model.dart';
import '../models/tracker_guide.dart';
import 'local_cache_service.dart';

class SyncResult {
  final List<CarModel> models;
  final int updatedCount;
  final String? error;
  final List<TrackerGuide>? trackers;
  final Map<String, String>? brandLogos;

  const SyncResult({
    required this.models,
    required this.updatedCount,
    this.error,
    this.trackers,
    this.brandLogos,
  });
}

class FirestoreSyncService {
  static const _collection = 'car_models';
  static const _trackersCollection = 'tracker_guides';
  static const _logsCollection = 'sync_logs';

  final LocalCacheService _cache;
  bool _firebaseReady = false;
  String? _initError;

  FirestoreSyncService(this._cache);

  bool get isFirebaseReady => _firebaseReady;
  String? get initError => _initError;

  Future<bool> initFirebase() async {
    if (_firebaseReady) return true;
    try {
      await Firebase.initializeApp();
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
      await ensureAnonymousAuth();
      _firebaseReady = true;
      _initError = null;
      return true;
    } catch (e) {
      _firebaseReady = false;
      _initError = e.toString();
      return false;
    }
  }

  /// Ensures the client holds a valid Firebase Auth token for Firestore Rules (`request.auth != null`).
  Future<void> ensureAnonymousAuth() async {
    try {
      final auth = FirebaseAuth.instance;
      if (auth.currentUser == null) {
        await auth.signInAnonymously().timeout(const Duration(seconds: 8));
      }
    } catch (_) {
      // Offline mode continues using cached data; login() will retry when online
    }
  }

  /// Pulls only new/changed documents since lastSyncMillis (or all if first sync).
  Future<SyncResult> syncWithFirestore({
    required List<CarModel> currentModels,
    bool forceFull = false,
  }) async {
    if (!_firebaseReady) {
      final ok = await initFirebase();
      if (!ok) {
        return SyncResult(
          models: currentModels,
          updatedCount: 0,
          error: 'Firebase не настроен (добавьте google-services.json): $_initError',
        );
      }
    }

    try {
      final db = FirebaseFirestore.instance;
      var lastSync = forceFull ? 0 : await _cache.getLastSyncMillis();
      final baseMap = <String, CarModel>{
        if (!forceFull)
          for (final m in currentModels) m.docId: m,
      };

      // Load the free CDN snapshot when cache is empty, incomplete, forceFull,
      // or older than 20 hours so partial caches self-heal automatically.
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final isStale = lastSync > 0 &&
          (nowMs - lastSync) > const Duration(hours: 20).inMilliseconds;
      final hasMojibake = _hasMojibake(currentModels);
      List<TrackerGuide>? bundleTrackers;
      Map<String, String>? bundleLogos;

      var loadedFromBundle = false;
      if (lastSync == 0 ||
          currentModels.length < 20 ||
          forceFull ||
          isStale ||
          hasMojibake) {
        final bundle = await _tryLoadCdnBundle();
        if (bundle != null && bundle.models.isNotEmpty) {
          if (bundle.generatedAtMillis > lastSync ||
              bundle.models.length > baseMap.length ||
              forceFull ||
              hasMojibake) {
            for (final m in bundle.models) {
              baseMap[m.docId] = m;
            }
            if (bundle.generatedAtMillis > lastSync) {
              lastSync = bundle.generatedAtMillis;
            }
            bundleTrackers = bundle.trackers;
            bundleLogos = bundle.brandLogos;
            loadedFromBundle = true;
          }
        }
      }

      // Never allow 100+ new users to fall back to an unbounded 2300+ doc
      // Firestore collection scan if the free CDN bundle temporarily failed.
      if (lastSync == 0 && !forceFull && baseMap.isEmpty) {
        return SyncResult(
          models: currentModels,
          updatedCount: 0,
          error: 'Не удалось загрузить снимок базы. Нажмите «Обновить базу».',
        );
      }

      // If we just hydrated from a fresh CDN bundle (non-manual), skip the
      // extra Firestore query right away; realtime delta listener covers live edits.
      if (loadedFromBundle && !forceFull) {
        final mergedBundle = baseMap.values.toList()
          ..sort((a, b) {
            final brandCmp = a.brandNormalized.compareTo(b.brandNormalized);
            if (brandCmp != 0) return brandCmp;
            final modelCmp = a.modelNormalized.compareTo(b.modelNormalized);
            if (modelCmp != 0) return modelCmp;
            return a.yearNormalized.compareTo(b.yearNormalized);
          });
        await _cache.saveCachedModels(mergedBundle);
        await _cache.setLastSyncMillis(
          lastSync > 0 ? lastSync : DateTime.now().millisecondsSinceEpoch,
        );
        return SyncResult(
          models: mergedBundle,
          updatedCount: 0,
          trackers: bundleTrackers,
          brandLogos: bundleLogos,
        );
      }

      Query<Map<String, dynamic>> query = db.collection(_collection);
      if (lastSync > 0) {
        // 5-second overlap buffer to avoid missing boundary writes
        final threshold = Timestamp.fromMillisecondsSinceEpoch(
          (lastSync - 5000).clamp(0, lastSync),
        );
        query = query.where('updatedAt', isGreaterThan: threshold);
      }

      final snapshot = await query.get(const GetOptions(source: Source.serverAndCache));
      if (snapshot.docs.isEmpty && baseMap.isNotEmpty && !forceFull) {
        final list = baseMap.values.toList();
        await _cache.saveCachedModels(list);
        await _cache.setLastSyncMillis(
          lastSync > 0 ? lastSync : DateTime.now().millisecondsSinceEpoch,
        );
        return SyncResult(
          models: list,
          updatedCount: 0,
          trackers: bundleTrackers,
          brandLogos: bundleLogos,
        );
      }

      int maxUpdated = lastSync;
      for (final doc in snapshot.docs) {
        final model = CarModel.fromMap(doc.data(), fallbackId: doc.id);
        baseMap[model.docId] = model;
        if (model.updatedAtMillis > maxUpdated) {
          maxUpdated = model.updatedAtMillis;
        }
      }

      final merged = baseMap.values.toList()
        ..sort((a, b) {
          final brandCmp = a.brandNormalized.compareTo(b.brandNormalized);
          if (brandCmp != 0) return brandCmp;
          final modelCmp = a.modelNormalized.compareTo(b.modelNormalized);
          if (modelCmp != 0) return modelCmp;
          return a.yearNormalized.compareTo(b.yearNormalized);
        });

      await _cache.saveCachedModels(merged);
      await _cache.setLastSyncMillis(
        maxUpdated > 0 ? maxUpdated : DateTime.now().millisecondsSinceEpoch,
      );

      return SyncResult(
        models: merged,
        updatedCount: snapshot.docs.length,
        trackers: bundleTrackers,
        brandLogos: bundleLogos,
      );
    } catch (e) {
      return SyncResult(
        models: currentModels,
        updatedCount: 0,
        error: 'Ошибка синхронизации: $e',
      );
    }
  }

  /// Saves or updates a model in Firestore without losing existing fields.
  Future<String?> upsertModel(CarModel model) async {
    if (!_firebaseReady) {
      final ok = await initFirebase();
      if (!ok) return 'Firebase не настроен: $_initError';
    }
    try {
      final db = FirebaseFirestore.instance;
      final payload = model.toFirestoreMap()
        ..['updatedAt'] = FieldValue.serverTimestamp();
      await db
          .collection(_collection)
          .doc(model.docId)
          .set(payload, SetOptions(merge: true));
      return null;
    } catch (e) {
      return 'Ошибка сохранения в Firestore: $e';
    }
  }

  /// Deletes a model document from Firestore.
  Future<String?> deleteModel(String docId) async {
    if (!_firebaseReady) {
      final ok = await initFirebase();
      if (!ok) return 'Firebase не настроен';
    }
    try {
      await FirebaseFirestore.instance
          .collection(_collection)
          .doc(docId)
          .delete();
      return null;
    } catch (e) {
      return 'Ошибка удаления из Firestore: $e';
    }
  }

  Future<List<SyncLogEntry>> fetchSyncLogs({int limit = 10}) async {
    if (!_firebaseReady) {
      final ok = await initFirebase();
      if (!ok) return [];
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection(_logsCollection)
          .orderBy('timestamp', descending: true)
          .limit(limit)
          .get();
      return snap.docs
          .map((d) => SyncLogEntry.fromMap(d.id, d.data()))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<TrackerGuide>> fetchTrackerGuides() async {
    if (!_firebaseReady) {
      final ok = await initFirebase();
      if (!ok) return [];
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection(_trackersCollection)
          .get();
      final list = snap.docs
          .map((d) => TrackerGuide.fromMap(d.data(), fallbackId: d.id))
          .toList()
        ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      await _cache.saveCachedTrackers(list);
      return list;
    } catch (_) {
      return _cache.loadCachedTrackers();
    }
  }

  Future<String?> upsertTrackerGuide(TrackerGuide guide) async {
    if (!_firebaseReady) {
      final ok = await initFirebase();
      if (!ok) return 'Firebase не настроен';
    }
    try {
      final payload = guide.toFirestoreMap()
        ..['updatedAt'] = FieldValue.serverTimestamp();
      if (guide.createdAtMillis > 0) {
        payload['createdAtMillis'] = guide.createdAtMillis;
      }
      await FirebaseFirestore.instance
          .collection(_trackersCollection)
          .doc(guide.id)
          .set(payload, SetOptions(merge: true));
      return null;
    } catch (e) {
      return 'Ошибка сохранения: $e';
    }
  }

  Future<String?> deleteTrackerGuide(String id) async {
    if (!_firebaseReady) {
      final ok = await initFirebase();
      if (!ok) return 'Firebase не настроен';
    }
    try {
      await FirebaseFirestore.instance
          .collection(_trackersCollection)
          .doc(id)
          .delete();
      return null;
    } catch (e) {
      return 'Ошибка удаления: $e';
    }
  }

  static const _rawBundleUrl =
      'https://raw.githubusercontent.com/f4est/InfoWire/media/cars_bundle.json';
  static const _cdnBundleUrl =
      'https://cdn.jsdelivr.net/gh/f4est/InfoWire@media/cars_bundle.json';

  static bool _hasMojibake(List<CarModel> models) {
    for (final m in models) {
      final sample = '${m.side.raw}${m.fuelPump.raw}${m.canH.raw}';
      if (sample.contains('Ð') ||
          sample.contains('Đ') ||
          sample.contains('Ñ')) {
        return true;
      }
    }
    return false;
  }

  Future<
      ({
        List<CarModel> models,
        List<TrackerGuide> trackers,
        Map<String, String> brandLogos,
        int generatedAtMillis,
      })?> _tryLoadCdnBundle() async {
    for (final url in [_rawBundleUrl, _cdnBundleUrl]) {
      try {
        final res = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          final body = utf8.decode(res.bodyBytes);
          final parsed = await compute(_parseCdnBundleIsolate, body);
          if (parsed != null && parsed.models.isNotEmpty) return parsed;
        }
      } catch (_) {}
    }
    return null;
  }
}

({
  List<CarModel> models,
  List<TrackerGuide> trackers,
  Map<String, String> brandLogos,
  int generatedAtMillis,
})? _parseCdnBundleIsolate(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map) return null;
  final rawModels = decoded['models'];
  if (rawModels is! List) return null;
  final genMs = (decoded['generatedAtMillis'] is num)
      ? (decoded['generatedAtMillis'] as num).toInt()
      : 0;
  final models = rawModels
      .whereType<Map>()
      .map((m) => CarModel.fromMap(Map<String, dynamic>.from(m)))
      .toList();

  final rawTrackers = decoded['trackers'];
  final trackers = rawTrackers is List
      ? rawTrackers
          .whereType<Map>()
          .map((t) => TrackerGuide.fromMap(Map<String, dynamic>.from(t)))
          .toList()
      : <TrackerGuide>[];

  final rawLogos = decoded['brandLogos'];
  final brandLogos = <String, String>{};
  if (rawLogos is Map) {
    for (final e in rawLogos.entries) {
      final v = e.value.toString().trim();
      if (v.isNotEmpty) brandLogos[e.key.toString()] = v;
    }
  }

  return (
    models: models,
    trackers: trackers,
    brandLogos: brandLogos,
    generatedAtMillis: genMs,
  );
}
