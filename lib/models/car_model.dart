import '../utils/normalizer.dart';

class WireField {
  final String raw;
  final String normalized;
  final List<String> variants;

  const WireField({
    required this.raw,
    required this.normalized,
    required this.variants,
  });

  static const empty = WireField(raw: '', normalized: '', variants: []);

  factory WireField.fromRaw(String? rawValue) {
    final parsed = parseFieldWithRaw(rawValue);
    return WireField(
      raw: parsed.raw,
      normalized: parsed.normalized,
      variants: parsed.variants,
    );
  }

  factory WireField.fromMap(dynamic map) {
    if (map is String) {
      return WireField.fromRaw(map);
    }
    if (map is! Map) return empty;
    final raw = (map['raw'] ?? '').toString();
    final normalized = (map['normalized'] ?? normalizeText(raw)).toString();
    final rawVariants = map['variants'];
    final variants = rawVariants is List
        ? rawVariants.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : parseFieldWithRaw(raw).variants;
    return WireField(raw: raw, normalized: normalized, variants: variants);
  }

  Map<String, dynamic> toMap() => {
        'raw': raw,
        'normalized': normalized,
        'variants': variants,
      };

  bool get isNotEmpty => raw.trim().isNotEmpty;
}

class CarModel {
  final String docId;
  final String normalizedKey;
  final String brand;
  final String brandNormalized;
  final String model;
  final String modelNormalized;
  final String modelRaw;
  final String year;
  final String yearNormalized;
  final WireField starter;
  final WireField fuelPump;
  final WireField plus;
  final WireField minus;
  final WireField side;
  final String photoUrl;
  final String notes;
  final bool isManuallyEdited;
  final String source;
  final int updatedAtMillis;

  // Precomputed lowercase search string for instant 0ms filtering in memory
  late final String _searchBlob = [
    brandNormalized,
    modelNormalized,
    yearNormalized,
    starter.normalized,
    fuelPump.normalized,
    plus.normalized,
    minus.normalized,
    side.normalized,
    normalizeText(notes),
  ].join(' ');

  CarModel({
    required this.docId,
    required this.normalizedKey,
    required this.brand,
    required this.brandNormalized,
    required this.model,
    required this.modelNormalized,
    required this.modelRaw,
    required this.year,
    required this.yearNormalized,
    required this.starter,
    required this.fuelPump,
    required this.plus,
    required this.minus,
    required this.side,
    required this.photoUrl,
    required this.notes,
    required this.isManuallyEdited,
    required this.source,
    required this.updatedAtMillis,
  });

  bool get hasPhoto => photoUrl.trim().isNotEmpty;

  String get displayTitle => year.isNotEmpty ? '$brand $model ($year)' : '$brand $model';

  bool matchesQuery(String normalizedQuery) {
    if (normalizedQuery.isEmpty) return true;
    final tokens = normalizedQuery.split(' ').where((t) => t.isNotEmpty);
    for (final token in tokens) {
      if (!_searchBlob.contains(token)) return false;
    }
    return true;
  }

  factory CarModel.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    final wires = (map['wires'] is Map) ? map['wires'] as Map : const {};
    final brand = (map['brand'] ?? '').toString();
    final model = (map['model'] ?? '').toString();
    final year = (map['year'] ?? '').toString();
    final keyInfo = buildDocKeyAndId(brand, model, year);

    int updatedMillis = 0;
    final rawUpdated = map['updatedAt'] ?? map['updatedAtMillis'];
    if (rawUpdated is int) {
      updatedMillis = rawUpdated;
    } else if (rawUpdated != null) {
      // Handle Firestore Timestamp via dynamic .millisecondsSinceEpoch
      try {
        updatedMillis = (rawUpdated as dynamic).millisecondsSinceEpoch as int;
      } catch (_) {}
    }

    return CarModel(
      docId: (map['docId'] ?? fallbackId ?? keyInfo.docId).toString(),
      normalizedKey: (map['normalizedKey'] ?? keyInfo.key).toString(),
      brand: brand,
      brandNormalized: (map['brandNormalized'] ?? keyInfo.normBrand).toString(),
      model: model,
      modelNormalized: (map['modelNormalized'] ?? keyInfo.normModel).toString(),
      modelRaw: (map['modelRaw'] ?? model).toString(),
      year: year,
      yearNormalized: (map['yearNormalized'] ?? keyInfo.normYear).toString(),
      starter: WireField.fromMap(wires['starter']),
      fuelPump: WireField.fromMap(wires['fuelPump']),
      plus: WireField.fromMap(wires['plus']),
      minus: WireField.fromMap(wires['minus']),
      side: WireField.fromMap(map['side']),
      photoUrl: (map['photoUrl'] ?? '').toString(),
      notes: (map['notes'] ?? '').toString(),
      isManuallyEdited: map['isManuallyEdited'] == true,
      source: (map['source'] ?? 'app').toString(),
      updatedAtMillis: updatedMillis,
    );
  }

  Map<String, dynamic> toCacheJson() => {
        'docId': docId,
        'normalizedKey': normalizedKey,
        'brand': brand,
        'brandNormalized': brandNormalized,
        'model': model,
        'modelNormalized': modelNormalized,
        'modelRaw': modelRaw,
        'year': year,
        'yearNormalized': yearNormalized,
        'wires': {
          'starter': starter.toMap(),
          'fuelPump': fuelPump.toMap(),
          'plus': plus.toMap(),
          'minus': minus.toMap(),
        },
        'side': side.toMap(),
        'photoUrl': photoUrl,
        'notes': notes,
        'isManuallyEdited': isManuallyEdited,
        'source': source,
        'updatedAtMillis': updatedAtMillis,
      };

  Map<String, dynamic> toFirestoreMap() => {
        'docId': docId,
        'normalizedKey': normalizedKey,
        'brand': brand,
        'brandNormalized': brandNormalized,
        'model': model,
        'modelNormalized': modelNormalized,
        'modelRaw': modelRaw,
        'year': year,
        'yearNormalized': yearNormalized,
        'wires': {
          'starter': starter.toMap(),
          'fuelPump': fuelPump.toMap(),
          'plus': plus.toMap(),
          'minus': minus.toMap(),
        },
        'side': side.toMap(),
        'photoUrl': photoUrl,
        'notes': notes,
        'isManuallyEdited': isManuallyEdited,
        'source': source,
      };
}

class SyncLogEntry {
  final String id;
  final String status;
  final String timestampIso;
  final int totalRows;
  final int upsertedCount;
  final int preservedManualCount;
  final int durationMs;
  final String error;

  const SyncLogEntry({
    required this.id,
    required this.status,
    required this.timestampIso,
    required this.totalRows,
    required this.upsertedCount,
    required this.preservedManualCount,
    required this.durationMs,
    required this.error,
  });

  factory SyncLogEntry.fromMap(String id, Map<String, dynamic> map) {
    return SyncLogEntry(
      id: id,
      status: (map['status'] ?? 'unknown').toString(),
      timestampIso: (map['timestampIso'] ?? '').toString(),
      totalRows: (map['totalRows'] is num) ? (map['totalRows'] as num).toInt() : 0,
      upsertedCount:
          (map['upsertedCount'] is num) ? (map['upsertedCount'] as num).toInt() : 0,
      preservedManualCount: (map['preservedManualCount'] is num)
          ? (map['preservedManualCount'] as num).toInt()
          : 0,
      durationMs: (map['durationMs'] is num) ? (map['durationMs'] as num).toInt() : 0,
      error: (map['error'] ?? '').toString(),
    );
  }
}
