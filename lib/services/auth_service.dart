import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_user.dart';
import '../models/car_model.dart';
import '../models/pending_change.dart';
import '../utils/contribution_scoring.dart';
import '../utils/local_cipher.dart';
import '../utils/normalizer.dart';

class AuthService {
  static const _usersCollection = 'app_users';
  static const _sessionsCollection = 'auth_sessions';
  static const _pendingCollection = 'pending_changes';
  static const _auditCollection = 'audit_logs';
  static const _mediaCleanupCollection = 'media_cleanup_queue';
  static const _carCollection = 'car_models';

  static const _keySavedLogin = 'auth_saved_login';
  static const _keyCachedUserJson = 'auth_cached_user_json';
  static const _keyDeviceInstallId = 'auth_device_install_id';

  static const _superAdminLogin = 'Youxu';
  static const _superAdminHash =
      '03757d3c978cae963dc3e9622c05c2af00347a7699832d1d0e2111a68dff3b5d';

  static String hashPassword(String password) {
    return sha256
        .convert(utf8.encode('infowire_v1:$password'))
        .toString();
  }

  Future<({String deviceId, String deviceName, bool isPhysicalDevice})>
      getDeviceIdentity() async {
    final prefs = await SharedPreferences.getInstance();
    var installId = prefs.getString(_keyDeviceInstallId);
    if (installId == null || installId.isEmpty) {
      final rand = Random.secure();
      final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
      installId = sha256.convert(bytes).toString().substring(0, 16);
      await prefs.setString(_keyDeviceInstallId, installId);
    }

    String deviceName = 'Устройство';
    String hardwareId = '';
    bool isPhysicalDevice = true;
    try {
      final plugin = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final info = await plugin.androidInfo;
        deviceName = '${info.brand} ${info.model}'.trim();
        hardwareId = info.id;
        isPhysicalDevice = info.isPhysicalDevice;
      } else if (Platform.isWindows) {
        final info = await plugin.windowsInfo;
        deviceName = info.computerName;
      }
    } catch (_) {}

    final combinedId = hardwareId.isNotEmpty
        ? sha256.convert(utf8.encode('$hardwareId:$installId')).toString().substring(0, 24)
        : installId;

    return (
      deviceId: combinedId,
      deviceName: deviceName,
      isPhysicalDevice: isPhysicalDevice,
    );
  }

  Future<String> getSavedLogin() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keySavedLogin) ?? '';
  }

  Future<void> saveSessionLogin(String normLogin) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keySavedLogin, normLogin);
  }

  Future<void> saveCachedUser(AppUser user) async {
    final prefs = await SharedPreferences.getInstance();
    final device = await getDeviceIdentity();
    final encrypted = LocalCipher.encryptText(
      jsonEncode(user.toMap()),
      device.deviceId,
    );
    await prefs.setString(_keyCachedUserJson, encrypted);
  }

  Future<AppUser?> loadCachedUser() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_keyCachedUserJson);
      if (raw == null || raw.isEmpty) return null;
      final device = await getDeviceIdentity();
      final decrypted = LocalCipher.decryptText(raw, device.deviceId);
      if (decrypted == null || decrypted.isEmpty) return null;
      return AppUser.fromMap(
        Map<String, dynamic>.from(jsonDecode(decrypted) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _syncAuthSession(AppUser user, String deviceId) async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) return;
      final perms = user.effectivePermissions;
      await FirebaseFirestore.instance
          .collection(_sessionsCollection)
          .doc(uid)
          .set({
        'login': user.login,
        'loginNormalized': user.loginNormalized,
        'role': user.role.firestoreValue,
        'isBlocked': user.isBlocked,
        'canDirectEdit': perms.canDirectEdit,
        'canEditTrackers': perms.canEditTrackers,
        'canManageUsers': perms.canManageUsers,
        'canApproveChanges': perms.canApproveChanges,
        'deviceId': deviceId,
        'expiresAtMillis': user.expiresAtMillis,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  Future<void> clearSessionLogin() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keySavedLogin);
    await prefs.remove(_keyCachedUserJson);
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null && uid.isNotEmpty) {
        await FirebaseFirestore.instance
            .collection(_sessionsCollection)
            .doc(uid)
            .delete();
      }
    } catch (_) {}
  }

  Future<void> ensureSuperAdminExists() async {
    final db = FirebaseFirestore.instance;
    final ref = db.collection(_usersCollection).doc('youxu');
    final snap = await ref.get();
    if (!snap.exists) {
      await ref.set({
        'login': _superAdminLogin,
        'loginNormalized': 'youxu',
        'passwordHash': _superAdminHash,
        'role': UserRole.superAdmin.firestoreValue,
        'isBlocked': false,
        'activeDeviceId': '',
        'deviceName': '',
        'lastLoginMillis': 0,
        'permissions': UserPermissions.all.toMap(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }

  static const _securityChannel = MethodChannel('com.infowire/security');

  Future<void> applyScreenProtection(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await _securityChannel.invokeMethod('setSecurityProtection', {
        'enabled': enabled,
      });
    } on MissingPluginException {
      // Ignore in unit tests / unsupported platforms
    }
  }

  Future<void> verifyDeviceSecurity(String normLogin) async {
    if (normLogin == 'youxu' || !Platform.isAndroid) return;
    try {
      final res = await _securityChannel
          .invokeMapMethod<String, dynamic>('checkEnvironment');
      if (res != null) {
        if (res['isDebuggerConnected'] == true) {
          throw Exception('Обнаружен отладчик. Запуск запрещён');
        }
        if (res['isRooted'] == true) {
          throw Exception('На устройствах с Root / Magisk вход запрещён');
        }
        if (res['isEmulator'] == true) {
          throw Exception('Вход с эмулятора запрещён политикой безопасности');
        }
      }
    } on MissingPluginException {
      // Ignore in unit tests / unsupported platforms
    }
  }

  Future<void> autoBlockUser(AppUser user, String reason) async {
    try {
      await FirebaseFirestore.instance
          .collection(_usersCollection)
          .doc(user.loginNormalized)
          .set({'isBlocked': true}, SetOptions(merge: true));
      await logAudit(
        actorLogin: user.login,
        action: 'Автоблокировка (анти-слив)',
        target: reason,
      );
    } catch (_) {}
  }

  Future<AppUser> login(String rawLogin, String password) async {
    final normLogin = normalizeText(rawLogin);
    if (normLogin.isEmpty || password.isEmpty) {
      throw Exception('Введите логин и пароль');
    }

    await verifyDeviceSecurity(normLogin);

    if (FirebaseAuth.instance.currentUser == null) {
      await FirebaseAuth.instance.signInAnonymously();
    }

    if (normLogin == 'youxu') {
      await ensureSuperAdminExists();
    }

    final device = await getDeviceIdentity();
    if (!device.isPhysicalDevice && normLogin != 'youxu') {
      throw Exception('Вход с эмулятора запрещён политикой безопасности');
    }
    final db = FirebaseFirestore.instance;
    final userRef = db.collection(_usersCollection).doc(normLogin);
    final inputHash = hashPassword(password);

    final loggedInUser = await db.runTransaction<AppUser>((tx) async {
      final snap = await tx.get(userRef);
      if (!snap.exists || snap.data() == null) {
        throw Exception('Неверный логин или пароль');
      }

      final user = AppUser.fromMap(snap.data()!, fallbackId: snap.id);
      if (user.passwordHash != inputHash) {
        throw Exception('Неверный логин или пароль');
      }
      if (user.isBlocked) {
        throw Exception('Аккаунт заблокирован администратором');
      }
      if (user.isExpired) {
        throw Exception(
          'Срок действия подписки истёк. Обратитесь к администратору.',
        );
      }

      if (!user.isDeviceAllowed(device.deviceId)) {
        final devLabel = user.primaryDeviceName.isNotEmpty
            ? ' (${user.primaryDeviceName})'
            : '';
        throw Exception(
          'Этот логин уже привязан к другому устройству$devLabel. '
          'Попросите администратора сбросить привязку.',
        );
      }

      final nowMillis = DateTime.now().millisecondsSinceEpoch;
      var nextDevices = List<UserDevice>.from(user.devices);
      if (!user.isSuperAdmin) {
        if (nextDevices.isEmpty && user.activeDeviceId.isNotEmpty) {
          nextDevices.add(
            UserDevice(
              deviceId: user.activeDeviceId,
              deviceName: user.deviceName,
              boundAtMillis: user.lastLoginMillis,
            ),
          );
        }
        if (!nextDevices.any((d) => d.deviceId == device.deviceId)) {
          nextDevices.add(
            UserDevice(
              deviceId: device.deviceId,
              deviceName: device.deviceName,
              boundAtMillis: nowMillis,
            ),
          );
        }
        final primary = nextDevices.first;
        tx.set(
          userRef,
          {
            'activeDeviceId': primary.deviceId,
            'deviceName': primary.deviceName,
            'devices': nextDevices.map((d) => d.toMap()).toList(),
            'lastLoginAt': FieldValue.serverTimestamp(),
            'lastLoginMillis': nowMillis,
          },
          SetOptions(merge: true),
        );
      } else {
        tx.set(
          userRef,
          {
            'lastLoginAt': FieldValue.serverTimestamp(),
            'lastLoginMillis': nowMillis,
          },
          SetOptions(merge: true),
        );
      }

      return AppUser(
        login: user.login,
        loginNormalized: user.loginNormalized,
        passwordHash: user.passwordHash,
        role: user.role,
        isBlocked: user.isBlocked,
        activeDeviceId:
            nextDevices.isNotEmpty ? nextDevices.first.deviceId : device.deviceId,
        deviceName:
            nextDevices.isNotEmpty ? nextDevices.first.deviceName : device.deviceName,
        devices: nextDevices,
        maxDevices: user.maxDevices,
        lastLoginMillis: nowMillis,
        expiresAtMillis: user.expiresAtMillis,
        permissions: user.effectivePermissions,
      );
    });

    await _syncAuthSession(loggedInUser, device.deviceId);
    await saveSessionLogin(loggedInUser.loginNormalized);
    await saveCachedUser(loggedInUser);
    await logAudit(
      actorLogin: loggedInUser.login,
      action: 'Вход в приложение',
      target: device.deviceName,
    );
    return loggedInUser;
  }

  /// Validates that the saved session is still active, unblocked, and bound to this device.
  /// On network failure, falls back to the locally cached user so offline garage use works.
  Future<({AppUser? user, bool isOffline})> refreshSession(
    String normLogin,
  ) async {
    if (normLogin.isEmpty) return (user: null, isOffline: false);
    final device = await getDeviceIdentity();
    if (!device.isPhysicalDevice && normLogin != 'youxu') {
      return (user: null, isOffline: false);
    }

    try {
      final snap = await FirebaseFirestore.instance
          .collection(_usersCollection)
          .doc(normLogin)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 6));
      if (!snap.exists || snap.data() == null) {
        return (user: null, isOffline: false);
      }
      final user = AppUser.fromMap(snap.data()!, fallbackId: snap.id);
      if (user.isBlocked || user.isExpired) {
        return (user: null, isOffline: false);
      }
      if (!user.isDeviceAllowed(device.deviceId)) {
        return (user: null, isOffline: false);
      }
      await _syncAuthSession(user, device.deviceId);
      await saveCachedUser(user);
      return (user: user, isOffline: false);
    } catch (_) {
      final cached = await loadCachedUser();
      if (cached != null &&
          cached.loginNormalized == normLogin &&
          !cached.isBlocked &&
          !cached.isExpired &&
          cached.isDeviceAllowed(device.deviceId)) {
        return (user: cached, isOffline: true);
      }
      return (user: null, isOffline: true);
    }
  }

  Future<List<AppUser>> fetchAllUsers() async {
    final snap = await FirebaseFirestore.instance
        .collection(_usersCollection)
        .get();
    final list = snap.docs
        .map((d) => AppUser.fromMap(d.data(), fallbackId: d.id))
        .toList();
    list.sort((a, b) {
      if (a.isSuperAdmin != b.isSuperAdmin) return a.isSuperAdmin ? -1 : 1;
      if (a.isAdminOrAbove != b.isAdminOrAbove) {
        return a.isAdminOrAbove ? -1 : 1;
      }
      return a.loginNormalized.compareTo(b.loginNormalized);
    });
    return list;
  }

  Future<void> createUser({
    required String login,
    required String password,
    required UserRole role,
    required UserPermissions permissions,
    required String actorLogin,
    int expiresAtMillis = 0,
    int maxDevices = 1,
  }) async {
    final trimmed = login.trim();
    final norm = normalizeText(trimmed);
    if (norm.isEmpty || password.length < 4) {
      throw Exception('Логин обязателен, пароль минимум 4 символа');
    }
    if (norm == 'youxu') {
      throw Exception('Нельзя перезаписать главного администратора');
    }

    final ref = FirebaseFirestore.instance.collection(_usersCollection).doc(norm);
    final existing = await ref.get();
    if (existing.exists) {
      throw Exception('Пользователь «$trimmed» уже существует');
    }

    await ref.set({
      'login': trimmed,
      'loginNormalized': norm,
      'passwordHash': hashPassword(password),
      'role': role.firestoreValue,
      'isBlocked': false,
      'activeDeviceId': '',
      'deviceName': '',
      'devices': [],
      'maxDevices': maxDevices < 1 ? 1 : maxDevices,
      'lastLoginMillis': 0,
      'expiresAtMillis': expiresAtMillis,
      'permissions': permissions.toMap(),
      'createdAt': FieldValue.serverTimestamp(),
    });

    await logAudit(
      actorLogin: actorLogin,
      action: 'Создал пользователя',
      target: '$trimmed (${role.displayName})',
    );
  }

  Future<void> updateUser({
    required AppUser user,
    required String actorLogin,
    String? newPassword,
  }) async {
    if (user.isSuperAdmin) return;
    final payload = <String, dynamic>{
      'role': user.role.firestoreValue,
      'isBlocked': user.isBlocked,
      'maxDevices': user.maxDevices < 1 ? 1 : user.maxDevices,
      'expiresAtMillis': user.expiresAtMillis,
      'permissions': user.permissions.toMap(),
    };
    if (!user.permissions.allowMultipleDevices) {
      // Keep only the first `maxDevices` registered devices when unlimited is turned off
      final limit = user.maxDevices < 1 ? 1 : user.maxDevices;
      final kept = user.devices.isNotEmpty
          ? user.devices.take(limit).toList()
          : (user.activeDeviceId.isNotEmpty
              ? [
                  UserDevice(
                    deviceId: user.activeDeviceId,
                    deviceName: user.deviceName,
                    boundAtMillis: user.lastLoginMillis,
                  ),
                ]
              : <UserDevice>[]);
      payload['activeDeviceId'] = kept.isNotEmpty ? kept.first.deviceId : '';
      payload['deviceName'] = kept.isNotEmpty ? kept.first.deviceName : '';
      payload['devices'] = kept.map((d) => d.toMap()).toList();
    }
    if (newPassword != null && newPassword.isNotEmpty) {
      payload['passwordHash'] = hashPassword(newPassword);
    }

    await FirebaseFirestore.instance
        .collection(_usersCollection)
        .doc(user.loginNormalized)
        .set(payload, SetOptions(merge: true));

    await logAudit(
      actorLogin: actorLogin,
      action: 'Изменил права/статус',
      target: user.login,
    );
  }

  Future<void> resetUserDevice({
    required AppUser user,
    required String actorLogin,
  }) async {
    await FirebaseFirestore.instance
        .collection(_usersCollection)
        .doc(user.loginNormalized)
        .set(
      {
        'activeDeviceId': '',
        'deviceName': '',
        'devices': [],
      },
      SetOptions(merge: true),
    );
    await logAudit(
      actorLogin: actorLogin,
      action: 'Сбросил устройство',
      target: user.login,
    );
  }

  Future<void> changeOwnPassword({
    required AppUser user,
    required String currentPassword,
    required String newPassword,
  }) async {
    if (newPassword.trim().length < 4) {
      throw Exception('Новый пароль должен быть не короче 4 символов');
    }
    if (hashPassword(currentPassword) != user.passwordHash) {
      throw Exception('Текущий пароль указан неверно');
    }
    final newHash = hashPassword(newPassword.trim());
    await FirebaseFirestore.instance
        .collection(_usersCollection)
        .doc(user.loginNormalized)
        .set({'passwordHash': newHash}, SetOptions(merge: true));

    await saveCachedUser(
      AppUser(
        login: user.login,
        loginNormalized: user.loginNormalized,
        passwordHash: newHash,
        role: user.role,
        isBlocked: user.isBlocked,
        activeDeviceId: user.activeDeviceId,
        deviceName: user.deviceName,
        devices: user.devices,
        maxDevices: user.maxDevices,
        lastLoginMillis: user.lastLoginMillis,
        expiresAtMillis: user.expiresAtMillis,
        permissions: user.permissions,
      ),
    );
    await logAudit(
      actorLogin: user.login,
      action: 'Сменил пароль',
      target: user.login,
    );
  }

  Future<void> deleteUser({
    required AppUser user,
    required String actorLogin,
  }) async {
    if (user.isSuperAdmin) {
      throw Exception('Нельзя удалить главного администратора');
    }
    await FirebaseFirestore.instance
        .collection(_usersCollection)
        .doc(user.loginNormalized)
        .delete();
    await logAudit(
      actorLogin: actorLogin,
      action: 'Удалил пользователя',
      target: user.login,
    );
  }

  Future<void> submitPendingChange({
    required String type,
    required CarModel car,
    required String proposedBy,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = 'req_${now}_${car.docId.substring(0, 6)}';
    await FirebaseFirestore.instance
        .collection(_pendingCollection)
        .doc(id)
        .set({
      'id': id,
      'type': type,
      'targetDocId': car.docId,
      'proposedBy': proposedBy,
      'status': 'pending',
      'carData': car.toFirestoreMap(),
      'createdAt': FieldValue.serverTimestamp(),
      'createdAtMillis': now,
    });
    await logAudit(
      actorLogin: proposedBy,
      action: type == 'add' ? 'Заявка на добавление' : 'Заявка на правку',
      target: car.displayTitle,
    );
  }

  Future<List<PendingChange>> fetchPendingChanges() async {
    final snap = await FirebaseFirestore.instance
        .collection(_pendingCollection)
        .where('status', isEqualTo: 'pending')
        .get();
    final list = snap.docs
        .map((d) => PendingChange.fromMap(d.id, d.data()))
        .toList()
      ..sort((a, b) => b.createdAtMillis.compareTo(a.createdAtMillis));
    return list;
  }

  Future<List<PendingChange>> fetchMyPendingChanges(String login) async {
    final snap = await FirebaseFirestore.instance
        .collection(_pendingCollection)
        .where('proposedBy', isEqualTo: login)
        .get();
    final list = snap.docs
        .map((d) => PendingChange.fromMap(d.id, d.data()))
        .toList()
      ..sort((a, b) => b.createdAtMillis.compareTo(a.createdAtMillis));
    return list.take(30).toList();
  }

  Future<List<PendingChange>> fetchApprovedContributions({
    String? proposedBy,
  }) async {
    try {
      Query<Map<String, dynamic>> q = FirebaseFirestore.instance
          .collection(_pendingCollection)
          .where('status', isEqualTo: 'approved');
      if (proposedBy != null && proposedBy.trim().isNotEmpty) {
        q = q.where('proposedBy', isEqualTo: proposedBy.trim());
      }
      final snap = await q.get();
      final list = snap.docs
          .map((d) => PendingChange.fromMap(d.id, d.data()))
          .toList()
        ..sort((a, b) {
          final bt = b.reviewedAtMillis > 0 ? b.reviewedAtMillis : b.createdAtMillis;
          final at = a.reviewedAtMillis > 0 ? a.reviewedAtMillis : a.createdAtMillis;
          return bt.compareTo(at);
        });
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> approvePendingChange({
    required PendingChange change,
    required String adminLogin,
    CarModel? existingCar,
    int? overridePoints,
    String? authorLabel,
  }) async {
    final db = FirebaseFirestore.instance;
    final effectiveAuthor = (authorLabel != null && authorLabel.trim().isNotEmpty)
        ? authorLabel.trim()
        : (change.proposedBy.trim().isNotEmpty ? change.proposedBy.trim() : 'Admin');
    final attributedCar = applySectionAttribution(
      change.car,
      authorLabel: effectiveAuthor,
      previous: existingCar,
    );

    final carPayload = attributedCar.toFirestoreMap()
      ..['updatedAt'] = FieldValue.serverTimestamp()
      ..['approvedBy'] = adminLogin;

    final autoTier = evaluateCarContribution(change.car);
    final points =
        (overridePoints != null && overridePoints >= 0)
            ? overridePoints
            : autoTier.points;
    final tier = (overridePoints != null && overridePoints >= 0)
        ? ContributionTier.fromPoints(points)
        : autoTier;
    final nowMillis = DateTime.now().millisecondsSinceEpoch;

    await db
        .collection(_carCollection)
        .doc(attributedCar.docId)
        .set(carPayload, SetOptions(merge: true));

    await db.collection(_pendingCollection).doc(change.id).set(
      {
        'status': 'approved',
        'reviewedBy': adminLogin,
        'reviewedAt': FieldValue.serverTimestamp(),
        'reviewedAtMillis': nowMillis,
        'awardedPoints': points,
        'contributionTier': tier.name,
      },
      SetOptions(merge: true),
    );

    await logAudit(
      actorLogin: adminLogin,
      action: 'Одобрил заявку',
      target:
          '${change.car.displayTitle} (от ${change.proposedBy}, +$points очк.)',
    );
  }

  Future<void> rejectPendingChange({
    required PendingChange change,
    required String adminLogin,
    CarModel? existingCar,
  }) async {
    final db = FirebaseFirestore.instance;
    final proposedUrls = change.car.allCloudinaryUrls();
    final existingUrls =
        existingCar?.allCloudinaryUrls() ?? const <String>{};
    final urlsToDelete = proposedUrls.difference(existingUrls).toList();

    if (urlsToDelete.isNotEmpty) {
      await db.collection(_mediaCleanupCollection).add({
        'urls': urlsToDelete,
        'reason': 'rejected_change',
        'rejectedBy': adminLogin,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }

    // Purge the rejected request document completely
    await db.collection(_pendingCollection).doc(change.id).delete();

    await logAudit(
      actorLogin: adminLogin,
      action: 'Отклонил заявку',
      target: '${change.car.displayTitle} (от ${change.proposedBy})',
    );
  }

  Future<void> cleanupForDeletedCar({
    required String docId,
    required String adminLogin,
    CarModel? deletedCar,
  }) async {
    final cleanId = docId.trim();
    if (cleanId.isEmpty) return;
    try {
      final db = FirebaseFirestore.instance;
      final snap = await db
          .collection(_pendingCollection)
          .where('targetDocId', isEqualTo: cleanId)
          .get();

      if (snap.docs.isNotEmpty) {
        final batch = db.batch();
        for (final doc in snap.docs) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }

      if (deletedCar != null) {
        final urls = deletedCar.allCloudinaryUrls().toList();
        if (urls.isNotEmpty) {
          await db.collection(_mediaCleanupCollection).add({
            'urls': urls,
            'reason': 'deleted_car',
            'deletedBy': adminLogin,
            'createdAt': FieldValue.serverTimestamp(),
          });
        }
      }
    } catch (_) {}
  }

  Future<void> logAudit({
    required String actorLogin,
    required String action,
    required String target,
  }) async {
    try {
      await FirebaseFirestore.instance.collection(_auditCollection).add({
        'actorLogin': actorLogin,
        'action': action,
        'target': target,
        'timestamp': FieldValue.serverTimestamp(),
        'timestampMillis': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (_) {}
  }

  Future<({
    List<AuditLogEntry> items,
    DocumentSnapshot<Map<String, dynamic>>? lastDoc,
    bool hasMore,
  })> fetchAuditLogsPage({
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfterDoc,
  }) async {
    try {
      var q = FirebaseFirestore.instance
          .collection(_auditCollection)
          .orderBy('timestamp', descending: true)
          .limit(limit);
      if (startAfterDoc != null) {
        q = q.startAfterDocument(startAfterDoc);
      }
      final snap = await q.get();
      final items = snap.docs
          .map((d) => AuditLogEntry.fromMap(d.id, d.data()))
          .toList();
      return (
        items: items,
        lastDoc: snap.docs.isNotEmpty ? snap.docs.last : null,
        hasMore: snap.docs.length == limit,
      );
    } catch (_) {
      return (items: <AuditLogEntry>[], lastDoc: null, hasMore: false);
    }
  }

  Future<List<AuditLogEntry>> fetchAuditLogs({int limit = 25}) async {
    final page = await fetchAuditLogsPage(limit: limit);
    return page.items;
  }

  Future<String> getGithubActionsToken() async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('app_settings')
          .doc('admin_secrets')
          .get();
      return (snap.data()?['githubActionsToken'] ?? '').toString().trim();
    } catch (_) {
      return '';
    }
  }

  Future<void> saveGithubActionsToken(String token) async {
    await FirebaseFirestore.instance
        .collection('app_settings')
        .doc('admin_secrets')
        .set(
      {
        'githubActionsToken': token.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<({int runNumber, String status, String conclusion})?>
      fetchWorkflowLatestRun(String workflowFile) async {
    final token = await getGithubActionsToken();
    if (token.isEmpty) return null;
    try {
      final uri = Uri.parse(
        'https://api.github.com/repos/f4est/InfoWire/actions/workflows/$workflowFile/runs?per_page=1',
      );
      final res = await http
          .get(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'InfoWire-Admin',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final runs = data['workflow_runs'];
      if (runs is List && runs.isNotEmpty && runs.first is Map) {
        final r = runs.first as Map;
        return (
          runNumber: (r['run_number'] is num)
              ? (r['run_number'] as num).toInt()
              : 0,
          status: (r['status'] ?? '').toString(),
          conclusion: (r['conclusion'] ?? '').toString(),
        );
      }
    } catch (_) {}
    return null;
  }

  Future<String> triggerGithubWorkflow({
    required String workflowFile,
    required String actorLogin,
    String? workflowTitle,
  }) async {
    final token = await getGithubActionsToken();
    if (token.isEmpty) {
      throw Exception('Сначала укажите GitHub Token (Actions: Read and write)');
    }
    final uri = Uri.parse(
      'https://api.github.com/repos/f4est/InfoWire/actions/workflows/$workflowFile/dispatches',
    );
    final res = await http
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer $token',
            'Accept': 'application/vnd.github+json',
            'Content-Type': 'application/json',
            'User-Agent': 'InfoWire-Admin',
          },
          body: jsonEncode({'ref': 'main'}),
        )
        .timeout(const Duration(seconds: 12));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Ошибка GitHub (${res.statusCode}): ${res.body}');
    }

    await Future<void>.delayed(const Duration(seconds: 2));
    final latest = await fetchWorkflowLatestRun(workflowFile);
    final statusLabel = latest != null && latest.runNumber > 0
        ? '#${latest.runNumber} • ${latest.status}'
        : 'в очереди (204 OK)';

    await logAudit(
      actorLogin: actorLogin,
      action: 'Запустил GitHub Action',
      target: '${workflowTitle ?? workflowFile} ($statusLabel)',
    );
    return statusLabel;
  }
}
