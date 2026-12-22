import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class BackgroundDownloadState {
  final String status; // 'idle' | 'running' | 'completed' | 'failed'
  final double progress;
  final String path;

  const BackgroundDownloadState({
    required this.status,
    required this.progress,
    this.path = '',
  });
}

class AppReleaseInfo {
  final String currentVersion;
  final String latestVersion;
  final String releaseNotes;
  final String apkDownloadUrl;
  final bool hasUpdate;

  const AppReleaseInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseNotes,
    required this.apkDownloadUrl,
    required this.hasUpdate,
  });
}

class AppUpdateService {
  static const _updaterChannel = MethodChannel('com.infowire/updater');

  Future<String> getCurrentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return info.version;
  }

  /// Checks GitHub Releases for a newer APK release.
  /// Uses GitHub's web redirect first (no 60 req/hr IP rate limit),
  /// falling back to the REST API if needed.
  Future<AppReleaseInfo> checkForUpdate(String githubRepo) async {
    final repo = githubRepo.trim();
    if (repo.isEmpty || !repo.contains('/')) {
      throw Exception('Некорректный репозиторий обновлений');
    }

    final currentVersion = await getCurrentVersion();

    // 1. Primary: check 302 redirect on github.com/<repo>/releases/latest (no API rate limit)
    final redirectResult = await _checkViaWebRedirect(repo, currentVersion);
    if (redirectResult != null) {
      return redirectResult;
    }

    // 2. Fallback: GitHub REST API
    final uri = Uri.parse('https://api.github.com/repos/$repo/releases/latest');
    final res = await http.get(
      uri,
      headers: {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'InfoWire-Android-Updater',
      },
    ).timeout(const Duration(seconds: 15));

    if (res.statusCode != 200) {
      throw Exception('Сервер обновлений вернул ${res.statusCode}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final rawTag = (data['tag_name'] ?? '').toString();
    final latestVersion =
        rawTag.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
    final notes = (data['body'] ?? '').toString();

    String apkUrl = '';
    final assets = data['assets'];
    if (assets is List) {
      for (final asset in assets) {
        if (asset is Map &&
            (asset['name'] ?? '').toString().toLowerCase().endsWith('.apk')) {
          apkUrl = (asset['browser_download_url'] ?? '').toString();
          break;
        }
      }
    }

    final hasUpdate =
        apkUrl.isNotEmpty && _isNewerVersion(latestVersion, currentVersion);

    return AppReleaseInfo(
      currentVersion: currentVersion,
      latestVersion: latestVersion,
      releaseNotes: notes,
      apkDownloadUrl: apkUrl,
      hasUpdate: hasUpdate,
    );
  }

  Future<AppReleaseInfo?> _checkViaWebRedirect(
    String repo,
    String currentVersion,
  ) async {
    final ioClient = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await ioClient.headUrl(
        Uri.parse('https://github.com/$repo/releases/latest'),
      );
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader, 'InfoWire-Android-Updater');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      final location = resp.headers.value(HttpHeaders.locationHeader) ?? '';
      await resp.drain<void>();

      final match = RegExp(r'/releases/tag/([^/?#]+)').firstMatch(location);
      if (match == null) return null;

      final rawTag = Uri.decodeComponent(match.group(1)!);
      final latestVersion =
          rawTag.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
      final apkUrl =
          'https://github.com/$repo/releases/download/$rawTag/app-release.apk';
      final hasUpdate = _isNewerVersion(latestVersion, currentVersion);

      return AppReleaseInfo(
        currentVersion: currentVersion,
        latestVersion: latestVersion,
        releaseNotes: '',
        apkDownloadUrl: apkUrl,
        hasUpdate: hasUpdate,
      );
    } catch (_) {
      return null;
    } finally {
      ioClient.close(force: true);
    }
  }

  Future<BackgroundDownloadState> startBackgroundDownload(
    AppReleaseInfo info,
  ) async {
    if (!Platform.isAndroid || info.apkDownloadUrl.isEmpty) {
      return const BackgroundDownloadState(status: 'failed', progress: 0.0);
    }
    try {
      final raw = await _updaterChannel.invokeMapMethod<String, dynamic>(
        'enqueueUpdate',
        {'url': info.apkDownloadUrl, 'version': info.latestVersion},
      );
      return _parseBgState(raw);
    } catch (_) {
      return const BackgroundDownloadState(status: 'failed', progress: 0.0);
    }
  }

  Future<BackgroundDownloadState> getBackgroundDownloadStatus(
    String version,
  ) async {
    if (!Platform.isAndroid || version.isEmpty) {
      return const BackgroundDownloadState(status: 'idle', progress: 0.0);
    }
    try {
      final raw = await _updaterChannel.invokeMapMethod<String, dynamic>(
        'getUpdateStatus',
        {'version': version},
      );
      return _parseBgState(raw);
    } catch (_) {
      return const BackgroundDownloadState(status: 'idle', progress: 0.0);
    }
  }

  BackgroundDownloadState _parseBgState(Map<String, dynamic>? raw) {
    if (raw == null) {
      return const BackgroundDownloadState(status: 'idle', progress: 0.0);
    }
    final status = (raw['status'] ?? 'idle').toString();
    final prog = (raw['progress'] is num)
        ? (raw['progress'] as num).toDouble().clamp(0.0, 1.0)
        : 0.0;
    final path = (raw['path'] ?? '').toString();
    return BackgroundDownloadState(status: status, progress: prog, path: path);
  }

  Future<void> installApkFile(String path) async {
    final result = await OpenFilex.open(
      path,
      type: 'application/vnd.android.package-archive',
    );
    if (result.type != ResultType.done) {
      throw Exception('Не удалось открыть установщик: ${result.message}');
    }
  }

  Future<bool> _isValidApkFile(File file) async {
    try {
      if (!await file.exists()) return false;
      final len = await file.length();
      if (len < 1000000) return false;
      final raf = await file.open();
      try {
        final header = await raf.read(4);
        return header.length == 4 &&
            header[0] == 0x50 &&
            header[1] == 0x4B &&
            header[2] == 0x03 &&
            header[3] == 0x04;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// Fallback HTTP downloader with Range resume support & versioned cache.
  Future<void> downloadAndInstallApk({
    required String apkUrl,
    String version = 'latest',
    required void Function(double progress) onProgress,
  }) async {
    final cleanVer = version.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final dir = await getTemporaryDirectory();
    final finalFile = File('${dir.path}/infowire_v$cleanVer.apk');
    final partFile = File('${dir.path}/infowire_v$cleanVer.apk.part');

    if (cleanVer == 'latest') {
      if (await finalFile.exists()) await finalFile.delete();
      if (await partFile.exists()) await partFile.delete();
    } else if (await _isValidApkFile(finalFile)) {
      onProgress(1.0);
      await installApkFile(finalFile.path);
      return;
    } else if (await finalFile.exists()) {
      await finalFile.delete();
    }

    final existingBytes = await partFile.exists() ? await partFile.length() : 0;

    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(apkUrl))
        ..headers['User-Agent'] = 'InfoWire-Android-Updater';
      if (existingBytes > 0) {
        request.headers['Range'] = 'bytes=$existingBytes-';
      }
      final response = await client.send(request);
      if (response.statusCode != 200 && response.statusCode != 206) {
        if (response.statusCode == 416 && await partFile.exists()) {
          await partFile.delete();
        }
        throw Exception('Не удалось скачать APK (${response.statusCode})');
      }

      final isResumed = response.statusCode == 206;
      final contentLen = response.contentLength ?? 0;
      final totalBytes = isResumed ? existingBytes + contentLen : contentLen;
      final sink = partFile.openWrite(
        mode: isResumed ? FileMode.append : FileMode.write,
      );

      int received = isResumed ? existingBytes : 0;
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (totalBytes > 0) {
          onProgress((received / totalBytes).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
      await sink.close();

      if ((totalBytes > 0 && received != totalBytes) ||
          !await _isValidApkFile(partFile)) {
        if (await partFile.exists()) await partFile.delete();
        throw Exception('Загруженный APK повреждён, попробуйте ещё раз');
      }

      if (await finalFile.exists()) await finalFile.delete();
      await partFile.rename(finalFile.path);
      await installApkFile(finalFile.path);
    } finally {
      client.close();
    }
  }

  bool _isNewerVersion(String latest, String current) {
    final lParts = _parseSemver(latest);
    final cParts = _parseSemver(current);
    for (int i = 0; i < 3; i++) {
      if (lParts[i] > cParts[i]) return true;
      if (lParts[i] < cParts[i]) return false;
    }
    return false;
  }

  List<int> _parseSemver(String v) {
    final clean = v.split('+').first.split('-').first;
    final parts = clean.split('.');
    return List.generate(
      3,
      (i) => i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
    );
  }
}
