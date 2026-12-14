import '../../core/json_cast.dart';

/// 私信会话列表中的一条会话。
class MessageConversation {
  const MessageConversation({
    required this.mid,
    this.subject = '',
    this.fromUid,
    this.fromUsername = '',
    this.addTime,
    this.postsNum,
    this.lastModify,
    this.lastFromUsername = '',
  });

  /// 会话 id（接口字段 did）。
  final int mid;
  final String subject;
  final int? fromUid;
  final String fromUsername;
  final int? addTime;
  final int? postsNum;
  final int? lastModify;
  final String lastFromUsername;

  factory MessageConversation.fromJson(Map map) {
    return MessageConversation(
      mid: asJsonInt(map['did']) ?? asJsonInt(map['mid']) ?? 0,
      subject: map['subject']?.toString() ?? '',
      fromUid: asJsonInt(map['from_uid']),
      fromUsername: map['from_username']?.toString() ?? '',
      addTime: asJsonInt(map['addTime']),
      postsNum: asJsonInt(map['posts_num']),
      lastModify: asJsonInt(map['last_modify']),
      lastFromUsername: map['last_from_username']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'did': mid,
        'subject': subject,
        if (fromUid != null) 'from_uid': fromUid,
        'from_username': fromUsername,
        if (addTime != null) 'addTime': addTime,
        if (postsNum != null) 'posts_num': postsNum,
        if (lastModify != null) 'last_modify': lastModify,
        'last_from_username': lastFromUsername,
      };
}

/// 私信会话列表结果。
class MessageListData {
  const MessageListData({
    this.conversations = const [],
    this.currentPage = 1,
    this.nextPage = 0,
  });

  final List<MessageConversation> conversations;
  final int currentPage;
  final int nextPage;

  bool get hasMore => nextPage > currentPage;

  factory MessageListData.fromJson(Map json) {
    final raw = json['result'];
    final list = <MessageConversation>[];
    if (raw is List) {
      for (final v in raw) {
        if (v is Map) list.add(MessageConversation.fromJson(v));
      }
    } else if (raw is Map) {
      for (final v in raw.values) {
        if (v is Map) list.add(MessageConversation.fromJson(v));
      }
    }
    return MessageListData(
      conversations: list,
      currentPage: asJsonInt(json['currentPage']) ?? 1,
      nextPage: asJsonInt(json['nextPage']) ?? 0,
    );
  }
}

/// 私信会话详情中的一条消息。
class MessageDetailEntry {
  const MessageDetailEntry({
    this.id,
    this.subject = '',
    this.content = '',
    this.addTime,
    this.uid,
    this.username = '',
  });

  final int? id;
  final String subject;
  final String content;
  final int? addTime;
  final int? uid;
  final String username;

  factory MessageDetailEntry.fromJson(Map map) {
    return MessageDetailEntry(
      id: asJsonInt(map['id']),
      subject: map['subject']?.toString() ?? '',
      content: (map['content']?.toString() ?? '').replaceAll(
        RegExp(r'<br\s*/?>', caseSensitive: false),
        '\n',
      ),
      addTime: asJsonInt(map['addTime']),
      uid: asJsonInt(map['user'] is Map ? map['user']['uid'] : map['uid']),
      username: map['user'] is Map
          ? map['user']['username']?.toString() ?? ''
          : map['username']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'subject': subject,
        'content': content,
        if (addTime != null) 'addTime': addTime,
        if (uid != null) 'uid': uid,
        'username': username,
      };
}

/// 私信会话详情结果。
class MessageDetailData {
  const MessageDetailData({
    this.entries = const [],
    this.currentPage = 1,
    this.nextPage = 0,
  });

  final List<MessageDetailEntry> entries;
  final int currentPage;
  final int nextPage;
  bool get hasMore => nextPage > currentPage;

  factory MessageDetailData.fromJson(Map json) {
    final raw = json['result'];
    final list = <MessageDetailEntry>[];
    if (raw is List) {
      for (final v in raw) {
        if (v is Map) list.add(MessageDetailEntry.fromJson(v));
      }
    } else if (raw is Map) {
      for (final v in raw.values) {
        if (v is Map) list.add(MessageDetailEntry.fromJson(v));
      }
    }
    return MessageDetailData(
      entries: list,
      currentPage: asJsonInt(json['currentPage']) ?? 1,
      nextPage: asJsonInt(json['nextPage']) ?? 0,
    );
  }
}
