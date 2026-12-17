import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/app_env.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.hasUpdate,
    required this.releaseTitle,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.releasePageUrl,
    this.apkSizeBytes,
  });

  final String currentVersion;
  final String latestVersion;
  final bool hasUpdate;
  final String releaseTitle;
  final String releaseNotes;
  final String? downloadUrl;
  final String releasePageUrl;
  final int? apkSizeBytes;
}

enum ApkInstallResult { launched, needPermission }

abstract final class AppUpdateService {
  static const MethodChannel _channel =
      MethodChannel('com.zaynaku.app.zaynaku/app_updater');

  /// Compares semantic versions like `0.2.0` vs `v0.3.0` (returns > 0 if `a > b`).
  static int compareVersions(String a, String b) {
    List<int> parse(String raw) {
      final clean =
          raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
      return clean
          .split('.')
          .map(
            (part) =>
                int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0,
          )
          .toList();
    }

    final pa = parse(a);
    final pb = parse(b);
    final maxLen = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < maxLen; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  static String formatBytesMb(int bytes) {
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  static Future<Directory> _updatesDir() async {
    final cacheRoot = await getTemporaryDirectory();
    return Directory(p.join(cacheRoot.path, 'updates'));
  }

  /// Removes all cached `.apk` and partial `.part` installers so storage stays clean.
  static Future<void> cleanupCachedInstallers() async {
    try {
      final dir = await _updatesDir();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// Queries device CPU ABIs (e.g. `['arm64-v8a', 'armeabi-v7a']`) from Android.
  static Future<List<String>> getDeviceSupportedAbis() async {
    try {
      final abis = await _channel.invokeListMethod<String>('getSupportedAbis');
      return abis ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// Selects the smallest matching APK asset for the device's ABI, falling back
  /// to universal or the first available `.apk` asset.
  static ({String? url, int? sizeBytes}) selectBestApkAsset(
    List<dynamic> assets,
    List<String> supportedAbis,
  ) {
    final apkEntries = <({String name, String url, int? size})>[];
    for (final item in assets) {
      if (item is Map) {
        final name = (item['name'] as String?) ?? '';
        final url = item['browser_download_url'] as String?;
        final size = (item['size'] as num?)?.toInt();
        if (name.toLowerCase().endsWith('.apk') && url != null && url.isNotEmpty) {
          apkEntries.add((name: name, url: url, size: size));
        }
      }
    }
    if (apkEntries.isEmpty) return (url: null, sizeBytes: null);

    // 1. Prefer exact ABI match in device preference order.
    for (final abi in supportedAbis) {
      final needle = abi.toLowerCase();
      for (final entry in apkEntries) {
        if (entry.name.toLowerCase().contains(needle)) {
          return (url: entry.url, sizeBytes: entry.size);
        }
      }
    }

    // 2. Fallback to universal APK if published alongside split APKs.
    for (final entry in apkEntries) {
      if (entry.name.toLowerCase().contains('universal')) {
        return (url: entry.url, sizeBytes: entry.size);
      }
    }

    // 3. Fallback to first APK asset.
    final first = apkEntries.first;
    return (url: first.url, sizeBytes: first.size);
  }

  static Future<AppUpdateInfo> checkLatestRelease() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse(
        'https://api.github.com/repos/${AppEnv.githubRepo}/releases/latest',
      );
      final req = await client.getUrl(uri);
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'Zaynaku-App/${AppEnv.appVersion}');

      final res = await req.close().timeout(const Duration(seconds: 12));
      final body = await res.transform(utf8.decoder).join();

      if (res.statusCode == 404) {
        return const AppUpdateInfo(
          currentVersion: AppEnv.appVersion,
          latestVersion: AppEnv.appVersion,
          hasUpdate: false,
          releaseTitle: 'Zaynaku v${AppEnv.appVersion}',
          releaseNotes: 'Belum ada rilis publik yang diterbitkan.',
          downloadUrl: null,
          releasePageUrl: 'https://github.com/${AppEnv.githubRepo}/releases',
        );
      }

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('HTTP ${res.statusCode}');
      }

      final json = jsonDecode(body) as Map<String, dynamic>;
      final tagName = (json['tag_name'] as String?) ?? AppEnv.appVersion;
      final latestClean = tagName.replaceFirst(RegExp(r'^[vV]'), '');
      final title = (json['name'] as String?) ?? tagName;
      final notes = (json['body'] as String?) ?? '';
      final htmlUrl = (json['html_url'] as String?) ??
          'https://github.com/${AppEnv.githubRepo}/releases';

      final assets = json['assets'];
      final abis = await getDeviceSupportedAbis();
      final selected = assets is List
          ? selectBestApkAsset(assets, abis)
          : (url: null, sizeBytes: null);

      final hasUpdate = compareVersions(latestClean, AppEnv.appVersion) > 0;
      return AppUpdateInfo(
        currentVersion: AppEnv.appVersion,
        latestVersion: latestClean,
        hasUpdate: hasUpdate,
        releaseTitle: title,
        releaseNotes: notes,
        downloadUrl: selected.url,
        releasePageUrl: htmlUrl,
        apkSizeBytes: selected.sizeBytes,
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads the APK directly inside Zaynaku with streaming disk I/O backpressure
  /// and throttled progress callbacks to prevent memory/UI overload.
  static Future<String> downloadApkWithProgress({
    required String url,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    bool Function()? isCancelled,
    Directory? targetDirectory,
  }) async {
    if (targetDirectory == null) {
      await cleanupCachedInstallers();
    }
    final dir = targetDirectory ?? await _updatesDir();
    await dir.create(recursive: true);

    final partPath = p.join(dir.path, 'zaynaku-update.apk.part');
    final finalPath = p.join(dir.path, 'zaynaku-update.apk');
    final partFile = File(partPath);
    RandomAccessFile? raf;

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..autoUncompress = false;
    var completed = false;
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.followRedirects = true;
      req.maxRedirects = 8;
      req.headers.set('User-Agent', 'Zaynaku-App/${AppEnv.appVersion}');
      final res = await req.close().timeout(const Duration(seconds: 30));

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('Gagal unduh APK (HTTP ${res.statusCode})');
      }

      raf = await partFile.open(mode: FileMode.write);
      final totalBytes = res.contentLength > 0 ? res.contentLength : 0;
      var receivedBytes = 0;
      var lastProgressAt = DateTime.fromMillisecondsSinceEpoch(0);
      var lastPercent = -1;

      await for (final chunk in res) {
        if (isCancelled != null && isCancelled()) {
          throw StateError('CANCELLED');
        }
        await raf.writeFrom(chunk);
        receivedBytes += chunk.length;

        final now = DateTime.now();
        final currentPercent =
            totalBytes > 0 ? ((receivedBytes * 100) ~/ totalBytes) : -1;
        final elapsedMs = now.difference(lastProgressAt).inMilliseconds;
        final isFinished = totalBytes > 0 && receivedBytes >= totalBytes;

        if (isFinished || elapsedMs >= 200 || currentPercent > lastPercent) {
          lastProgressAt = now;
          lastPercent = currentPercent;
          onProgress(receivedBytes, totalBytes);
        }
      }

      onProgress(receivedBytes, totalBytes);
      await raf.flush();
      await raf.close();
      raf = null;

      final targetFile = File(finalPath);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await partFile.rename(finalPath);
      completed = true;
      return finalPath;
    } finally {
      if (raf != null) {
        try {
          await raf.close();
        } catch (_) {}
      }
      if (!completed) {
        if (targetDirectory == null) {
          await cleanupCachedInstallers();
        } else {
          try {
            if (await partFile.exists()) await partFile.delete();
          } catch (_) {}
        }
      }
      client.close(force: true);
    }
  }

  static Future<ApkInstallResult> installApk(String apkPath) async {
    final res = await _channel.invokeMethod<String>(
      'installApk',
      {'path': apkPath},
    );
    if (res == 'NEED_PERMISSION') {
      return ApkInstallResult.needPermission;
    }
    return ApkInstallResult.launched;
  }

  static Future<bool> launchFallbackUrl(AppUpdateInfo info) async {
    final target = info.downloadUrl ?? info.releasePageUrl;
    return launchUrl(Uri.parse(target), mode: LaunchMode.externalApplication);
  }
}
