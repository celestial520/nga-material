import 'dart:convert';

import '../data/hupu/hupu_models.dart';
import '../data/models/forum.dart';
import '../data/models/topic_history.dart';
import '../data/models/user.dart';

/// 一份可导出的用户全量配置备份载荷（涵盖 NGA 与虎扑全部设置、版块、历史与可选账号/离线数据）。
///
/// 当 [ngaAccounts] 为空且 [hupuAccount] 为 null 时，编码结果不含任何账号凭证字段。
class AppBackupPayload {
  const AppBackupPayload({
    required this.version,
    required this.exportedAt,
    required this.settings,
    required this.favouriteForums,
    this.hupuFavouriteBoards = const [],
    this.hupuFavouriteTopics = const [],
    this.hupuHistory = const [],
    this.ngaAccounts = const [],
    this.hupuAccount,
    this.ngaHistory = const [],
    this.hupuVisitedTids = const [],
    this.hupuTreeMode,
    this.searchPrefs = const {},
    this.lastCheckInByUid = const {},
    this.ngaSavedTopics = const [],
    this.hupuOfflineTopics = const [],
  });

  static const int currentVersion = 3;
  static const String appIdentifier = 'nga_material';

  final int version;
  final String exportedAt;
  final Map<String, dynamic> settings;
  final List<Forum> favouriteForums;
  final List<HupuBoard> hupuFavouriteBoards;
  final List<HupuSavedTopic> hupuFavouriteTopics;
  final List<HupuSavedTopic> hupuHistory;

  /// v3 新增：NGA 已登录账号列表（含多账号与当前启用标记），按需导出。
  final List<CacheUser> ngaAccounts;

  /// v3 新增：虎扑账号登录态，按需导出。
  final HupuAccount? hupuAccount;

  /// v3 新增：NGA 浏览历史记录。
  final List<TopicHistory> ngaHistory;

  /// v3 新增：虎扑已读帖子 ID 记录（用于标题置灰）。
  final List<String> hupuVisitedTids;

  /// v3 新增：虎扑独立递进树阅读开关。
  final bool? hupuTreeMode;

  /// v3 新增：聚合搜索页上次筛选记忆（来源/包含正文/搜版块/排序）。
  final Map<String, dynamic> searchPrefs;

  /// v3 新增：各 NGA 账号的每日自动签到记录（仅随账号或显式传入时导出）。
  final Map<String, String> lastCheckInByUid;

  /// v3 新增：NGA 离线保存整帖原始数据（可选导出）。
  final List<Map<String, dynamic>> ngaSavedTopics;

  /// v3 新增：虎扑离线保存整帖原始数据（可选导出）。
  final List<Map<String, dynamic>> hupuOfflineTopics;

  bool get hasAccounts => ngaAccounts.isNotEmpty || hupuAccount != null;

  int get offlineTopicsCount =>
      ngaSavedTopics.length + hupuOfflineTopics.length;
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

  if (payload.ngaAccounts.isNotEmpty) {
    root['ngaAccounts'] = payload.ngaAccounts.map((u) => u.toJson()).toList();
  }
  if (payload.hupuAccount != null && payload.hupuAccount!.isValid) {
    root['hupuAccount'] = payload.hupuAccount!.toJson();
  }
  if (payload.ngaHistory.isNotEmpty) {
    root['ngaHistory'] = payload.ngaHistory.map((h) => h.toJson()).toList();
  }
  if (payload.hupuVisitedTids.isNotEmpty) {
    root['hupuVisitedTids'] = payload.hupuVisitedTids;
  }
  if (payload.hupuTreeMode != null) {
    root['hupuTreeMode'] = payload.hupuTreeMode;
  }
  if (payload.searchPrefs.isNotEmpty) {
    root['searchPrefs'] = payload.searchPrefs;
  }
  if (payload.lastCheckInByUid.isNotEmpty) {
    root['lastCheckInByUid'] = payload.lastCheckInByUid;
  }
  if (payload.ngaSavedTopics.isNotEmpty) {
    root['ngaSavedTopics'] = payload.ngaSavedTopics;
  }
  if (payload.hupuOfflineTopics.isNotEmpty) {
    root['hupuOfflineTopics'] = payload.hupuOfflineTopics;
  }

  return const JsonEncoder.withIndent('  ').convert(root);
}

/// 解析并校验备份 JSON（兼容 v1 / v2 / v3）；非法输入统一抛出 [FormatException]。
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

  final ngaAccounts = <CacheUser>[];
  final seenUids = <String>{};
  final rawNgaAccounts = decoded['ngaAccounts'];
  if (rawNgaAccounts is List) {
    for (final item in rawNgaAccounts) {
      if (item is! Map) continue;
      final uid = (item['uid'] ?? '').toString().trim();
      final cid = (item['cid'] ?? '').toString().trim();
      if (uid.isEmpty || cid.isEmpty || !seenUids.add(uid)) continue;
      final nickname = (item['nickname'] ?? '').toString().trim();
      ngaAccounts.add(
        CacheUser(
          uid,
          cid,
          nickname.isEmpty ? 'UID $uid' : nickname,
          item['enabled'] == true,
        ),
      );
    }
  }

  HupuAccount? hupuAccount;
  final rawHupuAccount = decoded['hupuAccount'];
  if (rawHupuAccount is Map) {
    final parsed = HupuAccount.fromJson(
      Map<String, dynamic>.from(rawHupuAccount),
    );
    if (parsed.isValid) {
      hupuAccount = parsed;
    }
  }

  final ngaHistory = <TopicHistory>[];
  final seenHistoryTids = <int>{};
  final rawNgaHistory = decoded['ngaHistory'];
  if (rawNgaHistory is List) {
    for (final item in rawNgaHistory) {
      if (item is! Map) continue;
      final tid = item['tid'];
      final fid = item['fid'];
      if (tid is! int || fid is! int || !seenHistoryTids.add(tid)) continue;
      try {
        ngaHistory.add(TopicHistory.fromJson(item));
      } catch (_) {}
    }
  }

  final hupuVisitedTids = <String>[];
  final seenVisited = <String>{};
  final rawVisited = decoded['hupuVisitedTids'];
  if (rawVisited is List) {
    for (final item in rawVisited) {
      final tid = item?.toString().trim() ?? '';
      if (tid.isNotEmpty && seenVisited.add(tid)) {
        hupuVisitedTids.add(tid);
      }
    }
  }

  final rawTreeMode = decoded['hupuTreeMode'];
  final hupuTreeMode = rawTreeMode is bool ? rawTreeMode : null;

  final rawSearchPrefs = decoded['searchPrefs'];
  final searchPrefs = rawSearchPrefs is Map
      ? Map<String, dynamic>.from(rawSearchPrefs)
      : const <String, dynamic>{};

  final lastCheckInByUid = <String, String>{};
  final rawCheckIn = decoded['lastCheckInByUid'];
  if (rawCheckIn is Map) {
    rawCheckIn.forEach((k, v) {
      final key = k.toString().trim();
      final val = v?.toString().trim() ?? '';
      if (key.isNotEmpty && val.isNotEmpty) {
        lastCheckInByUid[key] = val;
      }
    });
  }

  List<Map<String, dynamic>> parseRawMapList(dynamic raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  return AppBackupPayload(
    version: version,
    exportedAt: decoded['exportedAt']?.toString() ?? '',
    settings: settings,
    favouriteForums: forums,
    hupuFavouriteBoards: dedupeHupuBoards(hupuBoards),
    hupuFavouriteTopics: parseHupuTopics(decoded['hupuFavouriteTopics']),
    hupuHistory: parseHupuTopics(decoded['hupuHistory']),
    ngaAccounts: ngaAccounts,
    hupuAccount: hupuAccount,
    ngaHistory: ngaHistory,
    hupuVisitedTids: hupuVisitedTids,
    hupuTreeMode: hupuTreeMode,
    searchPrefs: searchPrefs,
    lastCheckInByUid: lastCheckInByUid,
    ngaSavedTopics: parseRawMapList(decoded['ngaSavedTopics']),
    hupuOfflineTopics: parseRawMapList(decoded['hupuOfflineTopics']),
  );
}
