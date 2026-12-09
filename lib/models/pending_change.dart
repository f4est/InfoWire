import 'car_model.dart';

class PendingChange {
  final String id;
  final String type; // 'add' or 'edit'
  final String targetDocId;
  final String proposedBy;
  final String status; // 'pending', 'approved', 'rejected'
  final CarModel car;
  final int createdAtMillis;

  const PendingChange({
    required this.id,
    required this.type,
    required this.targetDocId,
    required this.proposedBy,
    required this.status,
    required this.car,
    required this.createdAtMillis,
  });

  bool get isAdd => type == 'add';

  factory PendingChange.fromMap(String id, Map<String, dynamic> map) {
    int created = 0;
    final raw = map['createdAt'] ?? map['createdAtMillis'];
    if (raw is int) {
      created = raw;
    } else if (raw != null) {
      try {
        created = (raw as dynamic).millisecondsSinceEpoch as int;
      } catch (_) {}
    }

    final rawCar = (map['carData'] is Map)
        ? Map<String, dynamic>.from(map['carData'] as Map)
        : <String, dynamic>{};

    return PendingChange(
      id: id,
      type: (map['type'] ?? 'edit').toString(),
      targetDocId: (map['targetDocId'] ?? '').toString(),
      proposedBy: (map['proposedBy'] ?? '').toString(),
      status: (map['status'] ?? 'pending').toString(),
      car: CarModel.fromMap(rawCar, fallbackId: map['targetDocId']?.toString()),
      createdAtMillis: created,
    );
  }
}
