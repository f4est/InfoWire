import 'package:flutter_test/flutter_test.dart';
import 'package:infowire/models/car_model.dart';
import 'package:infowire/utils/normalizer.dart';

void main() {
  test('normalizeText unifies ё, dashes, spaces, and case', () {
    expect(normalizeText('  Ёжик — Тест–1  '), 'ежик - тест-1');
  });

  test('buildDocKeyAndId generates deterministic id matching Node sync', () {
    final a = buildDocKeyAndId('Toyota', 'Camry', '2010-2017');
    final b = buildDocKeyAndId('  toyota ', 'camry', '2010–2017');
    expect(a.key, 'toyota|camry|2010-2017');
    expect(a.docId, b.docId);
    expect(a.docId.length, 32);
  });

  test('CarModel matchesQuery searches brand, model, year, side, and wire colors', () {
    final car = CarModel(
      docId: 'abc',
      normalizedKey: 'toyota|camry|2010-2017',
      brand: 'Toyota',
      brandNormalized: 'toyota',
      model: 'Camry',
      modelNormalized: 'camry',
      modelRaw: 'Camry 2010-2017',
      year: '2010-2017',
      yearNormalized: '2010-2017',
      starter: WireField.fromRaw('Чёрный, белый'),
      fuelPump: WireField.fromRaw('Синий'),
      plus: WireField.fromRaw('Красный'),
      minus: WireField.fromRaw('Коричневый'),
      side: WireField.fromRaw('Левый порог'),
      photoUrl: '',
      notes: '',
      isManuallyEdited: false,
      source: 'google_sheet',
      updatedAtMillis: 0,
    );

    expect(car.matchesQuery(normalizeText('camry черный')), isTrue);
    expect(car.matchesQuery(normalizeText('левый')), isTrue);
    expect(car.matchesQuery(normalizeText('2010-2017')), isTrue);
    expect(car.matchesQuery(normalizeText('зеленый')), isFalse);
  });
}
