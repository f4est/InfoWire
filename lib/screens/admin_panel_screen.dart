import 'package:flutter/material.dart';
import '../models/app_user.dart';
import '../models/car_model.dart';
import '../models/pending_change.dart';
import '../state/app_state.dart';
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
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      final auth = widget.appState.authService;
      final results = await Future.wait([
        auth.fetchAllUsers(),
        auth.fetchPendingChanges(),
        auth.fetchAuditLogs(limit: 25),
      ]);
      if (!mounted) return;
      setState(() {
        _users = results[0] as List<AppUser>;
        _pending = results[1] as List<PendingChange>;
        _auditLogs = results[2] as List<AuditLogEntry>;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showCreateUserDialog() async {
    final current = widget.appState.currentUser;
    if (current == null) return;

    final loginCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    UserRole selectedRole = UserRole.user;
    UserPermissions perms = UserPermissions.userDefaults;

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
                  decoration: const InputDecoration(
                    labelText: 'Пароль * (мин. 4 символа)',
                    border: OutlineInputBorder(),
                    isDense: true,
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
    loginCtrl.dispose();
    passCtrl.dispose();

    if (created == true) {
      await _loadAll();
    }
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
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Заблокировать аккаунт'),
                      value: isBlocked,
                      onChanged: (v) => setSheetState(() => isBlocked = v),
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
                        activeDeviceId: target.activeDeviceId,
                        deviceName: target.deviceName,
                        lastLoginMillis: target.lastLoginMillis,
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
                      ? ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 92),
                          itemCount: _users.length,
                          itemBuilder: (_, i) {
                            final u = _users[i];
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
                                    u.activeDeviceId.isNotEmpty
                                        ? u.deviceName
                                        : 'Устройство свободно',
                                    _formatTime(u.lastLoginMillis),
                                  ].join(' • '),
                                ),
                                trailing: u.isSuperAdmin
                                    ? null
                                    : const Icon(Icons.tune_rounded),
                              ),
                            );
                          },
                        )
                      : const Center(
                          child: Text('Нет доступа к управлению пользователями'),
                        ),

                  // 2. Pending Changes Tab
                  _pending.isEmpty
                      ? const Center(child: Text('Новых заявок нет'))
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: _pending.length,
                          itemBuilder: (_, i) {
                            final req = _pending[i];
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

                  // 3. Audit Log Tab
                  _auditLogs.isEmpty
                      ? const Center(child: Text('Событий пока нет'))
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: _auditLogs.length,
                          itemBuilder: (_, i) {
                            final log = _auditLogs[i];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                dense: true,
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
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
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
