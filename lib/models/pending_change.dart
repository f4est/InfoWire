import '../utils/contribution_scoring.dart';
import 'car_model.dart';

class PendingChange {
  final String id;
  final String type; // 'add' or 'edit'
  final String targetDocId;
  final String proposedBy;
  final String status; // 'pending', 'approved', 'rejected'
  final CarModel car;
  final int createdAtMillis;
  final String reviewedBy;
  final int reviewedAtMillis;
  final int awardedPoints;
  final ContributionTier? contributionTier;

  const PendingChange({
    required this.id,
    required this.type,
    required this.targetDocId,
    required this.proposedBy,
    required this.status,
    required this.car,
    required this.createdAtMillis,
    this.reviewedBy = '',
    this.reviewedAtMillis = 0,
    this.awardedPoints = 0,
    this.contributionTier,
  });

  bool get isAdd => type == 'add';

  int get effectivePoints {
    if (awardedPoints > 0) return awardedPoints;
    return evaluateCarContribution(car).points;
  }

  ContributionTier get effectiveTier {
    if (contributionTier != null) return contributionTier!;
    if (awardedPoints > 0) return ContributionTier.fromPoints(awardedPoints);
    return evaluateCarContribution(car);
  }

  static int _parseMillis(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw != null) {
      try {
        return (raw as dynamic).millisecondsSinceEpoch as int;
      } catch (_) {}
    }
    return 0;
  }

  factory PendingChange.fromMap(String id, Map<String, dynamic> map) {
    final created = _parseMillis(map['createdAt'] ?? map['createdAtMillis']);
    final reviewed = _parseMillis(map['reviewedAtMillis'] ?? map['reviewedAt']);

    final rawCar = (map['carData'] is Map)
        ? Map<String, dynamic>.from(map['carData'] as Map)
        : <String, dynamic>{};

    final pts = (map['awardedPoints'] is num)
        ? (map['awardedPoints'] as num).toInt()
        : 0;
    final tierName = map['contributionTier']?.toString();

    return PendingChange(
      id: id,
      type: (map['type'] ?? 'edit').toString(),
      targetDocId: (map['targetDocId'] ?? '').toString(),
      proposedBy: (map['proposedBy'] ?? '').toString(),
      status: (map['status'] ?? 'pending').toString(),
      car: CarModel.fromMap(rawCar, fallbackId: map['targetDocId']?.toString()),
      createdAtMillis: created,
      reviewedBy: (map['reviewedBy'] ?? '').toString(),
      reviewedAtMillis: reviewed,
      awardedPoints: pts,
      contributionTier: tierName != null && tierName.isNotEmpty
          ? ContributionTier.fromName(tierName, fallbackPoints: pts)
          : null,
    );
  }
}
