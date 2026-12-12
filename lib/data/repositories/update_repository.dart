import 'package:dio/dio.dart';

const String kGithubRepoOwner = 'celestial520';
const String kGithubRepoName = 'nga-material';
const String kGithubRepoUrl = 'https://github.com/$kGithubRepoOwner/$kGithubRepoName';
const String kGithubLatestReleaseApi =
    'https://api.github.com/repos/$kGithubRepoOwner/$kGithubRepoName/releases/latest';

class AppReleaseInfo {
  const AppReleaseInfo({
    required this.tagName,
    required this.name,
    required this.body,
    required this.htmlUrl,
    this.apkDownloadUrl,
    this.publishedAt,
  });

  final String tagName;
  final String name;
  final String body;
  final String htmlUrl;
  final String? apkDownloadUrl;
  final String? publishedAt;

  String get normalizedVersion => normalizeVersionTag(tagName);

  static String normalizeVersionTag(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1);
    }
    final plus = v.indexOf('+');
    if (plus >= 0) v = v.substring(0, plus);
    return v;
  }

  /// Compare semantic versions (e.g. `1.0.1` > `1.0.0`).
  static bool isNewerVersion(String remoteTag, String currentVersion) {
    final remoteParts = _parseParts(normalizeVersionTag(remoteTag));
    final localParts = _parseParts(normalizeVersionTag(currentVersion));
    final maxLen = remoteParts.length > localParts.length
        ? remoteParts.length
        : localParts.length;
    for (var i = 0; i < maxLen; i++) {
      final r = i < remoteParts.length ? remoteParts[i] : 0;
      final l = i < localParts.length ? localParts[i] : 0;
      if (r > l) return true;
      if (r < l) return false;
    }
    return false;
  }

  static List<int> _parseParts(String version) {
    return version
        .split('.')
        .map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
  }
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.hasUpdate,
    required this.currentVersion,
    required this.latestRelease,
  });

  final bool hasUpdate;
  final String currentVersion;
  final AppReleaseInfo latestRelease;
}

class UpdateRepository {
  UpdateRepository({Dio? dio})
      : _dio =
            dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 10),
                headers: {'Accept': 'application/vnd.github+json'},
              ),
            );

  final Dio _dio;

  Future<UpdateCheckResult> checkForUpdate(String currentVersion) async {
    final response = await _dio.get<Map<String, dynamic>>(
      kGithubLatestReleaseApi,
    );
    final data = response.data;
    if (data == null) {
      throw const FormatException('未能获取 GitHub Release 信息');
    }

    final tagName = data['tag_name']?.toString() ?? '';
    final name = data['name']?.toString() ?? tagName;
    final body = data['body']?.toString() ?? '';
    final htmlUrl = data['html_url']?.toString() ?? kGithubRepoUrl;
    final publishedAt = data['published_at']?.toString();

    String? apkUrl;
    final assets = data['assets'];
    if (assets is List) {
      for (final asset in assets) {
        if (asset is Map) {
          final assetName = asset['name']?.toString().toLowerCase() ?? '';
          final dl = asset['browser_download_url']?.toString();
          if (dl != null && assetName.endsWith('.apk')) {
            apkUrl = dl;
            break;
          }
        }
      }
    }

    final release = AppReleaseInfo(
      tagName: tagName,
      name: name,
      body: body,
      htmlUrl: htmlUrl,
      apkDownloadUrl: apkUrl,
      publishedAt: publishedAt,
    );

    return UpdateCheckResult(
      hasUpdate: AppReleaseInfo.isNewerVersion(tagName, currentVersion),
      currentVersion: currentVersion,
      latestRelease: release,
    );
  }
}
