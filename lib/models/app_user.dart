import '../utils/normalizer.dart';

enum UserRole {
  superAdmin,
  admin,
  user;

  String get firestoreValue => switch (this) {
        UserRole.superAdmin => 'super_admin',
        UserRole.admin => 'admin',
        UserRole.user => 'user',
      };

  String get displayName => switch (this) {
        UserRole.superAdmin => 'Главный админ',
        UserRole.admin => 'Админ',
        UserRole.user => 'Пользователь',
      };

  static UserRole fromString(String? value) => switch (value) {
        'super_admin' => UserRole.superAdmin,
        'admin' => UserRole.admin,
        _ => UserRole.user,
      };
}

class UserDevice {
  final String deviceId;
  final String deviceName;
  final int boundAtMillis;

  const UserDevice({
    required this.deviceId,
    required this.deviceName,
    this.boundAtMillis = 0,
  });

  factory UserDevice.fromMap(dynamic raw) {
    if (raw is! Map) {
      return const UserDevice(deviceId: '', deviceName: '');
    }
    return UserDevice(
      deviceId: (raw['deviceId'] ?? '').toString(),
      deviceName: (raw['deviceName'] ?? '').toString(),
      boundAtMillis: (raw['boundAtMillis'] is num)
          ? (raw['boundAtMillis'] as num).toInt()
          : 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'boundAtMillis': boundAtMillis,
      };
}

class UserPermissions {
  final bool canViewCars;
  final bool canProposeAdd;
  final bool canProposeEdit;
  final bool canDirectEdit;
  final bool canDeleteCar;
  final bool canUploadPhotos;
  final bool canViewTrackers;
  final bool canEditTrackers;
  final bool canSyncDatabase;
  final bool canViewImportLogs;
  final bool canManageUsers;
  final bool canApproveChanges;
  final bool canCopyData;
  final bool canScreenshot;
  final bool allowMultipleDevices;

  const UserPermissions({
    this.canViewCars = true,
    this.canProposeAdd = true,
    this.canProposeEdit = true,
    this.canDirectEdit = false,
    this.canDeleteCar = false,
    this.canUploadPhotos = true,
    this.canViewTrackers = true,
    this.canEditTrackers = false,
    this.canSyncDatabase = true,
    this.canViewImportLogs = false,
    this.canManageUsers = false,
    this.canApproveChanges = false,
    this.canCopyData = false,
    this.canScreenshot = false,
    this.allowMultipleDevices = false,
  });

  static const all = UserPermissions(
    canViewCars: true,
    canProposeAdd: true,
    canProposeEdit: true,
    canDirectEdit: true,
    canDeleteCar: true,
    canUploadPhotos: true,
    canViewTrackers: true,
    canEditTrackers: true,
    canSyncDatabase: true,
    canViewImportLogs: true,
    canManageUsers: true,
    canApproveChanges: true,
    canCopyData: true,
    canScreenshot: true,
    allowMultipleDevices: true,
  );

  static const adminDefaults = UserPermissions(
    canViewCars: true,
    canProposeAdd: true,
    canProposeEdit: true,
    canDirectEdit: true,
    canDeleteCar: true,
    canUploadPhotos: true,
    canViewTrackers: true,
    canEditTrackers: true,
    canSyncDatabase: true,
    canViewImportLogs: true,
    canManageUsers: true,
    canApproveChanges: true,
    canCopyData: true,
    canScreenshot: false,
  );

  static const userDefaults = UserPermissions();

  factory UserPermissions.fromMap(dynamic raw) {
    if (raw is! Map) return userDefaults;
    bool b(String key, bool fallback) =>
        raw[key] is bool ? raw[key] as bool : fallback;
    return UserPermissions(
      canViewCars: b('canViewCars', true),
      canProposeAdd: b('canProposeAdd', true),
      canProposeEdit: b('canProposeEdit', true),
      canDirectEdit: b('canDirectEdit', false),
      canDeleteCar: b('canDeleteCar', false),
      canUploadPhotos: b('canUploadPhotos', true),
      canViewTrackers: b('canViewTrackers', true),
      canEditTrackers: b('canEditTrackers', false),
      canSyncDatabase: b('canSyncDatabase', true),
      canViewImportLogs: b('canViewImportLogs', false),
      canManageUsers: b('canManageUsers', false),
      canApproveChanges: b('canApproveChanges', false),
      canCopyData: b('canCopyData', false),
      canScreenshot: b('canScreenshot', false),
      allowMultipleDevices: b('allowMultipleDevices', false),
    );
  }

  Map<String, dynamic> toMap() => {
        'canViewCars': canViewCars,
        'canProposeAdd': canProposeAdd,
        'canProposeEdit': canProposeEdit,
        'canDirectEdit': canDirectEdit,
        'canDeleteCar': canDeleteCar,
        'canUploadPhotos': canUploadPhotos,
        'canViewTrackers': canViewTrackers,
        'canEditTrackers': canEditTrackers,
        'canSyncDatabase': canSyncDatabase,
        'canViewImportLogs': canViewImportLogs,
        'canManageUsers': canManageUsers,
        'canApproveChanges': canApproveChanges,
        'canCopyData': canCopyData,
        'canScreenshot': canScreenshot,
        'allowMultipleDevices': allowMultipleDevices,
      };

  UserPermissions copyWith({
    bool? canViewCars,
    bool? canProposeAdd,
    bool? canProposeEdit,
    bool? canDirectEdit,
    bool? canDeleteCar,
    bool? canUploadPhotos,
    bool? canViewTrackers,
    bool? canEditTrackers,
    bool? canSyncDatabase,
    bool? canViewImportLogs,
    bool? canManageUsers,
    bool? canApproveChanges,
    bool? canCopyData,
    bool? canScreenshot,
    bool? allowMultipleDevices,
  }) =>
      UserPermissions(
        canViewCars: canViewCars ?? this.canViewCars,
        canProposeAdd: canProposeAdd ?? this.canProposeAdd,
        canProposeEdit: canProposeEdit ?? this.canProposeEdit,
        canDirectEdit: canDirectEdit ?? this.canDirectEdit,
        canDeleteCar: canDeleteCar ?? this.canDeleteCar,
        canUploadPhotos: canUploadPhotos ?? this.canUploadPhotos,
        canViewTrackers: canViewTrackers ?? this.canViewTrackers,
        canEditTrackers: canEditTrackers ?? this.canEditTrackers,
        canSyncDatabase: canSyncDatabase ?? this.canSyncDatabase,
        canViewImportLogs: canViewImportLogs ?? this.canViewImportLogs,
        canManageUsers: canManageUsers ?? this.canManageUsers,
        canApproveChanges: canApproveChanges ?? this.canApproveChanges,
        canCopyData: canCopyData ?? this.canCopyData,
        canScreenshot: canScreenshot ?? this.canScreenshot,
        allowMultipleDevices: allowMultipleDevices ?? this.allowMultipleDevices,
      );
}

class AppUser {
  final String login;
  final String loginNormalized;
  final String passwordHash;
  final UserRole role;
  final bool isBlocked;
  final String activeDeviceId;
  final String deviceName;
  final List<UserDevice> devices;
  final int maxDevices;
  final int lastLoginMillis;
  final int expiresAtMillis;
  final UserPermissions permissions;

  const AppUser({
    required this.login,
    required this.loginNormalized,
    required this.passwordHash,
    required this.role,
    this.isBlocked = false,
    this.activeDeviceId = '',
    this.deviceName = '',
    this.devices = const [],
    this.maxDevices = 1,
    this.lastLoginMillis = 0,
    this.expiresAtMillis = 0,
    required this.permissions,
  });

  bool get isSuperAdmin => role == UserRole.superAdmin;
  bool get isAdminOrAbove =>
      role == UserRole.superAdmin || role == UserRole.admin;
  bool get isExpired =>
      !isSuperAdmin &&
      expiresAtMillis > 0 &&
      DateTime.now().millisecondsSinceEpoch > expiresAtMillis;

  String get primaryDeviceId =>
      devices.isNotEmpty ? devices.first.deviceId : activeDeviceId;

  String get primaryDeviceName =>
      devices.isNotEmpty ? devices.first.deviceName : deviceName;

  bool isDeviceAllowed(String deviceId) {
    if (isSuperAdmin) return true;
    if (effectivePermissions.allowMultipleDevices) return true;
    if (devices.isEmpty && primaryDeviceId.isEmpty) return true;
    if (devices.any((d) => d.deviceId == deviceId)) return true;
    if (primaryDeviceId == deviceId) return true;
    return devices.length < maxDevices;
  }

  UserPermissions get effectivePermissions =>
      isSuperAdmin ? UserPermissions.all : permissions;

  factory AppUser.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    final login = (map['login'] ?? fallbackId ?? '').toString().trim();
    final role = UserRole.fromString(map['role']?.toString());

    int lastLogin = 0;
    final rawLast = map['lastLoginAt'] ?? map['lastLoginMillis'];
    if (rawLast is int) {
      lastLogin = rawLast;
    } else if (rawLast != null) {
      try {
        lastLogin = (rawLast as dynamic).millisecondsSinceEpoch as int;
      } catch (_) {}
    }

    final activeDeviceId = (map['activeDeviceId'] ?? '').toString();
    final deviceName = (map['deviceName'] ?? '').toString();
    final rawDevices = map['devices'];
    final devices = <UserDevice>[];
    if (rawDevices is List) {
      for (final d in rawDevices) {
        final parsed = UserDevice.fromMap(d);
        if (parsed.deviceId.isNotEmpty &&
            !devices.any((e) => e.deviceId == parsed.deviceId)) {
          devices.add(parsed);
        }
      }
    }
    if (devices.isEmpty && activeDeviceId.isNotEmpty) {
      devices.add(
        UserDevice(
          deviceId: activeDeviceId,
          deviceName: deviceName,
          boundAtMillis: lastLogin,
        ),
      );
    }

    final rawMaxDevices = (map['maxDevices'] is num)
        ? (map['maxDevices'] as num).toInt()
        : 1;

    return AppUser(
      login: login,
      loginNormalized:
          (map['loginNormalized'] ?? normalizeText(login)).toString(),
      passwordHash: (map['passwordHash'] ?? '').toString(),
      role: role,
      isBlocked: map['isBlocked'] == true,
      activeDeviceId:
          devices.isNotEmpty ? devices.first.deviceId : activeDeviceId,
      deviceName: devices.isNotEmpty ? devices.first.deviceName : deviceName,
      devices: devices,
      maxDevices: rawMaxDevices < 1 ? 1 : rawMaxDevices,
      lastLoginMillis: lastLogin,
      expiresAtMillis: (map['expiresAtMillis'] is num)
          ? (map['expiresAtMillis'] as num).toInt()
          : 0,
      permissions: role == UserRole.superAdmin
          ? UserPermissions.all
          : UserPermissions.fromMap(map['permissions']),
    );
  }

  Map<String, dynamic> toMap() => {
        'login': login,
        'loginNormalized': loginNormalized,
        'passwordHash': passwordHash,
        'role': role.firestoreValue,
        'isBlocked': isBlocked,
        'activeDeviceId': primaryDeviceId,
        'deviceName': primaryDeviceName,
        'devices': devices.map((d) => d.toMap()).toList(),
        'maxDevices': maxDevices,
        'lastLoginMillis': lastLoginMillis,
        'expiresAtMillis': expiresAtMillis,
        'permissions': effectivePermissions.toMap(),
      };
}

class AuditLogEntry {
  final String id;
  final String actorLogin;
  final String action;
  final String target;
  final int timestampMillis;

  const AuditLogEntry({
    required this.id,
    required this.actorLogin,
    required this.action,
    required this.target,
    required this.timestampMillis,
  });

  factory AuditLogEntry.fromMap(String id, Map<String, dynamic> map) {
    int ts = 0;
    final raw = map['timestamp'] ?? map['timestampMillis'];
    if (raw is int) {
      ts = raw;
    } else if (raw != null) {
      try {
        ts = (raw as dynamic).millisecondsSinceEpoch as int;
      } catch (_) {}
    }
    return AuditLogEntry(
      id: id,
      actorLogin: (map['actorLogin'] ?? '').toString(),
      action: (map['action'] ?? '').toString(),
      target: (map['target'] ?? '').toString(),
      timestampMillis: ts,
    );
  }
}
