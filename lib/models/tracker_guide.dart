import '../utils/normalizer.dart';

class TrackerGuide {
  final String id;
  final String title;
  final String description;
  final List<String> photos;
  final int createdAtMillis;
  final int updatedAtMillis;

  late final String _searchBlob =
      '${normalizeText(title)} ${normalizeText(description)}';

  TrackerGuide({
    required this.id,
    required this.title,
    required this.description,
    required this.photos,
    this.createdAtMillis = 0,
    required this.updatedAtMillis,
  });

  bool get hasPhotos => photos.isNotEmpty;

  bool matchesQuery(String normalizedQuery) {
    if (normalizedQuery.isEmpty) return true;
    final tokens = normalizedQuery.split(' ').where((t) => t.isNotEmpty);
    for (final token in tokens) {
      if (!_searchBlob.contains(token)) return false;
    }
    return true;
  }

  factory TrackerGuide.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    int parseMillis(dynamic raw) {
      if (raw is int) return raw;
      if (raw != null) {
        try {
          return (raw as dynamic).millisecondsSinceEpoch as int;
        } catch (_) {}
      }
      return 0;
    }

    final rawPhotos = map['photos'];
    final photos = rawPhotos is List
        ? rawPhotos
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];

    final updated = parseMillis(map['updatedAt'] ?? map['updatedAtMillis']);
    final created = parseMillis(map['createdAt'] ?? map['createdAtMillis']);

    return TrackerGuide(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      title: (map['title'] ?? '').toString(),
      description: (map['description'] ?? '').toString(),
      photos: photos,
      createdAtMillis: created > 0 ? created : updated,
      updatedAtMillis: updated,
    );
  }

  Map<String, dynamic> toCacheJson() => {
        'id': id,
        'title': title,
        'description': description,
        'photos': photos,
        'createdAtMillis': createdAtMillis,
        'updatedAtMillis': updatedAtMillis,
      };

  Map<String, dynamic> toFirestoreMap() => {
        'id': id,
        'title': title,
        'description': description,
        'photos': photos,
      };
}
