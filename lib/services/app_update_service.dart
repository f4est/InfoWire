import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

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
  Future<String> getCurrentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return info.version;
  }

  /// Checks GitHub Releases API (`owner/repo`) for a newer APK release.
  Future<AppReleaseInfo> checkForUpdate(String githubRepo) async {
    final repo = githubRepo.trim();
    if (repo.isEmpty || !repo.contains('/')) {
      throw Exception(
        'Укажите репозиторий GitHub в формате owner/repo в Настройках.',
      );
    }

    final currentVersion = await getCurrentVersion();
    final uri = Uri.parse('https://api.github.com/repos/$repo/releases/latest');
    final res = await http.get(
      uri,
      headers: {'Accept': 'application/vnd.github+json'},
    ).timeout(const Duration(seconds: 15));

    if (res.statusCode == 404) {
      throw Exception('Релизы в репозитории $repo не найдены.');
    }
    if (res.statusCode != 200) {
      throw Exception('GitHub API вернул ${res.statusCode}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final rawTag = (data['tag_name'] ?? '').toString();
    final latestVersion = rawTag.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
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

  /// Downloads APK and opens Android's package installer.
  Future<void> downloadAndInstallApk({
    required String apkUrl,
    required void Function(double progress) onProgress,
  }) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(apkUrl));
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw Exception('Не удалось скачать APK (${response.statusCode})');
      }

      final totalBytes = response.contentLength ?? 0;
      final dir = await getTemporaryDirectory();
      final apkFile = File('${dir.path}/infowire_update.apk');
      final sink = apkFile.openWrite();

      int received = 0;
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (totalBytes > 0) {
          onProgress((received / totalBytes).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
      await sink.close();

      final result = await OpenFilex.open(
        apkFile.path,
        type: 'application/vnd.android.package-archive',
      );
      if (result.type != ResultType.done) {
        throw Exception('Не удалось открыть установщик: ${result.message}');
      }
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
