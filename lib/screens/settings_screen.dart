import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import '../models/car_model.dart';
import '../services/app_update_service.dart';
import '../services/local_cache_service.dart';
import '../state/app_state.dart';
import '../utils/contact_sheet.dart';
import 'admin_panel_screen.dart';
import 'my_requests_screen.dart';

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
    if (widget.appState.currentUser?.isAdminOrAbove ?? false) {
      await _loadSyncLogs();
    }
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

  Future<void> _clearImageCache() async {
    await DefaultCacheManager().emptyCache();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(widget.appState.tr('cache_cleared'))),
    );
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

  String _formatDate(int millis) {
    final dt = DateTime.fromMillisecondsSinceEpoch(millis).toLocal();
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(dt.day)}.${pad(dt.month)}.${dt.year}';
  }

  Future<void> _showChangePasswordDialog(AppState state) async {
    final user = state.currentUser;
    if (user == null) return;
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Сменить пароль'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: oldCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Текущий пароль',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: newCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Новый пароль (мин. 4 символа)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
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
                      setDlgState(() => saving = true);
                      try {
                        await state.authService.changeOwnPassword(
                          user: user,
                          currentPassword: oldCtrl.text,
                          newPassword: newCtrl.text,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Пароль успешно изменён')),
                        );
                      } catch (e) {
                        setDlgState(() => saving = false);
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
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    oldCtrl.dispose();
    newCtrl.dispose();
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
        // Import history is strictly admin-only
        final canLogs = isAdmin;
        final colors = Theme.of(context).colorScheme;
        final isDark = Theme.of(context).brightness == Brightness.dark;

        BoxDecoration cardBox() => BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : colors.outlineVariant.withValues(alpha: 0.3),
              ),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.035),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
            );

        return Scaffold(
          appBar: AppBar(title: Text(state.tr('settings_title'))),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (user != null) ...[
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        colors.primaryContainer.withValues(alpha: 0.85),
                        colors.surfaceContainerLow,
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: colors.primary.withValues(alpha: 0.2),
                    ),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    leading: CircleAvatar(
                      radius: 24,
                      backgroundColor: colors.primary,
                      child: Icon(
                        user.isSuperAdmin
                            ? Icons.workspace_premium_rounded
                            : user.isAdminOrAbove
                                ? Icons.admin_panel_settings_rounded
                                : Icons.person_rounded,
                        color: colors.onPrimary,
                      ),
                    ),
                    title: Text(
                      user.login,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                    subtitle: Text(
                      [
                        user.role.displayName,
                        if (user.isSuperAdmin)
                          'Без лимита устройств'
                        else if (user.deviceName.isNotEmpty)
                          user.deviceName,
                        if (!user.isSuperAdmin && user.expiresAtMillis > 0)
                          'До ${_formatDate(user.expiresAtMillis)}',
                        state.isOffline ? 'Оффлайн' : 'Онлайн',
                      ].join(' • '),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Сменить пароль',
                          icon: const Icon(Icons.key_outlined),
                          onPressed: () => _showChangePasswordDialog(state),
                        ),
                        TextButton(
                          onPressed: () => state.logout(),
                          child: Text(state.tr('logout')),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (!user.isSuperAdmin && user.expiresAtMillis > 0) ...[
                  Builder(
                    builder: (_) {
                      final remaining = DateTime.fromMillisecondsSinceEpoch(
                        user.expiresAtMillis,
                      ).difference(DateTime.now());
                      if (remaining.inHours > 72) {
                        return const SizedBox.shrink();
                      }
                      final days = remaining.inHours <= 24
                          ? 'сегодня'
                          : 'через ${(remaining.inHours / 24).ceil()} дн.';
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.amber.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: Colors.amber.shade800,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Подписка заканчивается $days (до ${_formatDate(user.expiresAtMillis)})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.tonal(
                              onPressed: () => showContactSupportSheet(
                                context,
                                loginName: user.login,
                                isRenewal: true,
                              ),
                              child: const Text('Продлить'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],

              if (user != null && !user.isSuperAdmin) ...[
                _ContributionDiscountCard(state: state),
                const SizedBox(height: 12),
                TariffsAndContactCard(
                  loginName: user.login,
                  isRenewal: true,
                  compact: true,
                ),
                const SizedBox(height: 16),
              ],

              if (canAdminPanel) ...[
                Container(
                  decoration: cardBox(),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: colors.primaryContainer,
                      child: Icon(Icons.shield_outlined, color: colors.primary),
                    ),
                    title: Text(
                      state.tr('admin_panel'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(state.tr('admin_panel_sub')),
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
                const SizedBox(height: 10),
              ],

              Container(
                decoration: cardBox(),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: colors.secondaryContainer,
                    child: Icon(
                      Icons.assignment_outlined,
                      color: colors.onSecondaryContainer,
                    ),
                  ),
                  title: Text(
                    state.tr('my_requests'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(state.tr('my_requests_sub')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => MyRequestsScreen(appState: state),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 22),
              _SectionHeader(
                icon: Icons.palette_outlined,
                title: state.tr('appearance'),
              ),
              const SizedBox(height: 8),
              Container(
                decoration: cardBox(),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ThemeMode>(
                        segments: [
                          ButtonSegment(
                            value: ThemeMode.light,
                            icon: const Icon(Icons.light_mode_outlined, size: 18),
                            label: Text(state.tr('theme_light')),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            icon: const Icon(Icons.dark_mode_outlined, size: 18),
                            label: Text(state.tr('theme_dark')),
                          ),
                          ButtonSegment(
                            value: ThemeMode.system,
                            icon: const Icon(Icons.brightness_auto_outlined, size: 18),
                            label: Text(state.tr('theme_auto')),
                          ),
                        ],
                        selected: {state.themeMode},
                        onSelectionChanged: (selection) {
                          state.setThemeMode(selection.first);
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      state.tr('language'),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'ru', label: Text('Русский')),
                          ButtonSegment(value: 'kk', label: Text('Қазақша')),
                          ButtonSegment(value: 'en', label: Text('English')),
                        ],
                        selected: {state.languageCode},
                        onSelectionChanged: (s) {
                          state.setLanguageCode(s.first);
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Режим списка (Каталог и Подбор)',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ListViewDensity>(
                        segments: const [
                          ButtonSegment(
                            value: ListViewDensity.compact,
                            label: Text('Компакт'),
                          ),
                          ButtonSegment(
                            value: ListViewDensity.standard,
                            label: Text('Обычный'),
                          ),
                          ButtonSegment(
                            value: ListViewDensity.large,
                            label: Text('Крупный'),
                          ),
                        ],
                        selected: {state.listDensity},
                        onSelectionChanged: (s) {
                          state.setListDensity(s.first);
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Фото в списке'),
                      subtitle: const Text('Скрыть для экономии трафика'),
                      value: state.showPhotosInList,
                      onChanged: state.setShowPhotosInList,
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Цветные капсулы проводов'),
                      subtitle: const Text('Показывать цвет и полосу провода'),
                      value: state.showWireColors,
                      onChanged: state.setShowWireColors,
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Скрывать пустые провода'),
                      subtitle: const Text('Не показывать «Не указано» в карточке'),
                      value: state.hideEmptyWires,
                      onChanged: state.setHideEmptyWires,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Размер шрифта',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                        Text(
                          '${(state.fontScale * 100).round()}%',
                          style:
                              Theme.of(context).textTheme.labelLarge?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ],
                    ),
                    Slider(
                      value: state.fontScale.clamp(0.85, 1.30),
                      min: 0.85,
                      max: 1.30,
                      divisions: 9,
                      label: '${(state.fontScale * 100).round()}%',
                      onChanged: state.setFontScale,
                    ),
                    if (isAdmin) ...[
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(state.tr('watermark_toggle')),
                        subtitle: Text(state.tr('watermark_toggle_sub')),
                        value: state.rawWatermarkEnabled,
                        onChanged: state.setWatermarkEnabled,
                      ),
                      const Divider(height: 16),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        leading: Icon(
                          Icons.percent_rounded,
                          color: colors.primary,
                        ),
                        title: const Text(
                          'Коэффициент скидки (K)',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'S = min(50, floor(P / K)) • сейчас K = ${state.discountPointsPerPercent.toStringAsFixed(state.discountPointsPerPercent == state.discountPointsPerPercent.roundToDouble() ? 0 : 2)} очк. за 1%',
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: () => _showEditDiscountKDialog(context, state),
                          child: const Text('Изменить'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 22),
              _SectionHeader(
                icon: Icons.system_update_outlined,
                title: state.tr('app_update'),
              ),
              const SizedBox(height: 8),
              Container(
                decoration: cardBox(),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${state.tr('current_version')}: $_appVersion',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      state.isScreenProtected
                          ? state.tr('security_status')
                          : 'Скриншоты разрешены для этого профиля',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: state.isScreenProtected
                                ? Colors.green
                                : colors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(state.tr('night_check')),
                      subtitle: Text(state.tr('night_check_sub')),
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
                      label: Text(state.tr('check_update')),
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

              if (canSync) ...[
                const SizedBox(height: 22),
                _SectionHeader(
                  icon: Icons.storage_outlined,
                  title: state.tr('sync_and_cache'),
                ),
                const SizedBox(height: 8),
                Container(
                  decoration: cardBox(),
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Авто: ${state.allModels.length} • Трекеры: ${state.trackerGuides.length} • Лого: ${state.brandLogos.length}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Последнее обновление: ${_formatMillis(state.lastSyncMillis)}',
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(state.tr('auto_sync_resume')),
                        subtitle: Text(state.tr('auto_sync_resume_sub')),
                        value: state.autoSyncOnResume,
                        onChanged: state.setAutoSyncOnResume,
                      ),
                      if (state.lastSyncError != null) ...[
                        const SizedBox(height: 4),
                        const Text(
                          'Нет подключения к серверу',
                          style: TextStyle(color: Colors.orange),
                        ),
                      ],
                      const SizedBox(height: 10),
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
                            label: Text(state.tr('update_db')),
                          ),
                          OutlinedButton(
                            onPressed: state.isSyncing
                                ? null
                                : () => state.syncNow(forceFull: true),
                            child: Text(state.tr('full_sync')),
                          ),
                          OutlinedButton.icon(
                            onPressed: _clearImageCache,
                            icon: const Icon(
                              Icons.cleaning_services_outlined,
                              size: 16,
                            ),
                            label: Text(state.tr('clear_image_cache')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              if (canLogs) ...[
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _SectionHeader(
                      icon: Icons.history_rounded,
                      title: state.tr('import_history'),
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
                  Container(
                    decoration: cardBox(),
                    child: const ListTile(
                      title: Text('История пока пуста'),
                      subtitle: Text('Данные появятся после автоматического импорта.'),
                    ),
                  )
                else
                  ..._syncLogs.map((log) {
                    final ok = log.status == 'success';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: cardBox(),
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

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;

  const _SectionHeader({required this.icon, required this.title});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 18, color: colors.primary),
        const SizedBox(width: 8),
        Text(
          title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
      ],
    );
  }
}

Future<void> _showEditDiscountKDialog(
  BuildContext context,
  AppState state,
) async {
  final ctrl = TextEditingController(
    text: state.discountPointsPerPercent.toString(),
  );
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Коэффициент скидки (K)'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Формула: S = min(50, floor(P / K)), где P — накопленные очки, K — очков за 1% скидки.',
            style: TextStyle(fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Значение K (например, 1.5 или 2)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [1.0, 1.5, 2.0, 2.5].map((preset) {
              return ActionChip(
                label: Text('K = $preset'),
                onPressed: () => ctrl.text = preset.toString(),
              );
            }).toList(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () async {
            final parsed = double.tryParse(ctrl.text.trim().replaceAll(',', '.'));
            if (parsed == null || parsed <= 0) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Введите число больше 0')),
              );
              return;
            }
            await state.setDiscountPointsPerPercent(parsed);
            if (ctx.mounted) Navigator.pop(ctx);
          },
          child: const Text('Сохранить'),
        ),
      ],
    ),
  );
  ctrl.dispose();
}

class _ContributionDiscountCard extends StatelessWidget {
  final AppState state;

  const _ContributionDiscountCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final items = state.myApprovedContributions;
    final points = state.myContributionPoints;
    final discount = state.myDiscountPercent;
    final k = state.discountPointsPerPercent;
    final kLabel = k == k.roundToDouble() ? k.toInt().toString() : k.toString();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.stars_rounded, size: 19, color: colors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Мои баллы и скидка',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 18),
                tooltip: 'Обновить баллы',
                visualDensity: VisualDensity.compact,
                onPressed: state.refreshMyContributions,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Скидка',
                        style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                      ),
                      Text(
                        '$discount%',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Очки (P)',
                        style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                      ),
                      Text(
                        '$points очк.',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Одобрено',
                        style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                      ),
                      Text(
                        '${items.length} авто',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Полная карточка = 3 очк. • Частичная = 2 очк. • Только CAN = 1 очк.\n'
            'Потолок скидки: 50% (сейчас K = $kLabel очк. за 1%, только одобренные модератором).',
            style: TextStyle(
              fontSize: 11.5,
              color: colors.onSurfaceVariant,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}
