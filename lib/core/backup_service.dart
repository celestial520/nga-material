import 'dart:convert';

import '../data/hupu/hupu_models.dart';
import '../data/models/forum.dart';

/// 一份可导出的用户配置备份载荷（涵盖 NGA 与虎扑非敏感偏好数据）。
///
/// 安全底线：**绝不**包含 cid / cookie / accounts / hupuAccount / lastCheckInByUid 等账号敏感信息。
class AppBackupPayload {
  const AppBackupPayload({
    required this.version,
    required this.exportedAt,
    required this.settings,
    required this.favouriteForums,
    this.hupuFavouriteBoards = const [],
    this.hupuFavouriteTopics = const [],
    this.hupuHistory = const [],
  });

  static const int currentVersion = 2;
  static const String appIdentifier = 'nga_material';

  final int version;
  final String exportedAt;
  final Map<String, dynamic> settings;
  final List<Forum> favouriteForums;
  final List<HupuBoard> hupuFavouriteBoards;
  final List<HupuSavedTopic> hupuFavouriteTopics;
  final List<HupuSavedTopic> hupuHistory;
}

/// 将备份载荷编码为带缩进的 JSON 字符串。
String encodeBackup(AppBackupPayload payload) {
  final root = <String, dynamic>{
    'app': AppBackupPayload.appIdentifier,
    'version': payload.version,
    'exportedAt': payload.exportedAt,
    'settings': payload.settings,
    'favouriteForums': payload.favouriteForums
        .map((f) => {'fid': f.fid, 'name': f.name, 'type': f.type})
        .toList(),
    'hupuFavouriteBoards': payload.hupuFavouriteBoards
        .map((b) => b.toJson())
        .toList(),
    'hupuFavouriteTopics': payload.hupuFavouriteTopics
        .map((t) => t.toJson())
        .toList(),
    'hupuHistory': payload.hupuHistory.map((t) => t.toJson()).toList(),
  };
  return const JsonEncoder.withIndent('  ').convert(root);
}

/// 解析并校验备份 JSON（兼容 v1 与 v2）；非法输入统一抛出 [FormatException]。
AppBackupPayload decodeBackup(String rawJson) {
  final trimmed = rawJson.trim();
  if (trimmed.isEmpty) {
    throw const FormatException('备份内容为空');
  }

  dynamic decoded;
  try {
    decoded = json.decode(trimmed);
  } catch (_) {
    throw const FormatException('不是合法的 JSON 格式');
  }

  if (decoded is! Map) {
    throw const FormatException('备份顶层必须是 JSON 对象');
  }
  if (decoded['app'] != AppBackupPayload.appIdentifier) {
    throw const FormatException('不是 NGA Material 导出的备份文件');
  }

  final version = decoded['version'];
  if (version is! int ||
      version < 1 ||
      version > AppBackupPayload.currentVersion) {
    throw FormatException('不支持的备份版本: $version');
  }

  final rawSettings = decoded['settings'];
  final settings = rawSettings is Map
      ? Map<String, dynamic>.from(rawSettings)
      : <String, dynamic>{};

  final forums = <Forum>[];
  final seen = <String>{};
  final rawForums = decoded['favouriteForums'];
  if (rawForums is List) {
    for (final item in rawForums) {
      if (item is! Map) continue;
      final fid = item['fid'];
      final name = item['name'];
      if (fid is! int) continue;
      if (name is! String || name.trim().isEmpty) continue;
      final type = item['type'] is int ? item['type'] as int : 0;
      final key = '$fid:$type';
      if (seen.contains(key)) continue;
      seen.add(key);
      forums.add(Forum(fid, name, type: type));
    }
  }

  final hupuBoards = <HupuBoard>[];
  final rawHupuBoards = decoded['hupuFavouriteBoards'];
  if (rawHupuBoards is List) {
    for (final item in rawHupuBoards) {
      if (item is! Map) continue;
      final board = HupuBoard.fromJson(Map<String, dynamic>.from(item));
      if (board.slug.isNotEmpty) {
        hupuBoards.add(board);
      }
    }
  }

  List<HupuSavedTopic> parseHupuTopics(dynamic raw) {
    if (raw is! List) return const [];
    final seenTids = <String>{};
    final list = <HupuSavedTopic>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final topic = HupuSavedTopic.fromJson(Map<String, dynamic>.from(item));
      if (topic.tid.isNotEmpty && seenTids.add(topic.tid)) {
        list.add(topic);
      }
    }
    return list;
  }

  return AppBackupPayload(
    version: version,
    exportedAt: decoded['exportedAt']?.toString() ?? '',
    settings: settings,
    favouriteForums: forums,
    hupuFavouriteBoards: dedupeHupuBoards(hupuBoards),
    hupuFavouriteTopics: parseHupuTopics(decoded['hupuFavouriteTopics']),
    hupuHistory: parseHupuTopics(decoded['hupuHistory']),
  );
}
