import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const String kGithubRepoOwner = 'celestial520';
const String kGithubRepoName = 'nga-material';
const String kGithubRepoUrl =
    'https://github.com/$kGithubRepoOwner/$kGithubRepoName';
const String kGithubLatestReleaseApi =
    'https://api.github.com/repos/$kGithubRepoOwner/$kGithubRepoName/releases/latest';
const String kGithubProbeRawUrl =
    'https://github.com/$kGithubRepoOwner/$kGithubRepoName/raw/main/pubspec.yaml';

enum DownloadMirror {
  direct('GitHub 官方直连', ''),
  ghProxyEdgeOneOrg(
    'EdgeOne 全球加速 (edgeone.gh-proxy.org)',
    'https://edgeone.gh-proxy.org/',
  ),
  ghProxyV6Org('IPv6 极速 (v6.gh-proxy.org)', 'https://v6.gh-proxy.org/'),
  ghProxyHkOrg('香港高速 (hk.gh-proxy.org)', 'https://hk.gh-proxy.org/'),
  ghProxyCdnOrg('CDN 加速 (cdn.gh-proxy.org)', 'https://cdn.gh-proxy.org/'),
  ghProxyOrg('gh-proxy 主站 (gh-proxy.org)', 'https://gh-proxy.org/'),
  tvvTw('台湾高速 (tvv.tw)', 'https://tvv.tw/'),
  ghProxyNet('公益加速 1 (ghproxy.net)', 'https://ghproxy.net/'),
  wgetLa('公益加速 2 (wget.la)', 'https://wget.la/'),
  ghProxyEdgeOne(
    'EdgeOne 备用 (edgeone.gh-proxy.com)',
    'https://edgeone.gh-proxy.com/',
  ),
  ghProxy('gh-proxy 备用 (gh-proxy.com)', 'https://gh-proxy.com/');

  const DownloadMirror(this.label, this.prefix);

  final String label;
  final String prefix;

  /// Parse a persisted [DownloadMirror] name, migrating deprecated routes
  /// smoothly and defaulting to [ghProxyEdgeOneOrg].
  static DownloadMirror fromName(String? name) {
    if (name == null || name.isEmpty) {
      return DownloadMirror.ghProxyEdgeOneOrg;
    }
    switch (name) {
      case 'ghFast':
        return DownloadMirror.ghProxyEdgeOneOrg;
      case 'ghFileGeeker':
        return DownloadMirror.ghProxyCdnOrg;
      case 'ghProxyHk':
        return DownloadMirror.ghProxyHkOrg;
    }
    for (final value in values) {
      if (value.name == name) return value;
    }
    return DownloadMirror.ghProxyEdgeOneOrg;
  }

  String resolveUrl(String rawUrl) {
    if (prefix.isEmpty || !rawUrl.startsWith('https://github.com/')) {
      return rawUrl;
    }
    return '$prefix$rawUrl';
  }
}

/// Result of probing a single [DownloadMirror] route against a real GitHub file.
class MirrorProbeResult {
  const MirrorProbeResult({
    required this.mirror,
    required this.available,
    this.latencyMs,
    this.error,
  });

  final DownloadMirror mirror;
  final bool available;
  final int? latencyMs;
  final String? error;
}

enum ApkInstallStatus { started, permissionRequired }

class ApkInstaller {
  static const _channel = MethodChannel('com.nga.material/installer');

  static Future<bool> canRequestPackageInstalls() async {
    final res = await _channel.invokeMethod<bool>('canRequestPackageInstalls');
    return res ?? true;
  }

  static Future<void> openUnknownSourcesSettings() async {
    await _channel.invokeMethod<void>('openUnknownSourcesSettings');
  }

  static Future<ApkInstallStatus> installApk(String path) async {
    final res = await _channel.invokeMethod<String>('installApk', {
      'path': path,
    });
    if (res == 'PERMISSION_REQUIRED') {
      return ApkInstallStatus.permissionRequired;
    }
    return ApkInstallStatus.started;
  }
}

class AppReleaseInfo {
  const AppReleaseInfo({
    required this.tagName,
    required this.name,
    required this.body,
    required this.htmlUrl,
    this.apkDownloadUrl,
    this.apkSize,
    this.publishedAt,
  });

  final String tagName;
  final String name;
  final String body;
  final String htmlUrl;
  final String? apkDownloadUrl;
  final int? apkSize;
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
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 15),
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
    int? apkSize;
    final assets = data['assets'];
    if (assets is List) {
      for (final asset in assets) {
        if (asset is Map) {
          final assetName = asset['name']?.toString().toLowerCase() ?? '';
          final dl = asset['browser_download_url']?.toString();
          if (dl != null && assetName.endsWith('.apk')) {
            apkUrl = dl;
            final rawSize = asset['size'];
            if (rawSize is int) apkSize = rawSize;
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
      apkSize: apkSize,
      publishedAt: publishedAt,
    );

    return UpdateCheckResult(
      hasUpdate: AppReleaseInfo.isNewerVersion(tagName, currentVersion),
      currentVersion: currentVersion,
      latestRelease: release,
    );
  }

  /// Probe a single [mirror] by downloading a tiny real GitHub payload
  /// (first 64 bytes of [probeApkUrl] if available, otherwise repo pubspec.yaml)
  /// and verifying content signature to rule out HTML error/interstitial pages.
  Future<MirrorProbeResult> probeMirror(
    DownloadMirror mirror, {
    String? probeApkUrl,
    Duration timeout = const Duration(seconds: 6),
    CancelToken? cancelToken,
  }) async {
    final useApk =
        probeApkUrl != null && probeApkUrl.startsWith('https://github.com/');
    final targetRaw = useApk ? probeApkUrl : kGithubProbeRawUrl;
    final url = mirror.resolveUrl(targetRaw);
    final sw = Stopwatch()..start();

    try {
      final response = await _dio.get<List<int>>(
        url,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.bytes,
          sendTimeout: timeout,
          receiveTimeout: timeout,
          followRedirects: true,
          validateStatus: (status) => status != null && status < 500,
          headers: {
            'Accept': '*/*',
            if (useApk) 'Range': 'bytes=0-63',
          },
        ),
      );
      sw.stop();

      final status = response.statusCode ?? 0;
      final bytes = response.data ?? const <int>[];
      if (status != 200 && status != 206) {
        return MirrorProbeResult(
          mirror: mirror,
          available: false,
          error: 'HTTP $status',
        );
      }

      final validPayload = useApk
          ? _looksLikeZipHeader(bytes)
          : _looksLikePubspec(bytes);
      if (!validPayload) {
        return MirrorProbeResult(
          mirror: mirror,
          available: false,
          error: '返回异常内容',
        );
      }

      return MirrorProbeResult(
        mirror: mirror,
        available: true,
        latencyMs: sw.elapsedMilliseconds <= 0 ? 1 : sw.elapsedMilliseconds,
      );
    } on DioException catch (e) {
      sw.stop();
      final msg = e.type == DioExceptionType.connectionTimeout ||
              e.type == DioExceptionType.receiveTimeout ||
              e.type == DioExceptionType.sendTimeout
          ? '超时'
          : (CancelToken.isCancel(e) ? '已取消' : '连接失败');
      return MirrorProbeResult(
        mirror: mirror,
        available: false,
        error: msg,
      );
    } catch (_) {
      sw.stop();
      return MirrorProbeResult(
        mirror: mirror,
        available: false,
        error: '检测失败',
      );
    }
  }

  /// Concurrently probe all [DownloadMirror.values] and report each result as
  /// soon as it completes via [onSingleResult].
  Future<Map<DownloadMirror, MirrorProbeResult>> probeAllMirrors({
    String? probeApkUrl,
    Duration timeout = const Duration(seconds: 6),
    CancelToken? cancelToken,
    void Function(MirrorProbeResult result)? onSingleResult,
  }) async {
    final results = <DownloadMirror, MirrorProbeResult>{};
    await Future.wait(
      DownloadMirror.values.map((mirror) async {
        final result = await probeMirror(
          mirror,
          probeApkUrl: probeApkUrl,
          timeout: timeout,
          cancelToken: cancelToken,
        );
        results[mirror] = result;
        onSingleResult?.call(result);
      }),
    );
    return results;
  }

  /// Return the available mirror with the lowest latency, or `null` if none.
  static DownloadMirror? pickFastestMirror(
    Map<DownloadMirror, MirrorProbeResult> results,
  ) {
    MirrorProbeResult? best;
    for (final result in results.values) {
      if (!result.available || result.latencyMs == null) continue;
      if (best == null || result.latencyMs! < best.latencyMs!) {
        best = result;
      }
    }
    return best?.mirror;
  }

  static bool _looksLikeZipHeader(List<int> bytes) {
    // APK files are ZIP archives starting with 'PK' (0x50, 0x4B).
    return bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B;
  }

  static bool _looksLikePubspec(List<int> bytes) {
    if (bytes.isEmpty) return false;
    final sample = bytes.length > 512 ? bytes.sublist(0, 512) : bytes;
    final text = utf8.decode(sample, allowMalformed: true);
    return text.contains('name:') && text.contains('nga_material');
  }

  Future<String> downloadApk({
    required String rawUrl,
    required String versionTag,
    required DownloadMirror mirror,
    required void Function(int received, int total) onProgress,
    int? expectedSizeBytes,
    CancelToken? cancelToken,
    Directory? tempDir,
  }) async {
    final dir = tempDir ?? await getTemporaryDirectory();

    final safeTag = versionTag.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final targetName = 'nga_material_update_$safeTag.apk';
    final targetPath = p.join(dir.path, targetName);
    final partPath = '$targetPath.part';

    final partFile = File(partPath);
    if (await partFile.exists()) {
      await partFile.delete();
    }

    final downloadUrl = mirror.resolveUrl(rawUrl);
    await _dio.download(
      downloadUrl,
      partPath,
      cancelToken: cancelToken,
      deleteOnError: true,
      onReceiveProgress: onProgress,
      options: Options(
        receiveTimeout: const Duration(minutes: 5),
        followRedirects: true,
        headers: {'Accept': '*/*'},
      ),
    );

    final completed = File(partPath);
    final actualSize = await completed.exists() ? await completed.length() : 0;
    if (actualSize < 1024) {
      if (await completed.exists()) await completed.delete();
      throw const FormatException('下载的安装包不完整');
    }
    if (expectedSizeBytes != null &&
        expectedSizeBytes > 0 &&
        actualSize != expectedSizeBytes) {
      await completed.delete();
      throw FormatException(
        '下载的安装包大小异常（预期 $expectedSizeBytes 字节，实际 $actualSize 字节）',
      );
    }

    final targetFile = File(targetPath);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await completed.rename(targetPath);
    await _cleanupOldUpdateApks(dir, keepName: targetName);
    return targetPath;
  }

  Future<void> _cleanupOldUpdateApks(Directory dir, {String? keepName}) async {
    try {
      await for (final entity in dir.list()) {
        if (entity is File) {
          final name = p.basename(entity.path);
          if (name == keepName) continue;
          if (name.startsWith('nga_material_update_') &&
              (name.endsWith('.apk') || name.endsWith('.part'))) {
            await entity.delete();
          }
        }
      }
    } catch (_) {}
  }
}
