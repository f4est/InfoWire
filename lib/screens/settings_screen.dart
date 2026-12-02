import 'package:flutter/material.dart';
import '../models/car_model.dart';
import '../services/app_update_service.dart';
import '../state/app_state.dart';

class SettingsScreen extends StatefulWidget {
  final AppState appState;

  const SettingsScreen({super.key, required this.appState});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _updateService = AppUpdateService();
  final _githubRepoCtrl = TextEditingController();
  final _cloudNameCtrl = TextEditingController();
  final _uploadPresetCtrl = TextEditingController();

  String _appVersion = '...';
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

  @override
  void dispose() {
    _githubRepoCtrl.dispose();
    _cloudNameCtrl.dispose();
    _uploadPresetCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    final version = await _updateService.getCurrentVersion();
    final repo = await widget.appState.cacheService.getGithubRepo();
    final cloud = await widget.appState.cacheService.getCloudinaryConfig();
    if (!mounted) return;
    setState(() {
      _appVersion = version;
      _githubRepoCtrl.text = repo;
      _cloudNameCtrl.text = cloud.cloudName;
      _uploadPresetCtrl.text = cloud.uploadPreset;
    });
    await _loadSyncLogs();
  }

  Future<void> _loadSyncLogs() async {
    setState(() => _loadingLogs = true);
    final logs = await widget.appState.syncService.fetchSyncLogs();
    if (!mounted) return;
    setState(() {
      _syncLogs = logs;
      _loadingLogs = false;
    });
  }

  Future<void> _saveSettings() async {
    await widget.appState.cacheService.setGithubRepo(_githubRepoCtrl.text);
    await widget.appState.cacheService.setCloudinaryConfig(
      cloudName: _cloudNameCtrl.text,
      uploadPreset: _uploadPresetCtrl.text,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Настройки сохранены')),
    );
  }

  Future<void> _checkAppUpdate() async {
    await widget.appState.cacheService.setGithubRepo(_githubRepoCtrl.text);
    setState(() {
      _checkingUpdate = true;
      _updateMessage = null;
      _releaseInfo = null;
    });
    try {
      final info = await _updateService.checkForUpdate(_githubRepoCtrl.text);
      if (!mounted) return;
      setState(() {
        _releaseInfo = info;
        _updateMessage = info.hasUpdate
            ? 'Доступна новая версия: ${info.latestVersion}'
            : 'Установлена актуальная версия (${info.currentVersion})';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _updateMessage = 'Ошибка проверки: $e');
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
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка обновления: $e')),
      );
    } finally {
      if (mounted) setState(() => _downloadingApk = false);
    }
  }

  String _formatMillis(int millis) {
    if (millis <= 0) return 'Ещё не выполнялась';
    final dt = DateTime.fromMillisecondsSinceEpoch(millis).toLocal();
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(dt.day)}.${pad(dt.month)}.${dt.year} ${pad(dt.hour)}:${pad(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        final state = widget.appState;

        return Scaffold(
          appBar: AppBar(title: const Text('Настройки и обновления')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Обновление приложения (APK)',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Текущая версия: $_appVersion'),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _githubRepoCtrl,
                        decoration: const InputDecoration(
                          labelText: 'GitHub репозиторий (owner/repo)',
                          hintText: 'username/InfoWire',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          FilledButton.icon(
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
                        ],
                      ),
                      if (_updateMessage != null) ...[
                        const SizedBox(height: 10),
                        Text(_updateMessage!),
                      ],
                      if (_releaseInfo?.hasUpdate == true) ...[
                        if (_releaseInfo!.releaseNotes.trim().isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            _releaseInfo!.releaseNotes,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                        const SizedBox(height: 10),
                        if (_downloadingApk)
                          LinearProgressIndicator(
                            value: _downloadProgress > 0 ? _downloadProgress : null,
                          )
                        else
                          ElevatedButton.icon(
                            onPressed: _downloadAndInstall,
                            icon: const Icon(Icons.download),
                            label: Text(
                              'Скачать и установить v${_releaseInfo!.latestVersion}',
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Синхронизация с Firestore',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Моделей в кэше: ${state.allModels.length}'),
                      Text('Последняя синхронизация: ${_formatMillis(state.lastSyncMillis)}'),
                      if (state.lastSyncError != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          state.lastSyncError!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: state.isSyncing
                                ? null
                                : () async {
                                    final count = await state.syncNow();
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          state.lastSyncError ??
                                              'Подтянуто изменений: $count',
                                        ),
                                      ),
                                    );
                                  },
                            icon: const Icon(Icons.sync),
                            label: const Text('Подтянуть изменения'),
                          ),
                          OutlinedButton(
                            onPressed: state.isSyncing
                                ? null
                                : () => state.syncNow(forceFull: true),
                            child: const Text('Полная синхронизация'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Фото (Cloudinary Free)',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      TextField(
                        controller: _cloudNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Cloudinary Cloud Name',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _uploadPresetCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Unsigned Upload Preset',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(
                          onPressed: _saveSettings,
                          child: const Text('Сохранить настройки'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Логи импорта (06:00 Алматы)',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: _loadingLogs ? null : _loadSyncLogs,
                  ),
                ],
              ),
              if (_loadingLogs)
                const Center(child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                ))
              else if (_syncLogs.isEmpty)
                const Card(
                  child: ListTile(
                    title: Text('Логов пока нет'),
                    subtitle: Text(
                      'Появятся после первого запуска импорта из Google Таблицы.',
                    ),
                  ),
                )
              else
                ..._syncLogs.map(
                  (log) => Card(
                    child: ListTile(
                      leading: Icon(
                        log.status == 'success'
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                        color: log.status == 'success' ? Colors.green : Colors.red,
                      ),
                      title: Text(
                        '${log.status.toUpperCase()} • Строк: ${log.totalRows}, обновлено: ${log.upsertedCount}',
                      ),
                      subtitle: Text(
                        log.error.isNotEmpty
                            ? '${log.timestampIso}\n${log.error}'
                            : '${log.timestampIso} (${log.durationMs} ms)',
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
