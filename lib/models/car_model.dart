import '../utils/normalizer.dart';

class WireField {
  final String raw;
  final String normalized;
  final List<String> variants;
  final String photoUrl;

  const WireField({
    required this.raw,
    required this.normalized,
    required this.variants,
    this.photoUrl = '',
  });

  static const empty = WireField(raw: '', normalized: '', variants: []);

  factory WireField.fromRaw(String? rawValue, {String photoUrl = ''}) {
    final parsed = parseFieldWithRaw(rawValue);
    return WireField(
      raw: parsed.raw,
      normalized: parsed.normalized,
      variants: parsed.variants,
      photoUrl: photoUrl.trim(),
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
    final photoUrl = (map['photoUrl'] ?? '').toString().trim();
    return WireField(
      raw: raw,
      normalized: normalized,
      variants: variants,
      photoUrl: photoUrl,
    );
  }

  Map<String, dynamic> toMap() => {
        'raw': raw,
        'normalized': normalized,
        'variants': variants,
        'photoUrl': photoUrl.trim(),
      };

  bool get isNotEmpty => raw.trim().isNotEmpty;
  bool get isEmpty => raw.trim().isEmpty;
  bool get hasPhoto => photoUrl.trim().isNotEmpty;
  bool get hasAnyContent => isNotEmpty || hasPhoto;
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
  final WireField ignition;
  final WireField plus;
  final WireField minus;
  final WireField canH;
  final WireField canL;
  final WireField canPlus;
  final WireField canMinus;
  final WireField side;
  final List<Map<String, dynamic>> starlineSections;
  final String photoUrl;
  final List<String> photos;
  final String autoPhotoUrl;
  final String notes;
  final bool isManuallyEdited;
  final String source;
  final String mainBy;
  final String canBy;
  final int createdAtMillis;
  final int updatedAtMillis;

  static final RegExp _yearRegExp = RegExp(r'(19|20)\d{2}');

  // Precomputed lowercase search string for instant 0ms filtering in memory
  late final String _searchBlob = [
    brandNormalized,
    modelNormalized,
    yearNormalized,
    starter.normalized,
    fuelPump.normalized,
    ignition.normalized,
    plus.normalized,
    minus.normalized,
    canH.normalized,
    canL.normalized,
    canPlus.normalized,
    canMinus.normalized,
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
    this.ignition = WireField.empty,
    required this.plus,
    required this.minus,
    this.canH = WireField.empty,
    this.canL = WireField.empty,
    this.canPlus = WireField.empty,
    this.canMinus = WireField.empty,
    required this.side,
    this.starlineSections = const [],
    required this.photoUrl,
    this.photos = const [],
    this.autoPhotoUrl = '',
    required this.notes,
    required this.isManuallyEdited,
    required this.source,
    this.mainBy = '',
    this.canBy = '',
    this.createdAtMillis = 0,
    required this.updatedAtMillis,
  });

  CarModel copyWith({
    String? mainBy,
    String? canBy,
    int? updatedAtMillis,
  }) {
    return CarModel(
      docId: docId,
      normalizedKey: normalizedKey,
      brand: brand,
      brandNormalized: brandNormalized,
      model: model,
      modelNormalized: modelNormalized,
      modelRaw: modelRaw,
      year: year,
      yearNormalized: yearNormalized,
      starter: starter,
      fuelPump: fuelPump,
      ignition: ignition,
      plus: plus,
      minus: minus,
      canH: canH,
      canL: canL,
      canPlus: canPlus,
      canMinus: canMinus,
      side: side,
      starlineSections: starlineSections,
      photoUrl: photoUrl,
      photos: photos,
      autoPhotoUrl: autoPhotoUrl,
      notes: notes,
      isManuallyEdited: isManuallyEdited,
      source: source,
      mainBy: mainBy ?? this.mainBy,
      canBy: canBy ?? this.canBy,
      createdAtMillis: createdAtMillis,
      updatedAtMillis: updatedAtMillis ?? this.updatedAtMillis,
    );
  }

  List<String> get userPhotos {
    final list = <String>[];
    if (photoUrl.trim().isNotEmpty) list.add(photoUrl.trim());
    for (final p in photos) {
      final trimmed = p.trim();
      if (trimmed.isNotEmpty && !list.contains(trimmed)) {
        list.add(trimmed);
      }
    }
    return list;
  }

  /// User-uploaded photos take priority over auto-fetched photo from network/base.
  List<String> get allPhotos {
    final user = userPhotos;
    if (user.isNotEmpty) return user;
    final auto = autoPhotoUrl.trim();
    if (auto.isNotEmpty) return [auto];
    return const [];
  }

  bool get isAutoPhoto => userPhotos.isEmpty && autoPhotoUrl.trim().isNotEmpty;

  /// Returns all Cloudinary URLs currently referenced by this model (car + wire photos).
  Set<String> allCloudinaryUrls() {
    final urls = <String>{};
    void addIfCloudinary(String url) {
      final trimmed = url.trim();
      if (trimmed.contains('res.cloudinary.com')) {
        urls.add(trimmed);
      }
    }

    for (final p in userPhotos) {
      addIfCloudinary(p);
    }
    for (final w in [
      starter,
      fuelPump,
      ignition,
      plus,
      minus,
      canH,
      canL,
      canPlus,
      canMinus,
    ]) {
      addIfCloudinary(w.photoUrl);
    }
    return urls;
  }

  bool get hasMainPhoto => allPhotos.isNotEmpty;

  String get mainPhotoUrl => allPhotos.isNotEmpty ? allPhotos.first : '';

  bool get hasAnyWirePhoto =>
      starter.hasPhoto ||
      fuelPump.hasPhoto ||
      ignition.hasPhoto ||
      plus.hasPhoto ||
      minus.hasPhoto ||
      canH.hasPhoto ||
      canL.hasPhoto ||
      canPlus.hasPhoto ||
      canMinus.hasPhoto;

  late final bool hasPhoto = hasMainPhoto || hasAnyWirePhoto;

  late final bool hasCanData =
      canH.hasAnyContent ||
      canL.hasAnyContent ||
      canPlus.hasAnyContent ||
      canMinus.hasAnyContent;

  bool get hasStarlineData => starlineSections.isNotEmpty;

  late final bool isIncomplete =
      !starter.hasAnyContent &&
      !fuelPump.hasAnyContent &&
      !ignition.hasAnyContent &&
      !plus.hasAnyContent &&
      !minus.hasAnyContent &&
      !hasCanData;

  late final ({int min, int max})? yearRange = _computeYearRange();

  ({int min, int max})? _computeYearRange() {
    final matches = _yearRegExp.allMatches(year);
    if (matches.isEmpty) return null;
    final nums = matches.map((m) => int.parse(m.group(0)!)).toList()..sort();
    return (min: nums.first, max: nums.last);
  }

  String get displayTitle =>
      year.isNotEmpty ? '$brand $model ($year)' : '$brand $model';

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
    final canWires =
        (map['canWires'] is Map) ? map['canWires'] as Map : const {};
    final brand = (map['brand'] ?? '').toString();
    final model = (map['model'] ?? '').toString();
    final year = (map['year'] ?? '').toString();
    final keyInfo = buildDocKeyAndId(brand, model, year);

    int parseMillis(dynamic raw) {
      if (raw is int) return raw;
      if (raw != null) {
        try {
          return (raw as dynamic).millisecondsSinceEpoch as int;
        } catch (_) {}
      }
      return 0;
    }

    final updatedMillis =
        parseMillis(map['updatedAt'] ?? map['updatedAtMillis']);
    final createdMillis =
        parseMillis(map['createdAt'] ?? map['createdAtMillis']);

    final rawPhotos = map['photos'];
    final photosList = rawPhotos is List
        ? rawPhotos
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];
    final mainPhoto = (map['photoUrl'] ?? '').toString().trim();
    if (mainPhoto.isNotEmpty && !photosList.contains(mainPhoto)) {
      photosList.insert(0, mainPhoto);
    }

    return CarModel(
      docId: (map['docId'] ?? fallbackId ?? keyInfo.docId).toString(),
      normalizedKey: (map['normalizedKey'] ?? keyInfo.key).toString(),
      brand: brand,
      brandNormalized:
          (map['brandNormalized'] ?? keyInfo.normBrand).toString(),
      model: model,
      modelNormalized:
          (map['modelNormalized'] ?? keyInfo.normModel).toString(),
      modelRaw: (map['modelRaw'] ?? model).toString(),
      year: year,
      yearNormalized: (map['yearNormalized'] ?? keyInfo.normYear).toString(),
      starter: WireField.fromMap(wires['starter']),
      fuelPump: WireField.fromMap(wires['fuelPump']),
      ignition: WireField.fromMap(wires['ignition']),
      plus: WireField.fromMap(wires['plus']),
      minus: WireField.fromMap(wires['minus']),
      canH: WireField.fromMap(canWires['canH']),
      canL: WireField.fromMap(canWires['canL']),
      canPlus: WireField.fromMap(canWires['canPlus']),
      canMinus: WireField.fromMap(canWires['canMinus']),
      side: WireField.fromMap(map['side']),
      starlineSections: (map['starlineSections'] is List)
          ? (map['starlineSections'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : const [],
      photoUrl: mainPhoto.isNotEmpty
          ? mainPhoto
          : (photosList.isNotEmpty ? photosList.first : ''),
      photos: photosList,
      autoPhotoUrl: (map['autoPhotoUrl'] ?? '').toString().trim(),
      notes: (map['notes'] ?? '').toString(),
      isManuallyEdited: map['isManuallyEdited'] == true,
      source: (map['source'] ?? 'app').toString(),
      mainBy: (map['mainBy'] ?? '').toString().trim(),
      canBy: (map['canBy'] ?? '').toString().trim(),
      createdAtMillis: createdMillis > 0 ? createdMillis : updatedMillis,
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
          'ignition': ignition.toMap(),
          'plus': plus.toMap(),
          'minus': minus.toMap(),
        },
        'canWires': {
          'canH': canH.toMap(),
          'canL': canL.toMap(),
          'canPlus': canPlus.toMap(),
          'canMinus': canMinus.toMap(),
        },
        'side': side.toMap(),
        'starlineSections': starlineSections,
        'photoUrl': userPhotos.isNotEmpty ? userPhotos.first : '',
        'photos': userPhotos,
        'autoPhotoUrl': autoPhotoUrl.trim(),
        'notes': notes,
        'isManuallyEdited': isManuallyEdited,
        'source': source,
        'mainBy': mainBy.trim(),
        'canBy': canBy.trim(),
        'createdAtMillis': createdAtMillis,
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
          'ignition': ignition.toMap(),
          'plus': plus.toMap(),
          'minus': minus.toMap(),
        },
        'canWires': {
          'canH': canH.toMap(),
          'canL': canL.toMap(),
          'canPlus': canPlus.toMap(),
          'canMinus': canMinus.toMap(),
        },
        'side': side.toMap(),
        'starlineSections': starlineSections,
        'photoUrl': userPhotos.isNotEmpty ? userPhotos.first : '',
        'photos': userPhotos,
        'autoPhotoUrl': autoPhotoUrl.trim(),
        'notes': notes,
        'isManuallyEdited': isManuallyEdited,
        'source': source,
        'mainBy': mainBy.trim(),
        'canBy': canBy.trim(),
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
      totalRows:
          (map['totalRows'] is num) ? (map['totalRows'] as num).toInt() : 0,
      upsertedCount: (map['upsertedCount'] is num)
          ? (map['upsertedCount'] as num).toInt()
          : 0,
      preservedManualCount: (map['preservedManualCount'] is num)
          ? (map['preservedManualCount'] as num).toInt()
          : 0,
      durationMs:
          (map['durationMs'] is num) ? (map['durationMs'] as num).toInt() : 0,
      error: (map['error'] ?? '').toString(),
    );
  }
}
