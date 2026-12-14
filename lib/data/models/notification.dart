import '../../core/json_cast.dart';

/// 单条提醒通知（回复 / 贴条 / @ / 赞踩 / 系统）。
///
/// 字段与 NGA App `__lib=notify&__act=list` 返回保持同名，便于排查。
class NotificationItem {
  const NotificationItem({
    required this.type,
    this.fromUid,
    this.fromUname = '',
    this.time,
    this.aboutId,
    this.aboutId2,
    this.aboutId3,
    this.aboutId4,
    this.text = '',
  });

  final String type;
  final int? fromUid;
  final String fromUname;
  final int? time;
  final int? aboutId;

  /// 新回复的 pid。
  final int? aboutId2;

  /// 被回复的 pid。
  final int? aboutId3;

  /// 页码。
  final int? aboutId4;
  final String text;

  bool get isMessageNotification => type == 'pm' || type == 'message';

  /// 帖子互动通知对应的 tid（有 about_id 即视为可跳转）。
  int? get topicId => aboutId;

  factory NotificationItem.fromJson(Map map) {
    return NotificationItem(
      type: map['type']?.toString() ?? '',
      fromUid: asJsonInt(map['from_uid']),
      fromUname: map['from_uname']?.toString() ?? '',
      time: asJsonInt(map['time']),
      aboutId: asJsonInt(map['about_id']),
      aboutId2: asJsonInt(map['about_id2']),
      aboutId3: asJsonInt(map['about_id3']),
      aboutId4: asJsonInt(map['about_id4']),
      text: map['text']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        if (fromUid != null) 'from_uid': fromUid,
        'from_uname': fromUname,
        if (time != null) 'time': time,
        if (aboutId != null) 'about_id': aboutId,
        if (aboutId2 != null) 'about_id2': aboutId2,
        if (aboutId3 != null) 'about_id3': aboutId3,
        if (aboutId4 != null) 'about_id4': aboutId4,
        'text': text,
      };
}

/// 通知列表聚合结果。
class NotificationData {
  const NotificationData({
    this.replies = const [],
    this.msgs = const [],
    this.sys = const [],
    this.unread = 0,
    this.checkedIn = false,
  });

  final List<NotificationItem> replies;
  final List<NotificationItem> msgs;
  final List<NotificationItem> sys;
  final int unread;
  final bool checkedIn;

  List<NotificationItem> get all => [...replies, ...msgs, ...sys];

  factory NotificationData.fromJson(Map json) {
    // 兼容传入完整响应（含 result）或直接传入 result 本体。
    final raw = json['result'];
    final result = raw is Map ? raw : json;

    return NotificationData(
      replies: _parseItems(result['reply']),
      msgs: _parseItems(result['msg']),
      sys: _parseItems(result['sys']),
      unread: _parseUnread(result),
      checkedIn: _parseBool(result['checked_in']),
    );
  }

  static List<NotificationItem> _parseItems(Object? raw) {
    if (raw == null || raw == '' || raw == false) return const [];
    final values = <Object?>[];
    if (raw is Map) {
      values.addAll(raw.values);
    } else if (raw is List) {
      values.addAll(raw);
    }
    return [
      for (final v in values)
        if (v is Map) NotificationItem.fromJson(v),
    ];
  }

  static int _parseUnread(Map result) {
    final direct = asJsonInt(result['unread']);
    if (direct != null) return direct;
    final nested = result['unread_cnt'];
    if (nested is Map) {
      final inner = asJsonInt(nested['unread']);
      if (inner != null) return inner;
    }
    return 0;
  }

  static bool _parseBool(Object? value) {
    if (value == null) return false;
    if (value is bool) return value;
    final n = asJsonInt(value);
    if (n != null) return n > 0;
    return value.toString().isNotEmpty;
  }

  Map<String, dynamic> toJson() => {
        'reply': replies.map((e) => e.toJson()).toList(),
        'msg': msgs.map((e) => e.toJson()).toList(),
        'sys': sys.map((e) => e.toJson()).toList(),
        'unread': unread,
        'checked_in': checkedIn,
      };
}
