import '../../core/json_cast.dart';
import '../../core/nga_domains.dart';
import 'topic.dart';
import 'user.dart';

class TopicUsersPayload {
  const TopicUsersPayload({
    this.users = const {},
    this.groups = const {},
    this.medals = const {},
  });

  final Map<String, User> users;
  final Map<String, Group> groups;
  final Map<String, Medal> medals;

  factory TopicUsersPayload.fromJson(
    Map<String, dynamic> userMap, {
    String pathPrefix = 'TopicDetailData.__U',
    bool lenient = false,
  }) {
    final users = <String, User>{};
    var groups = <String, Group>{};
    var medals = <String, Medal>{};

    for (final entry in userMap.entries) {
      final uidKey = int.tryParse(entry.key);
      if (uidKey == null) {
        if (entry.key == '__GROUPS') {
          groups = _parseIndexedSection(
            entry.value,
            '$pathPrefix.__GROUPS',
            Group.fromJson,
            lenient: lenient,
          );
        } else if (entry.key == '__MEDALS') {
          medals = _parseIndexedSection(
            entry.value,
            '$pathPrefix.__MEDALS',
            Medal.fromJson,
            lenient: lenient,
          );
        }
      } else {
        if (lenient && entry.value is! Map) continue;
        final user = User.fromJson(
          asJsonMap(entry.value, '$pathPrefix.${entry.key}'),
        );
        if (uidKey != user.uid) user.uid = uidKey;
        users[entry.key] = user;
      }
    }
    return TopicUsersPayload(users: users, groups: groups, medals: medals);
  }

  static Map<String, T> _parseIndexedSection<T>(
    dynamic raw,
    String path,
    T Function(Map<String, dynamic>) fromJson, {
    required bool lenient,
  }) {
    final section = asJsonIndexedMapOrNull(raw, path);
    if (section == null) return {};
    final result = <String, T>{};
    for (final entry in section.entries) {
      if (lenient && entry.value is! Map && entry.value is! List) continue;
      result[entry.key] = fromJson(
        asJsonIndexedMap(entry.value, '$path.${entry.key}'),
      );
    }
    return result;
  }
}

class TopicDetailData {
  const TopicDetailData({
    required this.userList,
    required this.replyList,
    required this.groupList,
    required this.medalList,
    required this.rows,
    required this.currentRows,
    required this.replyPageRows,
    required this.topic,
    required this.hotReplies,
    this.isPartialTruncated = false,
  });

  final Map<String, Reply> replyList;
  final Map<String, User> userList;
  final Map<String, Group> groupList;
  final Map<String, Medal> medalList;
  final int rows;
  final int currentRows;
  final int replyPageRows;
  final Topic topic;
  final List<int> hotReplies;
  final bool isPartialTruncated;

  factory TopicDetailData.fromJson(Map<String, dynamic> map) {
    final userMap =
        asJsonIndexedMapOrNull(map['__U'], 'TopicDetailData.__U') ?? {};
    final replyMap =
        asJsonIndexedMapOrNull(map['__R'], 'TopicDetailData.__R') ?? {};
    final topicInfoMap =
        asJsonMapOrNull(map['__T'], 'TopicDetailData.__T') ?? {};
    final usersPayload = TopicUsersPayload.fromJson(userMap, lenient: true);

    final tempReplyMap = <String, Reply>{};
    for (final entry in replyMap.entries) {
      if (entry.value is! Map) continue;
      tempReplyMap[entry.key] = Reply.fromJson(
        asJsonMap(entry.value, 'TopicDetailData.__R.${entry.key}'),
      );
    }

    final topicMisc =
        asJsonIndexedMapOrNull(
          topicInfoMap['post_misc_var'],
          'TopicDetailData.__T.post_misc_var',
        ) ??
        {};
    final hotReplies = <int>[];
    if (topicMisc.containsKey('17')) {
      final hots = topicMisc['17']?.toString() ?? '';
      hotReplies.addAll(
        hots.split(',').map(int.tryParse).whereType<int>(),
      );
    }

    return TopicDetailData(
      userList: usersPayload.users,
      replyList: tempReplyMap,
      groupList: usersPayload.groups,
      medalList: usersPayload.medals,
      currentRows: asJsonInt(map['__R__ROWS']) ?? tempReplyMap.length,
      replyPageRows: asJsonInt(map['__R__ROWS_PAGE']) ?? 20,
      rows: asJsonInt(map['__ROWS']) ?? tempReplyMap.length,
      topic: Topic.fromJson(topicInfoMap),
      hotReplies: hotReplies,
      isPartialTruncated: map['__nga_partial_truncated'] == true,
    );
  }

  int get maxPage =>
      replyPageRows <= 0 ? 1 : (rows / replyPageRows).ceil().clamp(1, 9999);
}

class Reply {
  Reply({
    required this.content,
    this.alterInfo,
    this.tid,
    this.score = 0,
    this.score2,
    this.postDate,
    this.authorId,
    this.subject,
    this.type,
    this.fid,
    this.pid,
    this.recommend,
    this.lou,
    this.postDateTimestamp,
    required this.commentList,
    required this.attachmentList,
  });

  String content;
  String? alterInfo;
  int? tid;
  int score;
  int? score2;
  String? postDate;
  int? authorId;
  String? subject;
  int? type;
  int? fid;
  int? pid;
  int? recommend;
  int? lou;
  int? postDateTimestamp;
  List<Reply> commentList;
  List<Attachment> attachmentList;

  factory Reply.fromJson(Map<String, dynamic> map) {
    return Reply(
      content: map['content']?.toString() ?? '',
      alterInfo: map['alterinfo']?.toString(),
      tid: asJsonInt(map['tid']),
      score: asJsonInt(map['score']) ?? 0,
      score2: asJsonInt(map['score_2']),
      postDate: map['postdate']?.toString(),
      authorId: asJsonInt(map['authorid']),
      subject: map['subject']?.toString() ?? '',
      type: asJsonInt(map['type']),
      fid: asJsonInt(map['fid']),
      pid: asJsonInt(map['pid']),
      recommend: asJsonInt(map['recommend']),
      lou: asJsonInt(map['lou']),
      postDateTimestamp: asJsonInt(map['postdatetimestamp']),
      commentList: _parseItemList(map['comment'], 'Reply.comment', Reply.fromJson),
      attachmentList: _parseItemList(
        map['attachs'],
        'Reply.attachs',
        Attachment.fromJson,
      ),
    );
  }

  static List<T> _parseItemList<T>(
    dynamic raw,
    String path,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw is List) {
      return [
        for (var i = 0; i < raw.length; i++)
          fromJson(asJsonMap(raw[i], '$path.$i')),
      ];
    }
    if (raw is Map) {
      final map = asJsonMap(raw, path);
      return [
        for (final entry in map.entries)
          fromJson(asJsonMap(entry.value, '$path.${entry.key}')),
      ];
    }
    return [];
  }

  String get quoteContent =>
      content.length > 250 ? content.substring(0, 250) : content;
}

class Group {
  const Group(this.id, this.name);

  final int? id;
  final String? name;

  factory Group.fromJson(Map<String, dynamic> map) =>
      Group(asJsonInt(map['2']), map['0']?.toString());
}

class Medal {
  const Medal(this.id, this.name, this.description, this.image);

  final int? id;
  final String? name;
  final String? description;
  final String? image;

  factory Medal.fromJson(Map<String, dynamic> map) => Medal(
        asJsonInt(map['3']),
        map['1']?.toString(),
        map['2']?.toString(),
        map['0']?.toString(),
      );
}

class Attachment {
  const Attachment({
    this.attachUrl,
    this.size,
    this.type,
    this.dscp,
    this.name,
    this.ext,
  });

  factory Attachment.fromJson(Map<String, dynamic> map) {
    final attachUrl = map['attachurl']?.toString() ?? map['url']?.toString();
    final name = map['name']?.toString();
    var ext = map['ext']?.toString();
    if ((ext == null || ext.isEmpty) && name != null) {
      final dotIndex = name.lastIndexOf('.');
      if (dotIndex > 0 && dotIndex + 1 < name.length) {
        ext = name.substring(dotIndex + 1);
      }
    }
    return Attachment(
      attachUrl: attachUrl,
      size: asJsonInt(map['size']),
      type: map['type']?.toString(),
      dscp: map['dscp']?.toString(),
      name: name,
      ext: ext,
    );
  }

  final String? attachUrl;
  final int? size;
  final String? type;
  final String? dscp;
  final String? name;
  final String? ext;

  String get realUrl => '$ngaAttachmentBase/$attachUrl';
}

class ToggleLikeReaction {
  const ToggleLikeReaction(this.message, this.countChange);

  factory ToggleLikeReaction.fromJson(Map map) => ToggleLikeReaction(
        map['0']?.toString() ?? '',
        asJsonInt(map['1']) ?? 0,
      );

  final String message;
  final int countChange;
}
