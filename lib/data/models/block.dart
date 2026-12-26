import 'dart:convert';

import '../../core/code_utils.dart' as code_utils;
import '../sources/forum_source.dart';
import 'topic.dart';
import 'topic_detail.dart';

class BlockInfoData {
  const BlockInfoData(this.blockUserList, this.blockWordList);

  final List<String> blockUserList;
  final List<String> blockWordList;

  factory BlockInfoData.fromJson(Map map) {
    final raw = map['0'];
    final data = raw is String ? raw : '';
    final userList = <String>[];
    final wordList = <String>[];
    if (data.startsWith('1\n')) {
      final rest = data.substring('1\n'.length);
      final secondGap = rest.indexOf('\n');
      if (secondGap < 0) {
        wordList.addAll(rest.split(' ').where((e) => e.isNotEmpty));
      } else {
        final words = rest.substring(0, secondGap);
        final users = rest.substring(secondGap + 1);
        wordList.addAll(words.split(' ').where((e) => e.isNotEmpty));
        userList.addAll(users.split(' ').where((e) => e.isNotEmpty));
      }
    }
    return BlockInfoData(userList, wordList);
  }

  String toData() {
    final buffer = StringBuffer();
    if (blockWordList.isNotEmpty || blockUserList.isNotEmpty) {
      buffer.write('1\n');
      if (blockWordList.isNotEmpty) {
        buffer.write(blockWordList.join(' '));
      }
      if (blockUserList.isNotEmpty) {
        buffer.write('\n');
        buffer.write(blockUserList.join(' '));
      }
    }
    return buffer.toString();
  }
}

class BlockMatcher {
  BlockMatcher({
    required Iterable<String> users,
    required Iterable<String> words,
  }) : _users = users.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet(),
       _words = words.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  final Set<String> _users;
  final List<String> _words;

  bool get isEmpty => _users.isEmpty && _words.isEmpty;

  bool matchesUser({Object? uid, String? username}) {
    if (uid != null && _users.contains(uid.toString())) return true;
    return username != null && _users.contains(username);
  }

  bool matchesText(String? text) {
    if (text == null || text.isEmpty) return false;
    return _words.any(text.contains);
  }

  bool matchesTopic(Topic topic) =>
      matchesUser(uid: topic.authorId, username: topic.author) ||
      matchesText(code_utils.unescapeHtml(topic.subject));

  bool matchesReply(Reply reply, {String? username}) =>
      matchesUser(uid: reply.authorId, username: username) ||
      matchesText(code_utils.unescapeHtml(reply.subject)) ||
      matchesText(reply.content);
}

/// 主题屏蔽方式：折叠为一行卡片 / 完全隐藏。
enum BlockedTopicMode {
  collapse,
  hide;

  String get label => this == BlockedTopicMode.hide ? '隐藏' : '折叠';

  static BlockedTopicMode fromName(Object? raw) {
    final name = raw?.toString();
    for (final mode in BlockedTopicMode.values) {
      if (mode.name == name) return mode;
    }
    return BlockedTopicMode.collapse;
  }
}

/// 单条主题屏蔽规则（持久化在 SharedPreferences 中）。
class BlockedTopicRule {
  const BlockedTopicRule({
    required this.tid,
    required this.subject,
    required this.mode,
    required this.createdAtMs,
    this.expireAtMs,
    this.source,
  });

  final int tid;
  final String subject;
  final BlockedTopicMode mode;

  /// `null` 表示永久屏蔽。
  final int? expireAtMs;
  final int createdAtMs;

  /// 来源站点；`null` 表示旧版遗留规则（同时匹配 NGA 与虎扑，保持向后兼容）。
  final ForumSource? source;

  bool get isPermanent => expireAtMs == null;

  /// 到期时间严格大于当前时间才算生效。
  bool isActiveAt(int nowMs) => expireAtMs == null || expireAtMs! > nowMs;

  /// 是否作用于指定论坛来源。
  bool matchesSource(ForumSource target) => source == null || source == target;

  BlockedTopicRule copyWith({
    BlockedTopicMode? mode,
    int? expireAtMs,
    bool permanent = false,
    ForumSource? source,
  }) {
    return BlockedTopicRule(
      tid: tid,
      subject: subject,
      mode: mode ?? this.mode,
      createdAtMs: createdAtMs,
      expireAtMs: permanent ? null : (expireAtMs ?? this.expireAtMs),
      source: source ?? this.source,
    );
  }

  Map<String, dynamic> toJson() => {
        'tid': tid,
        'subject': subject,
        'mode': mode.name,
        'createdAtMs': createdAtMs,
        if (expireAtMs != null) 'expireAtMs': expireAtMs,
        if (source != null) 'source': source!.name,
      };

  factory BlockedTopicRule.fromJson(Map map) {
    final rawSource = map['source']?.toString();
    final ForumSource? parsedSource = switch (rawSource) {
      'nga' => ForumSource.nga,
      'hupu' => ForumSource.hupu,
      _ => null,
    };
    return BlockedTopicRule(
      tid: (map['tid'] as num?)?.toInt() ?? 0,
      subject: map['subject']?.toString() ?? '',
      mode: BlockedTopicMode.fromName(map['mode']),
      createdAtMs: (map['createdAtMs'] as num?)?.toInt() ?? 0,
      expireAtMs: (map['expireAtMs'] as num?)?.toInt(),
      source: parsedSource,
    );
  }
}

/// 解析 [raw]（SharedPreferences 中的 JSON 数组字符串）为规则列表，
/// 顺手丢弃已过期规则，避免列表无限增长。
List<BlockedTopicRule> decodeBlockedTopicRules(String? raw, {int? nowMs}) {
  if (raw == null || raw.isEmpty) return const [];
  final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  try {
    final decoded = json.decode(raw);
    if (decoded is! List) return const [];
    final result = <BlockedTopicRule>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final rule = BlockedTopicRule.fromJson(item);
      if (rule.tid <= 0) continue;
      if (!rule.isActiveAt(now)) continue;
      result.add(rule);
    }
    return result;
  } catch (_) {
    return const [];
  }
}

/// 「预计解除时间」提示文案。
String formatBlockExpiryHint(int? expireAtMs, {DateTime? now}) {
  if (expireAtMs == null) return '永久屏蔽，可在黑名单管理中解除';
  final at = DateTime.fromMillisecondsSinceEpoch(expireAtMs);
  final current = now ?? DateTime.now();
  final hm = '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
  final sameDay =
      at.year == current.year && at.month == current.month && at.day == current.day;
  if (sameDay) return '今天 $hm 自动解除';
  final date = '${at.year}-${at.month.toString().padLeft(2, '0')}-'
      '${at.day.toString().padLeft(2, '0')}';
  return '$date $hm 自动解除';
}

/// 剩余时间文案（黑名单管理页使用）。
String formatBlockRemaining(BlockedTopicRule rule, {DateTime? now}) {
  if (rule.isPermanent) return '永久';
  final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final diff = rule.expireAtMs! - nowMs;
  if (diff <= 0) return '已过期';
  final minutes = diff ~/ 60000;
  if (minutes < 60) return '剩余 ${minutes < 1 ? 1 : minutes} 分钟';
  final hours = diff ~/ 3600000;
  if (hours < 24) return '剩余 $hours 小时';
  return '剩余 ${hours ~/ 24} 天';
}
