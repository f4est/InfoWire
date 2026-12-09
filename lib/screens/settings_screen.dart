import 'package:flutter/material.dart';
import '../models/car_model.dart';
import '../services/app_update_service.dart';
import '../services/local_cache_service.dart';
import '../state/app_state.dart';
import 'admin_panel_screen.dart';

class SettingsScreen extends StatefulWidget {
  final AppState appState;

  const SettingsScreen({super.key, required this.appState});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _updateService = AppUpdateService();

  String _appVersion = '...';
  bool _nightAutoUpdate = true;
  bool _checkingUpdate = false;
  bool _downloadingApk = false;
  double _downloadProgress = 0;
  AppReleaseInfo? _releaseInfo;
  String? _updateMessage;

  List<SyncLogEntry> _syncLogs = [];
  bool _loadingLogs = false;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    final version = await _updateService.getCurrentVersion();
    final night = await widget.appState.cacheService.getNightAutoUpdate();
    if (!mounted) return;
    setState(() {
      _appVersion = version;
      _nightAutoUpdate = night;
    });
    await _loadSyncLogs();
  }

  Future<void> _loadSyncLogs() async {
    setState(() => _loadingLogs = true);
    final logs = await widget.appState.syncService.fetchSyncLogs(limit: 10);
    if (!mounted) return;
    setState(() {
      _syncLogs = logs.take(10).toList();
      _loadingLogs = false;
    });
  }

  Future<void> _checkAppUpdate() async {
    setState(() {
      _checkingUpdate = true;
      _updateMessage = null;
      _releaseInfo = null;
    });
    try {
      final info = await _updateService.checkForUpdate(
        LocalCacheService.defaultGithubRepo,
      );
      if (!mounted) return;
      setState(() {
        _releaseInfo = info;
        _updateMessage = info.hasUpdate
            ? 'Доступна новая версия: ${info.latestVersion}'
            : 'Установлена актуальная версия (${info.currentVersion})';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _updateMessage = 'Не удалось проверить обновления');
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _downloadAndInstall() async {
    final url = _releaseInfo?.apkDownloadUrl ?? '';
    if (url.isEmpty) return;

    setState(() {
      _downloadingApk = true;
      _downloadProgress = 0;
    });
    try {
      await _updateService.downloadAndInstallApk(
        apkUrl: url,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось скачать или открыть обновление')),
      );
    } finally {
      if (mounted) setState(() => _downloadingApk = false);
    }
  }

  String _formatMillis(int millis) {
    if (millis <= 0) return 'Ещё не выполнялась';
    final dt = DateTime.fromMillisecondsSinceEpoch(millis).toLocal();
    return _formatDateTime(dt);
  }

  String _formatIsoDate(String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return 'Дата неизвестна';
    return _formatDateTime(parsed.toLocal());
  }

  String _formatDateTime(DateTime dt) {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(dt.day)}.${pad(dt.month)}.${dt.year} ${pad(dt.hour)}:${pad(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final state = widget.appState;
        final user = state.currentUser;
        final perms = state.permissions;
        final isAdmin = user?.isAdminOrAbove ?? false;
        final canAdminPanel =
            isAdmin || perms.canManageUsers || perms.canApproveChanges;
        final canSync = isAdmin || perms.canSyncDatabase;
        final canLogs = isAdmin || perms.canViewImportLogs;

        return Scaffold(
          appBar: AppBar(title: const Text('Настройки')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (user != null) ...[
                Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor:
                          Theme.of(context).colorScheme.primaryContainer,
                      child: Icon(
                        user.isSuperAdmin
                            ? Icons.workspace_premium_outlined
                            : user.isAdminOrAbove
                                ? Icons.admin_panel_settings_outlined
                                : Icons.person_outline,
                      ),
                    ),
                    title: Text(
                      '${user.login} (${user.role.displayName})',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      user.deviceName.isNotEmpty
                          ? 'Устройство: ${user.deviceName}'
                          : 'Аккаунт привязан к этому устройству',
                    ),
                    trailing: TextButton(
                      onPressed: () => state.logout(),
                      child: const Text('Выйти'),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (canAdminPanel) ...[
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.shield_outlined),
                    title: const Text(
                      'Админ-панель и контроль',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Пользователи, гибкие права, заявки, аудит',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (state.pendingCount > 0)
                          Badge(label: Text('${state.pendingCount}')),
                        const SizedBox(width: 6),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AdminPanelScreen(appState: state),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 20),
              ],
              Text(
                'Оформление',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(Icons.light_mode_outlined, size: 18),
                          label: Text('Светлая'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(Icons.dark_mode_outlined, size: 18),
                          label: Text('Тёмная'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(Icons.brightness_auto_outlined, size: 18),
                          label: Text('Авто'),
                        ),
                      ],
                      selected: {state.themeMode},
                      onSelectionChanged: (selection) {
                        state.setThemeMode(selection.first);
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Обновление приложения',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Текущая версия: $_appVersion',
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 6),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text('Ночная автопроверка (23:00–06:00)'),
                        subtitle: const Text(
                          'Автоматически проверять и готовить обновление ночью',
                        ),
                        value: _nightAutoUpdate,
                        onChanged: (v) async {
                          setState(() => _nightAutoUpdate = v);
                          await widget.appState.cacheService.setNightAutoUpdate(v);
                        },
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                        onPressed: _checkingUpdate ? null : _checkAppUpdate,
                        icon: _checkingUpdate
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.system_update_alt),
                        label: const Text('Проверить обновление'),
                      ),
                      if (_updateMessage != null) ...[
                        const SizedBox(height: 10),
                        Text(_updateMessage!),
                      ],
                      if (_releaseInfo?.hasUpdate == true) ...[
                        const SizedBox(height: 10),
                        if (_downloadingApk)
                          LinearProgressIndicator(
                            value: _downloadProgress > 0 ? _downloadProgress : null,
                          )
                        else
                          FilledButton.icon(
                            onPressed: _downloadAndInstall,
                            icon: const Icon(Icons.download),
                            label: Text(
                              'Установить v${_releaseInfo!.latestVersion}',
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              if (canSync) ...[
                const SizedBox(height: 20),
                Text(
                  'Синхронизация базы',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Моделей в базе: ${state.allModels.length}'),
                        const SizedBox(height: 2),
                        Text('Последнее обновление: ${_formatMillis(state.lastSyncMillis)}'),
                        if (state.lastSyncError != null) ...[
                          const SizedBox(height: 6),
                          const Text(
                            'Нет подключения к серверу',
                            style: TextStyle(color: Colors.orange),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: state.isSyncing
                                  ? null
                                  : () async {
                                      final count = await state.syncNow();
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            state.lastSyncError != null
                                                ? 'Ошибка синхронизации'
                                                : 'Обновлено записей: $count',
                                          ),
                                        ),
                                      );
                                    },
                              icon: const Icon(Icons.sync),
                              label: const Text('Обновить базу'),
                            ),
                            OutlinedButton(
                              onPressed: state.isSyncing
                                  ? null
                                  : () => state.syncNow(forceFull: true),
                              child: const Text('Полная загрузка'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (canLogs) ...[
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'История импорта',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh),
                      onPressed: _loadingLogs ? null : _loadSyncLogs,
                    ),
                  ],
                ),
              if (_loadingLogs)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (_syncLogs.isEmpty)
                const Card(
                  child: ListTile(
                    title: Text('История пока пуста'),
                    subtitle: Text('Данные появятся после автоматического импорта.'),
                  ),
                )
              else
                ..._syncLogs.map((log) {
                  final ok = log.status == 'success';
                  return Card(
                    child: ListTile(
                      leading: Icon(
                        ok ? Icons.check_circle_outline : Icons.error_outline,
                        color: ok ? Colors.green : Colors.red,
                      ),
                      title: Text(
                        ok
                            ? 'Импорт выполнен • ${_formatIsoDate(log.timestampIso)}'
                            : 'Ошибка импорта • ${_formatIsoDate(log.timestampIso)}',
                      ),
                      subtitle: Text(
                        ok
                            ? [
                                'В таблице: ${log.totalRows}',
                                'Обновлено: ${log.upsertedCount}',
                                if (log.preservedManualCount > 0)
                                  'Ручных: ${log.preservedManualCount}',
                                if (log.totalRows >
                                    log.upsertedCount + log.preservedManualCount)
                                  'Дублей: ${log.totalRows - log.upsertedCount - log.preservedManualCount}',
                              ].join(' • ')
                            : 'Не удалось обновить данные',
                      ),
                    ),
                  );
                }),
              ],
            ],
          ),
        );
      },
    );
  }
}
