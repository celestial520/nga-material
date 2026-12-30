import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WebDAV 云端备份配置（参考 PiliPlus WebDAV 方案，支持坚果云 / Alist / OpenList / NAS）。
///
/// 仅保存在本机 SharedPreferences，不写入导出的备份 JSON，避免凭证递归泄露。
class WebDavConfig {
  const WebDavConfig({
    this.url = '',
    this.username = '',
    this.password = '',
    this.remoteDir = 'NGA-Material',
    this.fileName = 'nga_material_backup.json',
  });

  static const String _kPrefKey = 'webdav_config_v1';

  final String url;
  final String username;
  final String password;
  final String remoteDir;
  final String fileName;

  bool get isConfigured => url.trim().isNotEmpty;

  WebDavConfig copyWith({
    String? url,
    String? username,
    String? password,
    String? remoteDir,
    String? fileName,
  }) {
    return WebDavConfig(
      url: url ?? this.url,
      username: username ?? this.username,
      password: password ?? this.password,
      remoteDir: remoteDir ?? this.remoteDir,
      fileName: fileName ?? this.fileName,
    );
  }

  Map<String, dynamic> toJson() => {
    'url': url.trim(),
    'username': username.trim(),
    'password': password,
    'remoteDir': remoteDir.trim(),
    'fileName': fileName.trim(),
  };

  factory WebDavConfig.fromJson(Map<String, dynamic> map) {
    final dir = (map['remoteDir'] ?? 'NGA-Material').toString().trim();
    final file = (map['fileName'] ?? 'nga_material_backup.json')
        .toString()
        .trim();
    return WebDavConfig(
      url: (map['url'] ?? '').toString().trim(),
      username: (map['username'] ?? '').toString().trim(),
      password: (map['password'] ?? '').toString(),
      remoteDir: dir.isEmpty ? 'NGA-Material' : dir,
      fileName: file.isEmpty ? 'nga_material_backup.json' : file,
    );
  }

  static WebDavConfig load(SharedPreferences prefs) {
    final raw = prefs.getString(_kPrefKey);
    if (raw == null || raw.trim().isEmpty) return const WebDavConfig();
    try {
      final decoded = json.decode(raw);
      if (decoded is Map) {
        return WebDavConfig.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return const WebDavConfig();
  }

  Future<void> save(SharedPreferences prefs) async {
    await prefs.setString(_kPrefKey, json.encode(toJson()));
  }

  /// 规范化 WebDAV 根地址（去掉末尾多余斜杠）。
  String normalizedBaseUrl() {
    var trimmed = url.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.isNotEmpty &&
        !trimmed.startsWith('http://') &&
        !trimmed.startsWith('https://')) {
      trimmed = 'https://$trimmed';
    }
    return trimmed;
  }

  /// 返回要逐级确保创建的远端目录路径段（空列表表示直接存放在根目录）。
  List<String> dirSegments() {
    return remoteDir
        .trim()
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// 返回远端备份文件的完整 URL。
  String buildBackupFileUrl() {
    final base = normalizedBaseUrl();
    final segments = dirSegments();
    final cleanFile = fileName.trim().isEmpty
        ? 'nga_material_backup.json'
        : fileName.trim();
    final pathParts = [
      ...segments.map(Uri.encodeComponent),
      Uri.encodeComponent(cleanFile),
    ];
    return '$base/${pathParts.join('/')}';
  }
}

/// 轻量纯 Dio 实现的 WebDAV 客户端（零额外第三方依赖）。
class WebDavService {
  WebDavService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
              sendTimeout: const Duration(seconds: 30),
              followRedirects: true,
              maxRedirects: 5,
            ),
          );

  final Dio _dio;

  Map<String, String> _authHeaders(WebDavConfig config) {
    final headers = <String, String>{};
    if (config.username.trim().isNotEmpty || config.password.isNotEmpty) {
      final token = base64Encode(
        utf8.encode('${config.username.trim()}:${config.password}'),
      );
      headers['Authorization'] = 'Basic $token';
    }
    return headers;
  }

  void _validateConfig(WebDavConfig config) {
    final base = config.normalizedBaseUrl();
    if (base.isEmpty) {
      throw const FormatException('请先填写 WebDAV 服务器地址');
    }
    final uri = Uri.tryParse(base);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const FormatException('WebDAV 服务器地址格式无效');
    }
  }

  /// 测试 WebDAV 连通性与账号认证。
  Future<void> testConnection(WebDavConfig config) async {
    _validateConfig(config);
    final base = '${config.normalizedBaseUrl()}/';
    final headers = {
      ..._authHeaders(config),
      'Depth': '0',
    };
    final resp = await _dio.request<dynamic>(
      base,
      options: Options(
        method: 'PROPFIND',
        headers: headers,
        validateStatus: (code) => code != null && code < 500,
      ),
    );
    final status = resp.statusCode ?? 0;
    if (status == 200 || status == 204 || status == 207) {
      return;
    }
    if (status == 401 || status == 403) {
      throw Exception('WebDAV 认证失败（HTTP $status），请检查用户名或应用密码');
    }
    if (status == 404) {
      throw Exception('WebDAV 路径不存在（HTTP 404），请检查服务器地址');
    }
    // 少数服务不支持根目录 PROPFIND，尝试 OPTIONS 兜底
    if (status == 405) {
      final optResp = await _dio.request<dynamic>(
        base,
        options: Options(
          method: 'OPTIONS',
          headers: _authHeaders(config),
          validateStatus: (code) => code != null && code < 500,
        ),
      );
      final optStatus = optResp.statusCode ?? 0;
      if (optStatus >= 200 && optStatus < 300) return;
    }
    throw Exception('WebDAV 连接失败（HTTP $status）');
  }

  /// 逐级确保远端目录存在（已存在时服务端返回 405/301/409 均正常跳过）。
  Future<void> _ensureRemoteDirs(WebDavConfig config) async {
    final segments = config.dirSegments();
    if (segments.isEmpty) return;
    var current = config.normalizedBaseUrl();
    for (final seg in segments) {
      current = '$current/${Uri.encodeComponent(seg)}';
      final resp = await _dio.request<dynamic>(
        '$current/',
        options: Options(
          method: 'MKCOL',
          headers: _authHeaders(config),
          validateStatus: (code) => code != null && code < 500,
        ),
      );
      final status = resp.statusCode ?? 0;
      if (status == 401 || status == 403) {
        throw Exception('WebDAV 创建目录无权限（HTTP $status），请检查账号密码');
      }
    }
  }

  /// 上传完整备份 JSON 到 WebDAV。
  Future<String> uploadBackup(WebDavConfig config, String jsonContent) async {
    _validateConfig(config);
    await _ensureRemoteDirs(config);
    final targetUrl = config.buildBackupFileUrl();
    final bytes = utf8.encode(jsonContent);
    final resp = await _dio.request<dynamic>(
      targetUrl,
      data: bytes,
      options: Options(
        method: 'PUT',
        headers: {
          ..._authHeaders(config),
          'Content-Type': 'application/json; charset=utf-8',
        },
        validateStatus: (code) => code != null && code < 500,
      ),
    );
    final status = resp.statusCode ?? 0;
    if (status >= 200 && status < 300) {
      return targetUrl;
    }
    if (status == 401 || status == 403) {
      throw Exception('WebDAV 上传认证失败（HTTP $status），请检查用户名或应用密码');
    }
    throw Exception('WebDAV 上传失败（HTTP $status）');
  }

  /// 从 WebDAV 下载备份 JSON 原文。
  Future<String> downloadBackup(WebDavConfig config) async {
    _validateConfig(config);
    final targetUrl = config.buildBackupFileUrl();
    final resp = await _dio.request<List<int>>(
      targetUrl,
      options: Options(
        method: 'GET',
        responseType: ResponseType.bytes,
        headers: _authHeaders(config),
        validateStatus: (code) => code != null && code < 500,
      ),
    );
    final status = resp.statusCode ?? 0;
    if (status == 401 || status == 403) {
      throw Exception('WebDAV 下载认证失败（HTTP $status），请检查用户名或应用密码');
    }
    if (status == 404) {
      throw Exception('远端尚未找到备份文件，请先上传备份或检查目录名');
    }
    if (status < 200 || status >= 300) {
      throw Exception('WebDAV 下载失败（HTTP $status）');
    }
    final bytes = resp.data;
    if (bytes == null || bytes.isEmpty) {
      throw Exception('远端备份文件内容为空');
    }
    return utf8.decode(bytes);
  }
}
