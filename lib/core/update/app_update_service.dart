import 'dart:convert';
import 'dart:io';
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
  });

  final String currentVersion;
  final String latestVersion;
  final bool hasUpdate;
  final String releaseTitle;
  final String releaseNotes;
  final String? downloadUrl;
  final String releasePageUrl;
}

abstract final class AppUpdateService {
  /// Compares semantic versions like `0.2.0` vs `v0.3.0` (returns > 0 if `a > b`).
  static int compareVersions(String a, String b) {
    List<int> parse(String raw) {
      final clean = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
      return clean
          .split('.')
          .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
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

  static Future<AppUpdateInfo> checkLatestRelease() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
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

      String? apkUrl;
      final assets = json['assets'];
      if (assets is List) {
        for (final item in assets) {
          if (item is Map<String, dynamic>) {
            final name = (item['name'] as String?) ?? '';
            final url = item['browser_download_url'] as String?;
            if (name.toLowerCase().endsWith('.apk') && url != null) {
              apkUrl = url;
              break;
            }
          }
        }
      }

      final hasUpdate = compareVersions(latestClean, AppEnv.appVersion) > 0;
      return AppUpdateInfo(
        currentVersion: AppEnv.appVersion,
        latestVersion: latestClean,
        hasUpdate: hasUpdate,
        releaseTitle: title,
        releaseNotes: notes,
        downloadUrl: apkUrl,
        releasePageUrl: htmlUrl,
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<bool> launchUpdateDownload(AppUpdateInfo info) async {
    final target = info.downloadUrl ?? info.releasePageUrl;
    final uri = Uri.parse(target);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
