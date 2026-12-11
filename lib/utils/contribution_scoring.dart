import '../models/car_model.dart';

enum ContributionTier {
  full(3, 'Полная карточка'),
  partial(2, 'Частичная карточка'),
  canOnly(1, 'Только CAN');

  final int points;
  final String label;
  const ContributionTier(this.points, this.label);

  static ContributionTier fromPoints(int pts) {
    if (pts >= 3) return ContributionTier.full;
    if (pts == 2) return ContributionTier.partial;
    return ContributionTier.canOnly;
  }

  static ContributionTier fromName(String? name, {int fallbackPoints = 1}) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fromPoints(fallbackPoints);
  }
}

/// Evaluates how many points an approved car card earns:
/// - Full (fuelPump + ignition + plus + minus + CAN + photo/side) = 3 pts
/// - Partial (standard wires without full set) = 2 pts
/// - CAN only (CAN-H / CAN-L + photo/side) = 1 pt
ContributionTier evaluateCarContribution(CarModel car) {
  final hasFuelPump = car.fuelPump.isNotEmpty;
  final hasIgnition = car.ignition.isNotEmpty;
  final hasPlus = car.plus.isNotEmpty;
  final hasMinus = car.minus.isNotEmpty;
  final hasStarter = car.starter.isNotEmpty;
  final hasCan = car.canH.isNotEmpty || car.canL.isNotEmpty;
  final hasPhotoOrSide = car.photoUrl.trim().isNotEmpty ||
      car.photos.isNotEmpty ||
      car.side.isNotEmpty ||
      car.starter.hasPhoto ||
      car.fuelPump.hasPhoto ||
      car.ignition.hasPhoto ||
      car.plus.hasPhoto ||
      car.minus.hasPhoto ||
      car.canH.hasPhoto ||
      car.canL.hasPhoto ||
      car.canPlus.hasPhoto ||
      car.canMinus.hasPhoto;

  final isFull =
      hasFuelPump && hasIgnition && hasPlus && hasMinus && hasCan && hasPhotoOrSide;
  if (isFull) return ContributionTier.full;

  final hasStandardWires =
      hasStarter || hasFuelPump || hasIgnition || hasPlus || hasMinus;
  if (hasStandardWires) return ContributionTier.partial;

  return ContributionTier.canOnly;
}

/// Calculates discount percent S = min(50, floor(P / K)).
int calculateDiscountPercent(int totalPoints, double pointsPerPercentK) {
  if (totalPoints <= 0 || pointsPerPercentK <= 0) return 0;
  final raw = (totalPoints / pointsPerPercentK).floor();
  return raw.clamp(0, 50);
}

bool _wireChanged(WireField a, WireField b) =>
    a.raw.trim() != b.raw.trim() || a.photoUrl.trim() != b.photoUrl.trim();

bool hasMainSectionChangedOrFilled(CarModel car, {CarModel? previous}) {
  if (previous == null) {
    return car.starter.hasAnyContent ||
        car.fuelPump.hasAnyContent ||
        car.ignition.hasAnyContent ||
        car.plus.hasAnyContent ||
        car.minus.hasAnyContent ||
        car.side.isNotEmpty ||
        car.notes.trim().isNotEmpty ||
        car.userPhotos.isNotEmpty;
  }
  return _wireChanged(car.starter, previous.starter) ||
      _wireChanged(car.fuelPump, previous.fuelPump) ||
      _wireChanged(car.ignition, previous.ignition) ||
      _wireChanged(car.plus, previous.plus) ||
      _wireChanged(car.minus, previous.minus) ||
      car.side.raw.trim() != previous.side.raw.trim() ||
      car.notes.trim() != previous.notes.trim() ||
      car.userPhotos.join('|') != previous.userPhotos.join('|');
}

bool hasCanSectionChangedOrFilled(CarModel car, {CarModel? previous}) {
  if (previous == null) {
    return car.canH.hasAnyContent ||
        car.canL.hasAnyContent ||
        car.canPlus.hasAnyContent ||
        car.canMinus.hasAnyContent;
  }
  return _wireChanged(car.canH, previous.canH) ||
      _wireChanged(car.canL, previous.canL) ||
      _wireChanged(car.canPlus, previous.canPlus) ||
      _wireChanged(car.canMinus, previous.canMinus);
}

CarModel applySectionAttribution(
  CarModel car, {
  required String authorLabel,
  CarModel? previous,
  bool preserveMainBy = false,
  bool preserveCanBy = false,
}) {
  final cleanAuthor = authorLabel.trim();
  if (cleanAuthor.isEmpty) return car;
  final nextMainBy = (!preserveMainBy &&
          hasMainSectionChangedOrFilled(car, previous: previous))
      ? cleanAuthor
      : car.mainBy;
  final nextCanBy = (!preserveCanBy &&
          hasCanSectionChangedOrFilled(car, previous: previous))
      ? cleanAuthor
      : car.canBy;
  return car.copyWith(mainBy: nextMainBy, canBy: nextCanBy);
}
