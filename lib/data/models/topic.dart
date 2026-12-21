import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../core/constant.dart';
import '../../core/json_cast.dart';
import 'forum.dart';
import 'topic_history.dart';

typedef TopicTag = ({int id, String content});

class TopicListData {
  const TopicListData({
    required this.forum,
    required this.rows,
    required this.topics,
    required this.currentRows,
    required this.topicRows,
    required this.rRows,
  });

  final ForumInfo forum;
  final int? rows;
  final List<Topic> topics;
  final int currentRows;
  final int topicRows;
  final int rRows;

  factory TopicListData.fromJson(Map<String, dynamic> map, int? page) {
    final topicMap =
        asJsonIndexedMapOrNull(map['__T'], 'TopicListData.__T') ?? {};
    final topics = <Topic>[];
    for (final entry in topicMap.entries) {
      if (entry.value is! Map) continue;
      final topicJson = Map<String, dynamic>.from(
        asJsonMap(entry.value, 'TopicListData.__T.${entry.key}'),
      );
      topicJson['page'] = page;
      topics.add(Topic.fromJson(topicJson));
    }
    final forumMap =
        asJsonIndexedMapOrNull(map['__F'], 'TopicListData.__F') ?? {};
    return TopicListData(
      forum: ForumInfo.fromJson(forumMap, selectedForumRaw: map['__SELECTED_FORUM']),
      rows: asJsonInt(map['__ROWS']),
      topics: topics,
      currentRows: asJsonInt(map['__T__ROWS']) ?? topics.length,
      topicRows: asJsonInt(map['__T__ROWS_PAGE']) ?? 35,
      rRows: asJsonInt(map['__R__ROWS_PAGE']) ?? 20,
    );
  }

  int get maxPage {
    final total = rows;
    if (total == null || topicRows <= 0) return 1;
    return (total / topicRows).ceil().clamp(1, 9999);
  }
}

class Topic {
  const Topic({
    this.tid,
    this.fid,
    this.tpcurl,
    this.author,
    this.subject,
    this.icon,
    this.postDate,
    this.lastPoster,
    this.lastPost,
    this.lastModify,
    this.recommend,
    this.authorId,
    this.type,
    this.replies,
    this.topicMisc,
    this.page,
    this.parent,
  });

  final int? tid;
  final int? fid;
  final String? tpcurl;
  final String? author;
  final dynamic authorId;
  final String? subject;
  final int? icon;
  final int? postDate;
  final dynamic lastPoster;
  final int? lastPost;
  final int? lastModify;
  final int? recommend;
  final int? type;
  final int? replies;
  final String? topicMisc;
  final int? page;
  final TopicParent? parent;

  factory Topic.fromJson(Map<String, dynamic> map) {
    return Topic(
      tid: asJsonInt(map['tid']),
      fid: asJsonInt(map['fid']),
      tpcurl: map['tpcurl']?.toString(),
      author: map['author']?.toString(),
      authorId: map['authorid'],
      subject: map['subject']?.toString() ?? '',
      icon: asJsonInt(map['icon']),
      postDate: asJsonInt(map['postdate']),
      lastPoster: map['lastposter'],
      lastPost: asJsonInt(map['lastpost']),
      lastModify: asJsonInt(map['lastmodify']),
      recommend: asJsonInt(map['recommend']),
      type: asJsonInt(map['type']),
      replies: asJsonInt(map['replies']),
      topicMisc: map['topic_misc']?.toString(),
      page: asJsonInt(map['page']),
      parent: TopicParent.parse(map['parent']),
    );
  }

  /// 与 [Topic.fromJson] 对称的序列化（仅保留回读所需字段）。
  Map<String, dynamic> toJson() => {
        if (tid != null) 'tid': tid,
        if (fid != null) 'fid': fid,
        if (author != null) 'author': author,
        if (authorId != null) 'authorid': authorId,
        if (subject != null) 'subject': subject,
        if (icon != null) 'icon': icon,
        if (postDate != null) 'postdate': postDate,
        if (lastPost != null) 'lastpost': lastPost,
        if (lastModify != null) 'lastmodify': lastModify,
        if (recommend != null) 'recommend': recommend,
        if (type != null) 'type': type,
        if (replies != null) 'replies': replies,
        if (topicMisc != null) 'topic_misc': topicMisc,
        if (parent?.name != null) 'parent': {'2': parent!.name},
      };

  bool get hasAttachment =>
      (type ?? 0) & kTopicMaskTypeAttachment == kTopicMaskTypeAttachment;
  bool get isAssemble =>
      (type ?? 0) & kTopicMaskTypeAssemble == kTopicMaskTypeAssemble;
  bool get isLocked => (type ?? 0) & kTopicMaskTypeLock == kTopicMaskTypeLock;
  bool get isBold =>
      _getLastMiscByte() & kTopicMaskFontStyleBold == kTopicMaskFontStyleBold;
  bool get isItalic =>
      _getLastMiscByte() & kTopicMaskFontStyleItalic ==
      kTopicMaskFontStyleItalic;
  bool get isUnderline =>
      _getLastMiscByte() & kTopicMaskFontStyleUnderline ==
      kTopicMaskFontStyleUnderline;

  Color? get subjectColor {
    final byte = _getLastMiscByte();
    if (byte & kTopicMaskFontColorRed == kTopicMaskFontColorRed) {
      return Colors.red;
    } else if (byte & kTopicMaskFontColorBlue == kTopicMaskFontColorBlue) {
      return Colors.blue;
    } else if (byte & kTopicMaskFontColorGreen == kTopicMaskFontColorGreen) {
      return Colors.green;
    } else if (byte & kTopicMaskFontColorOrange == kTopicMaskFontColorOrange) {
      return Colors.orange;
    } else if (byte & kTopicMaskFontColorSilver == kTopicMaskFontColorSilver) {
      return const Color(0xFFC0C0C0);
    }
    return null;
  }

  int _getLastMiscByte() {
    if (topicMisc != null && topicMisc!.isNotEmpty) {
      try {
        var misc = topicMisc!;
        while (misc.length * 6 % 8 != 0) {
          misc += 'A';
        }
        final bytes = base64.decode(misc);
        if (bytes.length > 4 && bytes[0].toInt() == 1) {
          return bytes[4].toInt();
        }
      } catch (_) {}
    }
    return 0;
  }

  TopicHistory createHistory() => TopicHistory(
        tid: tid ?? 0,
        fid: fid ?? 0,
        subject: subject ?? '',
        author: author,
        type: type,
        topicMisc: topicMisc,
        topicParentName: parent?.name,
        time: DateTime.now().millisecondsSinceEpoch,
      );
}

class TopicParent {
  const TopicParent(this.name);

  final String? name;

  static TopicParent? parse(dynamic value) {
    if (value == null || value == '') return null;
    if (value is String) return TopicParent(value);
    if (value is Map) {
      final map = asJsonMap(value, 'Topic.parent');
      return TopicParent(map['2']?.toString());
    }
    return null;
  }
}

class ForumInfo {
  const ForumInfo({this.topTopicId, this.fid, this.subForums = const []});

  final int? topTopicId;
  final int? fid;
  final List<ChildForum> subForums;

  factory ForumInfo.fromJson(Map map, {Object? selectedForumRaw}) {
    final subForums = <ChildForum>[];
    final rawSubForums = asJsonIndexedMapOrNull(
      map['sub_forums'],
      'ForumInfo.sub_forums',
    );
    final parentFid = asJsonInt(map['fid']);
    if (rawSubForums != null) {
      final selectedForum = map['__SELECTED_FORUM'] ?? selectedForumRaw;
      final selectedIds = selectedForum is String
          ? selectedForum.split(',').map(asJsonInt).whereType<int>().toSet()
          : const <int>{};
      rawSubForums.forEach((k, v) {
        if (v is! Map && v is! List) return;
        final forum = asJsonIndexedMap(v, 'ForumInfo.sub_forums.$k');
        final id = asJsonInt(forum['0']);
        if (id == null) return;
        final desc = forum['2']?.toString();
        final flags = asJsonInt(forum['4']);
        subForums.add(
          ChildForum(
            id,
            forum['1']?.toString() ?? '',
            asJsonInt(forum['3']),
            parentId: parentFid,
            desc: desc != null && desc.isNotEmpty ? desc : null,
            type: k.startsWith('t') ? 1 : 0,
            selected: flags == null
                ? selectedIds.contains(id)
                : (flags & 0x4) != 0,
          ),
        );
      });
    }
    return ForumInfo(
      topTopicId: asJsonInt(map['topped_topic']),
      fid: parentFid,
      subForums: subForums,
    );
  }
}
