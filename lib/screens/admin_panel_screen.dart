import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/app_user.dart';
import '../models/car_model.dart';
import '../models/pending_change.dart';
import '../state/app_state.dart';
import '../utils/normalizer.dart';
import 'model_detail_screen.dart';

class AdminPanelScreen extends StatefulWidget {
  final AppState appState;

  const AdminPanelScreen({super.key, required this.appState});

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> {
  List<AppUser> _users = [];
  List<PendingChange> _pending = [];
  List<AuditLogEntry> _auditLogs = [];
  DocumentSnapshot<Map<String, dynamic>>? _auditLastDoc;
  bool _auditHasMore = false;
  bool _loadingMoreAudit = false;
  bool _loading = true;

  String _userQuery = '';
  String _userFilter = 'all';
  String _userSort = 'role';

  String _reqQuery = '';
  String _reqFilter = 'all';
  String _reqSort = 'newest';

  String _auditQuery = '';
  String _auditFilter = 'all';
  String _auditSort = 'newest';

  @override
  void initState() {
    super.initState();
    _lastKnownPendingCount = widget.appState.pendingCount;
    widget.appState.addListener(_onAppStateChanged);
    _loadAll();
  }

  int _lastKnownPendingCount = -1;

  void _onAppStateChanged() {
    if (!mounted) return;
    if (widget.appState.pendingCount != _lastKnownPendingCount) {
      _lastKnownPendingCount = widget.appState.pendingCount;
      _loadAll(silent: true);
    }
  }

  @override
  void dispose() {
    widget.appState.removeListener(_onAppStateChanged);
    super.dispose();
  }

  Future<void> _loadAll({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final auth = widget.appState.authService;
      final results = await Future.wait([
        auth.fetchAllUsers(),
        auth.fetchPendingChanges(),
        auth.fetchAuditLogsPage(limit: 25),
      ]);
      if (!mounted) return;
      final auditPage = results[2] as ({
        List<AuditLogEntry> items,
        DocumentSnapshot<Map<String, dynamic>>? lastDoc,
        bool hasMore,
      });
      setState(() {
        _users = results[0] as List<AppUser>;
        _pending = results[1] as List<PendingChange>;
        _auditLogs = auditPage.items;
        _auditLastDoc = auditPage.lastDoc;
        _auditHasMore = auditPage.hasMore;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMoreAuditLogs() async {
    if (_loadingMoreAudit || !_auditHasMore || _auditLastDoc == null) return;
    setState(() => _loadingMoreAudit = true);
    try {
      final page = await widget.appState.authService.fetchAuditLogsPage(
        limit: 25,
        startAfterDoc: _auditLastDoc,
      );
      if (!mounted) return;
      setState(() {
        _auditLogs = [..._auditLogs, ...page.items];
        _auditLastDoc = page.lastDoc ?? _auditLastDoc;
        _auditHasMore = page.hasMore;
        _loadingMoreAudit = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMoreAudit = false);
    }
  }

  Future<void> _showCreateUserDialog() async {
    final current = widget.appState.currentUser;
    if (current == null) return;

    final loginCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    UserRole selectedRole = UserRole.user;
    UserPermissions perms = UserPermissions.userDefaults;
    int expiresAtMillis = 0;

    int addDaysMillis(int days) =>
        DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch;

    String generatePassword() {
      const chars = 'abcdefghjkmnpqrstuvwxyz23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
      final rand = Random.secure();
      return List.generate(8, (_) => chars[rand.nextInt(chars.length)]).join();
    }

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Создать пользователя'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: loginCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Логин *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  decoration: InputDecoration(
                    labelText: 'Пароль * (мин. 4 символа)',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      tooltip: 'Сгенерировать пароль',
                      icon: const Icon(Icons.casino_outlined),
                      onPressed: () {
                        passCtrl.text = generatePassword();
                      },
                    ),
                  ),
                ),
                if (current.isSuperAdmin) ...[
                  const SizedBox(height: 12),
                  SegmentedButton<UserRole>(
                    segments: const [
                      ButtonSegment(
                        value: UserRole.user,
                        label: Text('Пользователь'),
                      ),
                      ButtonSegment(
                        value: UserRole.admin,
                        label: Text('Админ'),
                      ),
                    ],
                    selected: {selectedRole},
                    onSelectionChanged: (s) {
                      setDialogState(() {
                        selectedRole = s.first;
                        perms = selectedRole == UserRole.admin
                            ? UserPermissions.adminDefaults
                            : UserPermissions.userDefaults;
                      });
                    },
                  ),
                ],
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Срок доступа',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Бессрочно'),
                      selected: expiresAtMillis == 0,
                      onSelected: (_) =>
                          setDialogState(() => expiresAtMillis = 0),
                    ),
                    ChoiceChip(
                      label: const Text('1 мес'),
                      selected: expiresAtMillis > 0 &&
                          expiresAtMillis <= addDaysMillis(35),
                      onSelected: (_) => setDialogState(
                        () => expiresAtMillis = addDaysMillis(30),
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('3 мес'),
                      selected: expiresAtMillis > addDaysMillis(35) &&
                          expiresAtMillis <= addDaysMillis(95),
                      onSelected: (_) => setDialogState(
                        () => expiresAtMillis = addDaysMillis(90),
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('1 год'),
                      selected: expiresAtMillis > addDaysMillis(95),
                      onSelected: (_) => setDialogState(
                        () => expiresAtMillis = addDaysMillis(365),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await widget.appState.authService.createUser(
                    login: loginCtrl.text,
                    password: passCtrl.text,
                    role: selectedRole,
                    permissions: perms,
                    actorLogin: current.login,
                    expiresAtMillis: expiresAtMillis,
                  );
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (!ctx.mounted) return;
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(
                      content: Text(
                        e.toString().replaceFirst('Exception: ', ''),
                      ),
                    ),
                  );
                }
              },
              child: const Text('Создать'),
            ),
          ],
        ),
      ),
    );
    final createdLogin = loginCtrl.text.trim();
    final createdPass = passCtrl.text;
    loginCtrl.dispose();
    passCtrl.dispose();

    if (created == true) {
      await _loadAll();
      if (mounted) {
        await _showClientCredentialsDialog(
          login: createdLogin,
          password: createdPass,
          expiresAtMillis: expiresAtMillis,
        );
      }
    }
  }

  Future<void> _showClientCredentialsDialog({
    required String login,
    required String password,
    required int expiresAtMillis,
  }) async {
    final linkCtrl = TextEditingController();
    final expiryText = expiresAtMillis == 0
        ? 'Бессрочно'
        : 'До ${_formatDateOnly(expiresAtMillis)}';

    String buildMessage() {
      final customLink = linkCtrl.text.trim();
      return [
        'Доступ к приложению InfoWire:',
        'Логин: $login',
        'Пароль: $password',
        'Срок действия: $expiryText',
        if (customLink.isNotEmpty) 'Скачать приложение: $customLink',
        'Важно: логин привязывается к 1 устройству при первом входе.',
      ].join('\n');
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Данные клиента готовы'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: linkCtrl,
                  onChanged: (_) => setDlgState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Ссылка на скачивание APK (по желанию)',
                    hintText: 'Например, ваша ссылка на Google Drive',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SelectableText(
                    buildMessage(),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Закрыть'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: buildMessage()));
                if (ctx.mounted) Navigator.pop(ctx);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Данные для клиента скопированы'),
                  ),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Скопировать для клиента'),
            ),
          ],
        ),
      ),
    );
    linkCtrl.dispose();
  }

  Future<void> _openUserEditor(AppUser target) async {
    final actor = widget.appState.currentUser;
    if (actor == null) return;
    // Only super_admin can edit another admin; nobody edits super_admin
    if (target.isSuperAdmin) return;
    if (target.isAdminOrAbove && !actor.isSuperAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Менять права админов может только главный админ'),
        ),
      );
      return;
    }

    UserRole role = target.role;
    bool isBlocked = target.isBlocked;
    int expiresAtMillis = target.expiresAtMillis;
    int maxDevices = target.maxDevices;
    UserPermissions perms = target.permissions;
    final newPassCtrl = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.85,
          maxChildSize: 0.95,
          builder: (_, scrollCtrl) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            target.login,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(
                            target.activeDeviceId.isNotEmpty
                                ? 'Устройство: ${target.deviceName}'
                                : 'Устройство не привязано',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (actor.isSuperAdmin) ...[
                      Text(
                        'Роль',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<UserRole>(
                        segments: const [
                          ButtonSegment(
                            value: UserRole.user,
                            label: Text('Пользователь'),
                          ),
                          ButtonSegment(
                            value: UserRole.admin,
                            label: Text('Админ'),
                          ),
                        ],
                        selected: {role},
                        onSelectionChanged: (s) {
                          setSheetState(() => role = s.first);
                        },
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: target.activeDeviceId.isEmpty
                                ? null
                                : () async {
                                    await widget.appState.authService
                                        .resetUserDevice(
                                      user: target,
                                      actorLogin: actor.login,
                                    );
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    await _loadAll();
                                  },
                            icon: const Icon(Icons.phonelink_erase_outlined),
                            label: const Text('Сбросить устройство'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            perms.allowMultipleDevices
                                ? 'Устройства: безлимит (∞)'
                                : 'Мест для устройств: $maxDevices (занято: ${target.devices.length})',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                        IconButton.outlined(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Уменьшить лимит',
                          onPressed: perms.allowMultipleDevices || maxDevices <= 1
                              ? null
                              : () => setSheetState(() => maxDevices--),
                          icon: const Icon(Icons.remove, size: 18),
                        ),
                        const SizedBox(width: 6),
                        FilledButton.tonalIcon(
                          onPressed: perms.allowMultipleDevices
                              ? null
                              : () => setSheetState(() => maxDevices++),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('+1 место'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Заблокировать аккаунт'),
                      value: isBlocked,
                      onChanged: (v) => setSheetState(() => isBlocked = v),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      expiresAtMillis == 0
                          ? 'Доступ: бессрочно'
                          : 'Доступ до: ${_formatDateOnly(expiresAtMillis)}',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ActionChip(
                          label: const Text('Бессрочно'),
                          onPressed: () =>
                              setSheetState(() => expiresAtMillis = 0),
                        ),
                        ActionChip(
                          label: const Text('+30 дней'),
                          onPressed: () => setSheetState(() {
                            final base = expiresAtMillis >
                                    DateTime.now().millisecondsSinceEpoch
                                ? DateTime.fromMillisecondsSinceEpoch(
                                    expiresAtMillis,
                                  )
                                : DateTime.now();
                            expiresAtMillis = base
                                .add(const Duration(days: 30))
                                .millisecondsSinceEpoch;
                          }),
                        ),
                        ActionChip(
                          label: const Text('+90 дней'),
                          onPressed: () => setSheetState(() {
                            final base = expiresAtMillis >
                                    DateTime.now().millisecondsSinceEpoch
                                ? DateTime.fromMillisecondsSinceEpoch(
                                    expiresAtMillis,
                                  )
                                : DateTime.now();
                            expiresAtMillis = base
                                .add(const Duration(days: 90))
                                .millisecondsSinceEpoch;
                          }),
                        ),
                        ActionChip(
                          label: const Text('+1 год'),
                          onPressed: () => setSheetState(() {
                            final base = expiresAtMillis >
                                    DateTime.now().millisecondsSinceEpoch
                                ? DateTime.fromMillisecondsSinceEpoch(
                                    expiresAtMillis,
                                  )
                                : DateTime.now();
                            expiresAtMillis = base
                                .add(const Duration(days: 365))
                                .millisecondsSinceEpoch;
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: newPassCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Новый пароль (если нужно сменить)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Авто и фото',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Просмотр авто и подбора'),
                      value: perms.canViewCars,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canViewCars: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Предлагать добавление авто'),
                      subtitle: const Text('Через заявку на одобрение админом'),
                      value: perms.canProposeAdd,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canProposeAdd: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Предлагать правки авто'),
                      subtitle: const Text('Через заявку на одобрение админом'),
                      value: perms.canProposeEdit,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canProposeEdit: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Прямое редактирование без модерации'),
                      value: perms.canDirectEdit,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canDirectEdit: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Удаление карточек авто'),
                      value: perms.canDeleteCar,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canDeleteCar: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Загрузка и удаление фото'),
                      value: perms.canUploadPhotos,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canUploadPhotos: v),
                      ),
                    ),
                    const Divider(),
                    Text(
                      'Трекеры',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Просмотр вкладки «Трекеры»'),
                      value: perms.canViewTrackers,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canViewTrackers: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Редактирование трекеров'),
                      value: perms.canEditTrackers,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canEditTrackers: v),
                      ),
                    ),
                    const Divider(),
                    Text(
                      'Система и безопасность',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Синхронизация базы'),
                      value: perms.canSyncDatabase,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canSyncDatabase: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Просмотр истории импорта'),
                      value: perms.canViewImportLogs,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canViewImportLogs: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Одобрение заявок'),
                      value: perms.canApproveChanges,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canApproveChanges: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Управление пользователями'),
                      value: perms.canManageUsers,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canManageUsers: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Копирование текста и инструкций'),
                      value: perms.canCopyData,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canCopyData: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Безлимит устройств'),
                      subtitle: Text(
                        'При выключении сохраняются первые $maxDevices устр.',
                      ),
                      value: perms.allowMultipleDevices,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(allowMultipleDevices: v),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Разрешить скриншоты и запись экрана'),
                      subtitle: const Text('Снимает FLAG_SECURE для этого пользователя'),
                      value: perms.canScreenshot,
                      onChanged: (v) => setSheetState(
                        () => perms = perms.copyWith(canScreenshot: v),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: Colors.red),
                      onPressed: () async {
                        await widget.appState.authService.deleteUser(
                          user: target,
                          actorLogin: actor.login,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadAll();
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Удалить пользователя'),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      final updated = AppUser(
                        login: target.login,
                        loginNormalized: target.loginNormalized,
                        passwordHash: target.passwordHash,
                        role: role,
                        isBlocked: isBlocked,
                        activeDeviceId: target.primaryDeviceId,
                        deviceName: target.primaryDeviceName,
                        devices: target.devices,
                        maxDevices: maxDevices,
                        lastLoginMillis: target.lastLoginMillis,
                        expiresAtMillis: expiresAtMillis,
                        permissions: perms,
                      );
                      await widget.appState.authService.updateUser(
                        user: updated,
                        actorLogin: actor.login,
                        newPassword: newPassCtrl.text.trim(),
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      await _loadAll();
                    },
                    child: const Text('Сохранить изменения'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    newPassCtrl.dispose();
  }

  List<String> _buildDiffLines(CarModel? oldCar, CarModel nextCar) {
    final diffs = <String>[];
    void check(String label, String oldVal, String newVal) {
      final o = oldVal.trim();
      final n = newVal.trim();
      if (oldCar == null) {
        if (n.isNotEmpty) diffs.add('$label: $n');
      } else if (o != n) {
        diffs.add('$label: ${o.isEmpty ? "—" : o} → ${n.isEmpty ? "—" : n}');
      }
    }

    check('Сторона', oldCar?.side.raw ?? '', nextCar.side.raw);
    check('Стартер', oldCar?.starter.raw ?? '', nextCar.starter.raw);
    check('Бензонасос', oldCar?.fuelPump.raw ?? '', nextCar.fuelPump.raw);
    check('Зажигание', oldCar?.ignition.raw ?? '', nextCar.ignition.raw);
    check('Плюс', oldCar?.plus.raw ?? '', nextCar.plus.raw);
    check('Минус', oldCar?.minus.raw ?? '', nextCar.minus.raw);
    check('CAN-H', oldCar?.canH.raw ?? '', nextCar.canH.raw);
    check('CAN-L', oldCar?.canL.raw ?? '', nextCar.canL.raw);
    check('CAN +', oldCar?.canPlus.raw ?? '', nextCar.canPlus.raw);
    check('CAN -', oldCar?.canMinus.raw ?? '', nextCar.canMinus.raw);
    check('Заметки', oldCar?.notes ?? '', nextCar.notes);

    final oldPhotos = oldCar?.allPhotos.length ?? 0;
    final newPhotos = nextCar.allPhotos.length;
    if (oldPhotos != newPhotos) {
      diffs.add('Фото: $oldPhotos → $newPhotos');
    }
    return diffs;
  }

  String _formatTime(int millis) {
    if (millis <= 0) return 'Не входил';
    final dt = DateTime.fromMillisecondsSinceEpoch(millis).toLocal();
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(dt.day)}.${p(dt.month)} ${p(dt.hour)}:${p(dt.minute)}';
  }

  String _formatDateOnly(int millis) {
    final dt = DateTime.fromMillisecondsSinceEpoch(millis).toLocal();
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(dt.day)}.${p(dt.month)}.${dt.year}';
  }

  Widget _buildTabToolbar({
    required String searchHint,
    required String query,
    required ValueChanged<String> onQueryChanged,
    required List<({String id, String label})> filters,
    required String activeFilter,
    required ValueChanged<String> onFilterChanged,
    required List<({String id, String label})> sorts,
    required String activeSort,
    required ValueChanged<String> onSortChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: searchHint,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () => onQueryChanged(''),
                          ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  onChanged: onQueryChanged,
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                tooltip: 'Сортировка',
                initialValue: activeSort,
                onSelected: onSortChanged,
                itemBuilder: (_) => sorts
                    .map(
                      (s) => CheckedPopupMenuItem<String>(
                        value: s.id,
                        checked: activeSort == s.id,
                        child: Text(s.label),
                      ),
                    )
                    .toList(),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Theme.of(context)
                          .colorScheme
                          .outline
                          .withValues(alpha: 0.4),
                    ),
                  ),
                  child: const Icon(Icons.sort_rounded, size: 20),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: filters.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final f = filters[idx];
                return ChoiceChip(
                  label: Text(f.label, style: const TextStyle(fontSize: 12)),
                  selected: activeFilter == f.id,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onFilterChanged(f.id),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<AppUser> _filteredUsers() {
    final q = normalizeText(_userQuery);
    final list = _users.where((u) {
      switch (_userFilter) {
        case 'admins':
          if (!u.isAdminOrAbove) return false;
          break;
        case 'users':
          if (u.isAdminOrAbove) return false;
          break;
        case 'blocked':
          if (!u.isBlocked) return false;
          break;
        case 'bound':
          if (u.activeDeviceId.isEmpty) return false;
          break;
      }
      if (q.isEmpty) return true;
      return normalizeText('${u.login} ${u.deviceName} ${u.role.displayName}')
          .contains(q);
    }).toList();

    list.sort((a, b) {
      switch (_userSort) {
        case 'name':
          return a.loginNormalized.compareTo(b.loginNormalized);
        case 'lastLogin':
          return b.lastLoginMillis.compareTo(a.lastLoginMillis);
        case 'role':
        default:
          int rank(UserRole r) => switch (r) {
                UserRole.superAdmin => 0,
                UserRole.admin => 1,
                UserRole.user => 2,
              };
          final rCmp = rank(a.role).compareTo(rank(b.role));
          if (rCmp != 0) return rCmp;
          return a.loginNormalized.compareTo(b.loginNormalized);
      }
    });
    return list;
  }

  List<PendingChange> _filteredPending() {
    final q = normalizeText(_reqQuery);
    final list = _pending.where((req) {
      if (_reqFilter == 'add' && !req.isAdd) return false;
      if (_reqFilter == 'edit' && req.isAdd) return false;
      if (q.isEmpty) return true;
      return normalizeText(
        '${req.car.displayTitle} ${req.proposedBy} ${req.type}',
      ).contains(q);
    }).toList();

    list.sort((a, b) {
      switch (_reqSort) {
        case 'oldest':
          return a.createdAtMillis.compareTo(b.createdAtMillis);
        case 'author':
          return a.proposedBy.toLowerCase().compareTo(
                b.proposedBy.toLowerCase(),
              );
        case 'newest':
        default:
          return b.createdAtMillis.compareTo(a.createdAtMillis);
      }
    });
    return list;
  }

  List<AuditLogEntry> _filteredAudit() {
    final q = normalizeText(_auditQuery);
    final list = _auditLogs.where((log) {
      final act = normalizeText(log.action);
      switch (_auditFilter) {
        case 'auth':
          if (!act.contains('вход') &&
              !act.contains('выход') &&
              !act.contains('устройств') &&
              !act.contains('пользовател') &&
              !act.contains('блок')) {
            return false;
          }
          break;
        case 'changes':
          if (!act.contains('модел') &&
              !act.contains('заяв') &&
              !act.contains('импорт') &&
              !act.contains('одобр') &&
              !act.contains('отклон') &&
              !act.contains('добав') &&
              !act.contains('редакт') &&
              !act.contains('удал')) {
            return false;
          }
          break;
        case 'security':
          if (!act.contains('скрин') &&
              !act.contains('копир') &&
              !act.contains('прав') &&
              !act.contains('доступ') &&
              !act.contains('роль') &&
              !act.contains('парол')) {
            return false;
          }
          break;
      }
      if (q.isEmpty) return true;
      return normalizeText('${log.actorLogin} ${log.action} ${log.target}')
          .contains(q);
    }).toList();

    list.sort((a, b) {
      switch (_auditSort) {
        case 'oldest':
          return a.timestampMillis.compareTo(b.timestampMillis);
        case 'actor':
          return a.actorLogin.toLowerCase().compareTo(
                b.actorLogin.toLowerCase(),
              );
        case 'newest':
        default:
          return b.timestampMillis.compareTo(a.timestampMillis);
      }
    });
    return list;
  }

  Future<void> _showActionsLauncher() async {
    final actor = widget.appState.currentUser;
    if (actor == null) return;
    final tokenCtrl = TextEditingController(
      text: await widget.appState.authService.getGithubActionsToken(),
    );
    if (!mounted) {
      tokenCtrl.dispose();
      return;
    }

    const workflows = [
      (
        file: 'daily-sheet-sync.yml',
        title: 'Импорт Google Таблицы',
        sub: 'Подтянуть новые авто и фото в ветку media',
        icon: Icons.table_chart_outlined,
      ),
      (
        file: 'sync-starline.yml',
        title: 'Синхронизация StarLine',
        sub: 'Дополнить CAN-H / CAN-L и недостающие модели',
        icon: Icons.hub_outlined,
      ),
      (
        file: 'compress-cloudinary.yml',
        title: 'Сжатие и очистка Cloudinary',
        sub: 'Пережать старые фото в WebP и удалить лишние',
        icon: Icons.compress_rounded,
      ),
      (
        file: 'backup-firestore.yml',
        title: 'Бэкап базы данных',
        sub: 'Зашифрованный снимок Firestore в ветку backups',
        icon: Icons.backup_outlined,
      ),
      (
        file: 'android-release.yml',
        title: 'Сборка нового APK',
        sub: 'Выпустить релизную сборку в GitHub Releases',
        icon: Icons.android_rounded,
      ),
    ];

    String? runningFile;
    final statusMap = <String, String>{};
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              MediaQuery.of(ctx).viewInsets.bottom + 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Запуск GitHub Actions',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: tokenCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'GitHub Token (Actions: Read & write)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: () async {
                          await widget.appState.authService
                              .saveGithubActionsToken(tokenCtrl.text);
                          if (!ctx.mounted) return;
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(content: Text('Токен сохранён')),
                          );
                        },
                        child: const Text('Сохранить'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final wf in workflows)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(wf.icon),
                        title: Text(
                          wf.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          statusMap[wf.file] != null
                              ? '${wf.sub}\nСтатус: ${statusMap[wf.file]}'
                              : wf.sub,
                        ),
                        trailing: runningFile == wf.file
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.play_arrow_rounded),
                        onTap: runningFile != null
                            ? null
                            : () async {
                                setSheetState(() => runningFile = wf.file);
                                try {
                                  final st = await widget.appState.authService
                                      .triggerGithubWorkflow(
                                    workflowFile: wf.file,
                                    actorLogin: actor.login,
                                    workflowTitle: wf.title,
                                  );
                                  if (ctx.mounted) {
                                    setSheetState(() => statusMap[wf.file] = st);
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      SnackBar(
                                        content: Text('«${wf.title}»: $st'),
                                      ),
                                    );
                                  }
                                  await _loadAll(silent: true);
                                } catch (e) {
                                  if (!ctx.mounted) return;
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        e
                                            .toString()
                                            .replaceFirst('Exception: ', ''),
                                      ),
                                    ),
                                  );
                                } finally {
                                  if (ctx.mounted) {
                                    setSheetState(() => runningFile = null);
                                  }
                                }
                              },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    tokenCtrl.dispose();
  }

  Future<void> _showSheetImportConfigDialog() async {
    final docRef = FirebaseFirestore.instance
        .collection('app_settings')
        .doc('sheet_import_config');
    Map<String, dynamic> data = {};
    try {
      final snap = await docRef.get();
      if (snap.exists && snap.data() != null) {
        data = snap.data()!;
      }
    } catch (_) {}

    if (!mounted) return;
    bool importStarter = data['importStarter'] != false;
    bool importFuelPump = data['importFuelPump'] != false;
    bool importIgnition = data['importIgnition'] != false;
    bool importPlus = data['importPlus'] != false;
    bool importMinus = data['importMinus'] != false;
    bool importSide = data['importSide'] != false;
    bool onlyFillEmpty = data['onlyFillEmpty'] == true;
    final brandsCtrl = TextEditingController(
      text: (data['ignoredBrands'] is List)
          ? (data['ignoredBrands'] as List).join(', ')
          : '',
    );
    final modelsCtrl = TextEditingController(
      text: (data['ignoredModels'] is List)
          ? (data['ignoredModels'] as List).join(', ')
          : '',
    );
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Импорт Google Таблицы'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Выберите, какие поля брать из таблицы, а какие игнорировать при ежедневном импорте:',
                    style: TextStyle(fontSize: 12.5, color: Colors.grey),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Провод стартера'),
                    value: importStarter,
                    onChanged: (v) => setLocal(() => importStarter = v),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Провод бензонасоса'),
                    value: importFuelPump,
                    onChanged: (v) => setLocal(() => importFuelPump = v),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Провод зажигания'),
                    value: importIgnition,
                    onChanged: (v) => setLocal(() => importIgnition = v),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Провод плюс (+)'),
                    value: importPlus,
                    onChanged: (v) => setLocal(() => importPlus = v),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Провод минус (-)'),
                    value: importMinus,
                    onChanged: (v) => setLocal(() => importMinus = v),
                  ),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Сторона / расположение'),
                    value: importSide,
                    onChanged: (v) => setLocal(() => importSide = v),
                  ),
                  const Divider(),
                  SwitchListTile(
                    dense: true,
                    title: const Text('Заполнять только пустые поля'),
                    subtitle: const Text(
                      'Не перезаписывать уже заполненные значения',
                    ),
                    value: onlyFillEmpty,
                    onChanged: (v) => setLocal(() => onlyFillEmpty = v),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: brandsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Игнорировать марки (через запятую)',
                      hintText: 'Например: ваз, уаз',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: modelsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Игнорировать модели (через запятую)',
                      hintText: 'Например: тест, демо',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setLocal(() => saving = true);
                      final ignoredBrands = brandsCtrl.text
                          .split(',')
                          .map((e) => e.trim())
                          .where((e) => e.isNotEmpty)
                          .toList();
                      final ignoredModels = modelsCtrl.text
                          .split(',')
                          .map((e) => e.trim())
                          .where((e) => e.isNotEmpty)
                          .toList();
                      await docRef.set({
                        'importStarter': importStarter,
                        'importFuelPump': importFuelPump,
                        'importIgnition': importIgnition,
                        'importPlus': importPlus,
                        'importMinus': importMinus,
                        'importSide': importSide,
                        'onlyFillEmpty': onlyFillEmpty,
                        'ignoredBrands': ignoredBrands,
                        'ignoredModels': ignoredModels,
                        'updatedAt': FieldValue.serverTimestamp(),
                      }, SetOptions(merge: true));
                      await widget.appState.authService.logAudit(
                        actorLogin:
                            widget.appState.currentUser?.login ?? 'admin',
                        action: 'Обновил настройки импорта Google Таблицы',
                        target: 'sheet_import_config',
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Настройки импорта сохранены'),
                          ),
                        );
                      }
                    },
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    brandsCtrl.dispose();
    modelsCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final actor = widget.appState.currentUser;
    final perms = widget.appState.permissions;
    final canUsers = (actor?.isAdminOrAbove ?? false) || perms.canManageUsers;

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Админ-панель'),
          actions: [
            if (actor?.isAdminOrAbove ?? false) ...[
              IconButton(
                tooltip: 'Настройки импорта Google Таблицы',
                icon: const Icon(Icons.table_chart_outlined),
                onPressed: _showSheetImportConfigDialog,
              ),
              IconButton(
                tooltip: 'Запуск GitHub Actions',
                icon: const Icon(Icons.rocket_launch_outlined),
                onPressed: _showActionsLauncher,
              ),
            ],
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _loadAll,
            ),
          ],
          bottom: TabBar(
            tabs: [
              const Tab(text: 'Пользователи'),
              Tab(text: 'Заявки (${_pending.length})'),
              const Tab(text: 'Контроль'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  // 1. Users Tab
                  canUsers
                      ? Builder(
                          builder: (_) {
                            final users = _filteredUsers();
                            return Column(
                              children: [
                                _buildTabToolbar(
                                  searchHint: 'Поиск по логину или устройству',
                                  query: _userQuery,
                                  onQueryChanged: (v) =>
                                      setState(() => _userQuery = v),
                                  filters: const [
                                    (id: 'all', label: 'Все'),
                                    (id: 'admins', label: 'Админы'),
                                    (id: 'users', label: 'Пользователи'),
                                    (id: 'bound', label: 'С устройством'),
                                    (id: 'blocked', label: 'Заблокированные'),
                                  ],
                                  activeFilter: _userFilter,
                                  onFilterChanged: (v) =>
                                      setState(() => _userFilter = v),
                                  sorts: const [
                                    (id: 'role', label: 'По роли'),
                                    (id: 'name', label: 'По логину (А-Я)'),
                                    (id: 'lastLogin', label: 'По последнему входу'),
                                  ],
                                  activeSort: _userSort,
                                  onSortChanged: (v) =>
                                      setState(() => _userSort = v),
                                ),
                                Expanded(
                                  child: users.isEmpty
                                      ? const Center(
                                          child: Text('Пользователи не найдены'),
                                        )
                                      : ListView.builder(
                                          padding: const EdgeInsets.fromLTRB(
                                              12, 8, 12, 92),
                                          itemCount: users.length,
                                          itemBuilder: (_, i) {
                                            final u = users[i];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                onTap: () => _openUserEditor(u),
                                leading: CircleAvatar(
                                  backgroundColor: u.isSuperAdmin
                                      ? Colors.amber.withValues(alpha: 0.2)
                                      : colors.primaryContainer,
                                  child: Icon(
                                    u.isSuperAdmin
                                        ? Icons.workspace_premium_outlined
                                        : u.isAdminOrAbove
                                            ? Icons.admin_panel_settings_outlined
                                            : Icons.person_outline,
                                    color: u.isSuperAdmin
                                        ? Colors.amber.shade700
                                        : colors.onPrimaryContainer,
                                  ),
                                ),
                                title: Row(
                                  children: [
                                    Text(
                                      u.login,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: u.isBlocked
                                            ? colors.errorContainer
                                            : colors.secondaryContainer,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        u.isBlocked
                                            ? 'Заблокирован'
                                            : u.role.displayName,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: u.isBlocked
                                              ? colors.onErrorContainer
                                              : colors.onSecondaryContainer,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                subtitle: Text(
                                  [
                                    u.primaryDeviceId.isNotEmpty
                                        ? (u.permissions.allowMultipleDevices ||
                                                u.isSuperAdmin
                                            ? '${u.primaryDeviceName} (∞)'
                                            : '${u.primaryDeviceName} (${u.devices.length}/${u.maxDevices})')
                                        : 'Устройство свободно (${u.permissions.allowMultipleDevices || u.isSuperAdmin ? "∞" : "${u.maxDevices} мест"})',
                                    if (u.permissions.allowMultipleDevices &&
                                        !u.isSuperAdmin)
                                      'Безлимит',
                                    if (u.expiresAtMillis > 0)
                                      (u.isExpired
                                          ? 'Подписка истекла'
                                          : 'До ${_formatDateOnly(u.expiresAtMillis)}'),
                                    _formatTime(u.lastLoginMillis),
                                  ].join(' • '),
                                ),
                                trailing: u.isSuperAdmin
                                    ? null
                                    : const Icon(Icons.tune_rounded),
                              ),
                            );
                                          },
                                        ),
                                ),
                              ],
                            );
                          },
                        )
                      : const Center(
                          child: Text('Нет доступа к управлению пользователями'),
                        ),

                  // 2. Pending Changes Tab
                  Builder(
                    builder: (_) {
                      final pending = _filteredPending();
                      return Column(
                        children: [
                          _buildTabToolbar(
                            searchHint: 'Поиск по авто или автору заявки',
                            query: _reqQuery,
                            onQueryChanged: (v) => setState(() => _reqQuery = v),
                            filters: const [
                              (id: 'all', label: 'Все'),
                              (id: 'add', label: 'Добавление'),
                              (id: 'edit', label: 'Редактирование'),
                            ],
                            activeFilter: _reqFilter,
                            onFilterChanged: (v) =>
                                setState(() => _reqFilter = v),
                            sorts: const [
                              (id: 'newest', label: 'Сначала новые'),
                              (id: 'oldest', label: 'Сначала старые'),
                              (id: 'author', label: 'По автору'),
                            ],
                            activeSort: _reqSort,
                            onSortChanged: (v) => setState(() => _reqSort = v),
                          ),
                          Expanded(
                            child: pending.isEmpty
                                ? Center(
                                    child: Text(
                                      _pending.isEmpty
                                          ? 'Новых заявок нет'
                                          : 'Ничего не найдено',
                                    ),
                                  )
                                : ListView.builder(
                                    padding: const EdgeInsets.all(12),
                                    itemCount: pending.length,
                                    itemBuilder: (_, i) {
                                      final req = pending[i];
                            CarModel? existing;
                            if (!req.isAdd) {
                              for (final m in widget.appState.allModels) {
                                if (m.docId == req.targetDocId) {
                                  existing = m;
                                  break;
                                }
                              }
                            }
                            final diffLines = _buildDiffLines(existing, req.car);

                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Chip(
                                          label: Text(
                                            req.isAdd
                                                ? 'Добавление'
                                                : 'Редактирование',
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'от ${req.proposedBy}',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                        ),
                                        Text(
                                          _formatTime(req.createdAtMillis),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      req.car.displayTitle,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (diffLines.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: colors.surfaceContainerHighest
                                              .withValues(alpha: 0.6),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          diffLines.take(5).join('\n'),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        OutlinedButton(
                                          onPressed: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    ModelDetailScreen(
                                                  appState: widget.appState,
                                                  car: req.car,
                                                  readOnlyPreview: true,
                                                ),
                                              ),
                                            );
                                          },
                                          child: const Text('Просмотр'),
                                        ),
                                        const Spacer(),
                                        TextButton(
                                          onPressed: () async {
                                            await widget.appState.authService
                                                .rejectPendingChange(
                                              change: req,
                                              adminLogin: actor?.login ?? '',
                                              existingCar: existing,
                                            );
                                            await _loadAll();
                                          },
                                          child: const Text('Отклонить'),
                                        ),
                                        const SizedBox(width: 6),
                                        FilledButton(
                                          onPressed: () async {
                                            await widget.appState.authService
                                                .approvePendingChange(
                                              change: req,
                                              adminLogin: actor?.login ?? '',
                                            );
                                            await widget.appState
                                                .syncNow(silent: true);
                                            await _loadAll();
                                          },
                                          child: const Text('Одобрить'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                                    },
                                  ),
                          ),
                        ],
                      );
                    },
                  ),

                  // 3. Audit Log Tab
                  Builder(
                    builder: (_) {
                      final logs = _filteredAudit();
                      return Column(
                        children: [
                          _buildTabToolbar(
                            searchHint: 'Поиск по действию, логину или объекту',
                            query: _auditQuery,
                            onQueryChanged: (v) =>
                                setState(() => _auditQuery = v),
                            filters: const [
                              (id: 'all', label: 'Все'),
                              (id: 'auth', label: 'Вход и аккаунты'),
                              (id: 'changes', label: 'База и заявки'),
                              (id: 'security', label: 'Права и защита'),
                            ],
                            activeFilter: _auditFilter,
                            onFilterChanged: (v) =>
                                setState(() => _auditFilter = v),
                            sorts: const [
                              (id: 'newest', label: 'Сначала новые'),
                              (id: 'oldest', label: 'Сначала старые'),
                              (id: 'actor', label: 'По автору'),
                            ],
                            activeSort: _auditSort,
                            onSortChanged: (v) =>
                                setState(() => _auditSort = v),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Показано событий: ${logs.length}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                if (_auditHasMore)
                                  Text(
                                    'Есть ещё записи',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(color: colors.primary),
                                  ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: logs.isEmpty
                                ? Center(
                                    child: Text(
                                      _auditLogs.isEmpty
                                          ? 'Событий пока нет'
                                          : 'События не найдены',
                                    ),
                                  )
                                : ListView.builder(
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      6,
                                      12,
                                      24,
                                    ),
                                    itemCount:
                                        logs.length + (_auditHasMore ? 1 : 0),
                                    itemBuilder: (_, i) {
                                      if (i == logs.length) {
                                        return Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 10,
                                          ),
                                          child: Center(
                                            child: OutlinedButton.icon(
                                              onPressed: _loadingMoreAudit
                                                  ? null
                                                  : _loadMoreAuditLogs,
                                              icon: _loadingMoreAudit
                                                  ? const SizedBox(
                                                      width: 16,
                                                      height: 16,
                                                      child:
                                                          CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                    )
                                                  : const Icon(
                                                      Icons.expand_more_rounded,
                                                    ),
                                              label: const Text(
                                                'Загрузить ещё 25',
                                              ),
                                            ),
                                          ),
                                        );
                                      }
                                      final log = logs[i];
                                      final act = normalizeText(log.action);
                                      final isDanger = act.contains('блок') ||
                                          act.contains('удал') ||
                                          act.contains('отклон') ||
                                          act.contains('анти-слив');
                                      final isAction = act.contains('action') ||
                                          act.contains('импорт');
                                      final iconData = isDanger
                                          ? Icons.warning_amber_rounded
                                          : isAction
                                              ? Icons.rocket_launch_outlined
                                              : Icons.history_rounded;
                                      final iconColor = isDanger
                                          ? colors.error
                                          : isAction
                                              ? colors.primary
                                              : colors.onSurfaceVariant;
                                      return Card(
                                        margin:
                                            const EdgeInsets.only(bottom: 6),
                                        child: ListTile(
                                          dense: true,
                                          leading: CircleAvatar(
                                            radius: 16,
                                            backgroundColor: iconColor
                                                .withValues(alpha: 0.14),
                                            child: Icon(
                                              iconData,
                                              size: 16,
                                              color: iconColor,
                                            ),
                                          ),
                                          title: Text(
                                            '${log.actorLogin}: ${log.action}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          subtitle: log.target.isNotEmpty
                                              ? Text(log.target)
                                              : null,
                                          trailing: Text(
                                            _formatTime(log.timestampMillis),
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
        floatingActionButton: canUsers
            ? FloatingActionButton.extended(
                heroTag: 'create_user_fab',
                onPressed: _showCreateUserDialog,
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Пользователь'),
              )
            : null,
      ),
    );
  }
}
