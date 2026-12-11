import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infowire/models/app_user.dart';
import 'package:infowire/models/car_model.dart';
import 'package:infowire/models/tracker_guide.dart';
import 'package:infowire/services/auth_service.dart';
import 'package:infowire/utils/contribution_scoring.dart';
import 'package:infowire/utils/local_cipher.dart';
import 'package:infowire/utils/normalizer.dart';
import 'package:infowire/utils/wire_colors.dart';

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

  test('CarModel serializes and restores CAN wires and per-wire photoUrl', () {
    final original = CarModel(
      docId: 'id1',
      normalizedKey: 'hyundai|creta|2021',
      brand: 'Hyundai',
      brandNormalized: 'hyundai',
      model: 'Creta',
      modelNormalized: 'creta',
      modelRaw: 'Creta 2021',
      year: '2021',
      yearNormalized: '2021',
      starter: WireField.fromRaw('Синий', photoUrl: 'https://img/starter.jpg'),
      fuelPump: WireField.empty,
      plus: WireField.empty,
      minus: WireField.empty,
      canH: WireField.fromRaw('Витая пара оранжевый', photoUrl: 'https://img/canh.jpg'),
      canL: WireField.fromRaw('Витая пара зелёный'),
      canPlus: WireField.fromRaw('Красный'),
      canMinus: WireField.fromRaw('Чёрный'),
      side: WireField.fromRaw('за блоком предохранителей'),
      photoUrl: '',
      notes: '',
      isManuallyEdited: true,
      source: 'app',
      updatedAtMillis: 100,
    );

    final restored = CarModel.fromMap(original.toCacheJson());
    expect(restored.hasCanData, isTrue);
    expect(restored.hasPhoto, isTrue);
    expect(restored.starter.photoUrl, 'https://img/starter.jpg');
    expect(restored.canH.raw, 'Витая пара оранжевый');
    expect(restored.canH.photoUrl, 'https://img/canh.jpg');
    expect(restored.matchesQuery(normalizeText('оранжевый')), isTrue);
  });

  test('TrackerGuide serializes photos and matches search query', () {
    final guide = TrackerGuide(
      id: 'trk_1',
      title: 'Teltonika FMB920',
      description: 'APN internet, сервер 192.168.0.1',
      photos: ['https://img/1.jpg', 'https://img/2.jpg'],
      createdAtMillis: 100,
      updatedAtMillis: 200,
    );

    final restored = TrackerGuide.fromMap(guide.toCacheJson());
    expect(restored.photos.length, 2);
    expect(restored.matchesQuery(normalizeText('fmb920 apn')), isTrue);
    expect(restored.matchesQuery(normalizeText('starline')), isFalse);
  });

  test('parseWireColorSpec extracts primary and stripe colors in order', () {
    final spec = parseWireColorSpec('Синий с белой полосой');
    expect(spec, isNotNull);
    expect(spec!.primary, const Color(0xFF2563EB));
    expect(spec.stripe, const Color(0xFFF8FAFC));

    final single = parseWireColorSpec('Красный');
    expect(single, isNotNull);
    expect(single!.primary, const Color(0xFFEF4444));
    expect(single.stripe, isNull);
  });

  test('CarModel supports multiple photos with main photo selection', () {
    final car = CarModel(
      docId: 'c1',
      normalizedKey: 'kia|k5|2021',
      brand: 'Kia',
      brandNormalized: 'kia',
      model: 'K5',
      modelNormalized: 'k5',
      modelRaw: 'K5 2021',
      year: '2021',
      yearNormalized: '2021',
      starter: WireField.empty,
      fuelPump: WireField.empty,
      plus: WireField.empty,
      minus: WireField.empty,
      side: WireField.empty,
      photoUrl: 'https://img/main.jpg',
      photos: ['https://img/1.jpg', 'https://img/main.jpg', 'https://img/2.jpg'],
      notes: '',
      isManuallyEdited: true,
      source: 'app',
      updatedAtMillis: 100,
    );

    expect(car.mainPhotoUrl, 'https://img/main.jpg');
    expect(car.allPhotos, ['https://img/main.jpg', 'https://img/1.jpg', 'https://img/2.jpg']);
  });

  test('AppUser roles and permissions serialize cleanly', () {
    final hash = AuthService.hashPassword('test1234');
    expect(hash.length, 64);

    final user = AppUser.fromMap({
      'login': 'Master1',
      'passwordHash': hash,
      'role': 'user',
      'activeDeviceId': 'dev1',
      'deviceName': 'Pixel 8',
      'permissions': {
        'canViewCars': true,
        'canDeleteCar': true,
        'canDirectEdit': false,
      },
    });

    expect(user.isSuperAdmin, isFalse);
    expect(user.permissions.canDeleteCar, isTrue);
    expect(user.permissions.canDirectEdit, isFalse);
  });

  test('LocalCipher encrypts, verifies HMAC, and decrypts device-bound cache', () {
    const plain = '[{"brand":"Toyota","model":"Camry"}]';
    const secret = 'device_abc_123';
    final encrypted = LocalCipher.encryptText(plain, secret);

    expect(encrypted.startsWith('IWENC1:'), isTrue);
    expect(encrypted.contains('Toyota'), isFalse);
    expect(LocalCipher.decryptText(encrypted, secret), plain);
    expect(LocalCipher.decryptText(encrypted, 'wrong_device'), isNull);
    expect(LocalCipher.decryptText(plain, secret), plain);
  });

  test('CarModel prioritizes user photos over autoPhotoUrl', () {
    final autoOnly = CarModel.fromMap({
      'brand': 'Toyota',
      'model': 'Camry',
      'year': '2020',
      'autoPhotoUrl': 'https://upload.wikimedia.org/camry.jpg',
    });
    expect(autoOnly.isAutoPhoto, isTrue);
    expect(autoOnly.mainPhotoUrl, 'https://upload.wikimedia.org/camry.jpg');
    expect(autoOnly.toFirestoreMap()['photoUrl'], '');
    expect(autoOnly.toFirestoreMap()['autoPhotoUrl'],
        'https://upload.wikimedia.org/camry.jpg');

    final withUserPhoto = CarModel.fromMap({
      'brand': 'Toyota',
      'model': 'Camry',
      'year': '2020',
      'photoUrl': 'https://cdn.example.com/user_camry.jpg',
      'autoPhotoUrl': 'https://upload.wikimedia.org/camry.jpg',
    });
    expect(withUserPhoto.isAutoPhoto, isFalse);
    expect(withUserPhoto.mainPhotoUrl, 'https://cdn.example.com/user_camry.jpg');
    expect(withUserPhoto.allPhotos, ['https://cdn.example.com/user_camry.jpg']);
  });

  test('AppUser multi-device preserves first registered device when disabled', () {
    final multiUser = AppUser.fromMap({
      'login': 'master',
      'role': 'user',
      'activeDeviceId': 'dev_1',
      'deviceName': 'Pixel 7',
      'devices': [
        {'deviceId': 'dev_1', 'deviceName': 'Pixel 7', 'boundAtMillis': 100},
        {'deviceId': 'dev_2', 'deviceName': 'Samsung A54', 'boundAtMillis': 200},
      ],
      'permissions': {'allowMultipleDevices': true},
    });
    expect(multiUser.primaryDeviceId, 'dev_1');
    expect(multiUser.isDeviceAllowed('dev_1'), isTrue);
    expect(multiUser.isDeviceAllowed('dev_2'), isTrue);
    expect(multiUser.isDeviceAllowed('dev_3'), isTrue);

    final restrictedUser = AppUser(
      login: multiUser.login,
      loginNormalized: multiUser.loginNormalized,
      passwordHash: multiUser.passwordHash,
      role: multiUser.role,
      activeDeviceId: multiUser.primaryDeviceId,
      deviceName: multiUser.primaryDeviceName,
      devices: [multiUser.devices.first],
      permissions: multiUser.permissions.copyWith(allowMultipleDevices: false),
    );
    expect(restrictedUser.isDeviceAllowed('dev_1'), isTrue);
    expect(restrictedUser.isDeviceAllowed('dev_2'), isFalse);
  });

  test('CarModel.allCloudinaryUrls diffs newly added photos for rejected cleanup', () {
    final existing = CarModel.fromMap({
      'brand': 'Kia',
      'model': 'Rio',
      'photos': ['https://res.cloudinary.com/ugo29luh/image/upload/v1/old.webp'],
      'wires': {
        'starter': {
          'raw': 'красный',
          'photoUrl': 'https://res.cloudinary.com/ugo29luh/image/upload/v1/wire_old.webp',
        },
      },
    });
    final proposed = CarModel.fromMap({
      'brand': 'Kia',
      'model': 'Rio',
      'photos': [
        'https://res.cloudinary.com/ugo29luh/image/upload/v1/old.webp',
        'https://res.cloudinary.com/ugo29luh/image/upload/v1/new_car.webp',
      ],
      'wires': {
        'starter': {
          'raw': 'красный',
          'photoUrl': 'https://res.cloudinary.com/ugo29luh/image/upload/v1/wire_new.webp',
        },
      },
    });

    final toDelete = proposed.allCloudinaryUrls().difference(
          existing.allCloudinaryUrls(),
        );
    expect(toDelete, {
      'https://res.cloudinary.com/ugo29luh/image/upload/v1/new_car.webp',
      'https://res.cloudinary.com/ugo29luh/image/upload/v1/wire_new.webp',
    });
  });

  test('AppUser.isExpired checks subscription expiration accurately', () {
    final past = DateTime.now()
        .subtract(const Duration(days: 1))
        .millisecondsSinceEpoch;
    final future = DateTime.now()
        .add(const Duration(days: 10))
        .millisecondsSinceEpoch;

    final expired = AppUser.fromMap({
      'login': 'buyer1',
      'role': 'user',
      'expiresAtMillis': past,
    });
    expect(expired.isExpired, isTrue);

    final active = AppUser.fromMap({
      'login': 'buyer2',
      'role': 'user',
      'expiresAtMillis': future,
    });
    expect(active.isExpired, isFalse);

    final unlimited = AppUser.fromMap({
      'login': 'buyer3',
      'role': 'user',
      'expiresAtMillis': 0,
    });
    expect(unlimited.isExpired, isFalse);
  });

  test('AppUser maxDevices enforces exact slot count when unlimited is off', () {
    final twoSlotUser = AppUser.fromMap({
      'login': 'sto_box',
      'role': 'user',
      'maxDevices': 2,
      'activeDeviceId': 'dev_1',
      'devices': [
        {'deviceId': 'dev_1', 'deviceName': 'Phone 1', 'boundAtMillis': 100},
      ],
      'permissions': {'allowMultipleDevices': false},
    });
    expect(twoSlotUser.isDeviceAllowed('dev_1'), isTrue);
    expect(twoSlotUser.isDeviceAllowed('dev_2'), isTrue); // 2nd slot free

    final fullUser = AppUser.fromMap({
      'login': 'sto_box',
      'role': 'user',
      'maxDevices': 2,
      'activeDeviceId': 'dev_1',
      'devices': [
        {'deviceId': 'dev_1', 'deviceName': 'Phone 1', 'boundAtMillis': 100},
        {'deviceId': 'dev_2', 'deviceName': 'Phone 2', 'boundAtMillis': 200},
      ],
      'permissions': {'allowMultipleDevices': false},
    });
    expect(fullUser.isDeviceAllowed('dev_2'), isTrue);
    expect(fullUser.isDeviceAllowed('dev_3'), isFalse); // 2/2 slots used
  });

  test('evaluateCarContribution scores full (3), partial (2), and CAN-only (1)',
      () {
    final fullCar = CarModel.fromMap({
      'brand': 'Toyota',
      'model': 'Camry',
      'side': {'raw': 'левый порог'},
      'wires': {
        'fuelPump': {'raw': 'черный'},
        'ignition': {'raw': 'желтый'},
        'plus': {'raw': 'красный'},
        'minus': {'raw': 'коричневый'},
      },
      'canWires': {
        'canH': {'raw': 'белый'},
        'canL': {'raw': 'синий'},
      },
    });
    expect(evaluateCarContribution(fullCar), ContributionTier.full);
    expect(evaluateCarContribution(fullCar).points, 3);

    final partialCar = CarModel.fromMap({
      'brand': 'Hyundai',
      'model': 'Solaris',
      'side': {'raw': 'за блоком'},
      'wires': {
        'ignition': {'raw': 'синий'},
        'plus': {'raw': 'красный'},
        'minus': {'raw': 'черный'},
      },
    });
    expect(evaluateCarContribution(partialCar), ContributionTier.partial);
    expect(evaluateCarContribution(partialCar).points, 2);

    final canOnlyCar = CarModel.fromMap({
      'brand': 'Kia',
      'model': 'K5',
      'side': {'raw': 'OBD2'},
      'canWires': {
        'canH': {'raw': 'зеленый'},
        'canL': {'raw': 'оранжевый'},
      },
    });
    expect(evaluateCarContribution(canOnlyCar), ContributionTier.canOnly);
    expect(evaluateCarContribution(canOnlyCar).points, 1);
  });

  test('calculateDiscountPercent applies S = min(50, floor(P / K))', () {
    expect(calculateDiscountPercent(0, 1.5), 0);
    expect(calculateDiscountPercent(3, 1.5), 2);
    expect(calculateDiscountPercent(4, 1.5), 2); // floor(4 / 1.5) = 2
    expect(calculateDiscountPercent(5, 2.0), 2);
    expect(calculateDiscountPercent(90, 1.5), 50); // capped at 50%
    expect(calculateDiscountPercent(10, 0), 0);
  });

  test('applySectionAttribution updates only edited sections (last edit wins)',
      () {
    final initial = CarModel.fromMap({
      'brand': 'Kia',
      'model': 'Rio',
      'wires': {
        'plus': {'raw': 'красный'},
      },
    });
    final byUser = applySectionAttribution(initial, authorLabel: 'master_1');
    expect(byUser.mainBy, 'master_1');
    expect(byUser.canBy, '');

    final canEdited = CarModel.fromMap({
      ...byUser.toCacheJson(),
      'canWires': {
        'canH': {'raw': 'синий'},
        'canL': {'raw': 'белый'},
      },
    });
    final byAdminCan = applySectionAttribution(
      canEdited,
      authorLabel: 'Admin',
      previous: byUser,
    );
    expect(byAdminCan.mainBy, 'master_1');
    expect(byAdminCan.canBy, 'Admin');
  });
}
