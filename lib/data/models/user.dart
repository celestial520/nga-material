import '../../core/code_utils.dart' as code_utils;
import '../../core/json_cast.dart';

class User {
  User({
    this.uid,
    this.username,
    this.credit,
    this.medal,
    this.reputation,
    this.groupId,
    this.memberId,
    this.avatar,
    this.avatarList,
    this.honor,
    this.regDate,
    this.postNum,
    this.rvrc,
    this.money,
    this.signature,
    this.ipLoc,
  });

  int? uid;
  final String? username;
  final int? credit;
  final String? medal;
  final String? reputation;
  final int? groupId;
  final int? memberId;
  final String? avatar;
  final List<String?>? avatarList;
  final String? honor;
  final int? regDate;
  final int? postNum;
  final int? rvrc;
  final int? money;
  final String? signature;
  final String? ipLoc;

  factory User.fromJson(Map<String, dynamic> map) {
    final parsedAvatar = _parseAvatarField(map['avatar']);
    return User(
      uid: asJsonInt(map['uid']),
      username: map['username']?.toString(),
      credit: asJsonInt(map['credit']),
      medal: map['medal']?.toString(),
      reputation: map['reputation']?.toString(),
      groupId: asJsonInt(map['groupid']),
      memberId: asJsonInt(map['memberid']),
      avatar: parsedAvatar.avatar,
      avatarList: parsedAvatar.avatarList,
      honor: map['honor']?.toString(),
      regDate: asJsonInt(map['regdate']),
      postNum: asJsonInt(map['postnum']),
      rvrc: asJsonInt(map['rvrc']),
      money: asJsonInt(map['money']),
      signature: map['signature']?.toString(),
      ipLoc: _parseIpLocation(map),
    );
  }

  /// 与 [User.fromJson] 对称的序列化（离线整帖使用）。
  Map<String, dynamic> toJson() => {
        if (uid != null) 'uid': uid,
        if (username != null) 'username': username,
        if (credit != null) 'credit': credit,
        if (medal != null) 'medal': medal,
        if (reputation != null) 'reputation': reputation,
        if (groupId != null) 'groupid': groupId,
        if (memberId != null) 'memberid': memberId,
        if (avatar != null) 'avatar': avatar,
        if (avatarList != null) 'avatarList': avatarList,
        if (honor != null) 'honor': honor,
        if (regDate != null) 'regdate': regDate,
        if (postNum != null) 'postnum': postNum,
        if (rvrc != null) 'rvrc': rvrc,
        if (money != null) 'money': money,
        if (signature != null) 'signature': signature,
        if (ipLoc != null && ipLoc!.isNotEmpty) 'ipLoc': ipLoc,
      };

  String get displayReputation => '${rvrc != null ? rvrc! / 10.0 : 0.0}';
}

class CacheUser {
  const CacheUser(this.uid, this.cid, this.nickname, this.enabled);

  final String uid;
  final String cid;
  final String nickname;
  final bool enabled;

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'cid': cid,
        'nickname': nickname,
        'enabled': enabled,
      };

  factory CacheUser.fromJson(Map map) => CacheUser(
        map['uid'].toString(),
        map['cid'].toString(),
        map['nickname'].toString(),
        map['enabled'] == true,
      );
}

class UserInfo {
  const UserInfo({
    this.uid,
    this.username,
    this.group,
    this.registerDate,
    this.avatar,
    this.sign,
    this.posts,
    this.fame,
    this.money,
    this.reputation = const [],
    this.ipLoc,
  });

  final int? uid;
  final String? username;
  final String? group;
  final int? registerDate;
  final String? avatar;
  final String? sign;
  final int? posts;
  final int? fame;
  final int? money;
  final List<ForumReputation> reputation;
  final String? ipLoc;

  factory UserInfo.fromJson(Map map) {
    final repList = <ForumReputation>[];
    final repMap = asJsonIndexedMapOrNull(map['reputation'], 'UserInfo.reputation');
    if (repMap != null) {
      repMap.forEach((k, v) {
        if (v is! Map && v is! List) return;
        final item = Map<String, dynamic>.from(
          asJsonIndexedMap(v, 'UserInfo.reputation.$k'),
        );
        final parsedId = int.tryParse(k);
        if (parsedId != null) item['id'] = parsedId;
        repList.add(ForumReputation.fromJson(item));
      });
    }
    final parsedAvatar = _parseAvatarField(map['avatar']);
    return UserInfo(
      uid: asJsonInt(map['uid']),
      username: map['username']?.toString(),
      group: map['group']?.toString(),
      registerDate: asJsonInt(map['regdate']),
      avatar: parsedAvatar.avatar,
      sign: map['sign']?.toString(),
      posts: asJsonInt(map['posts']),
      fame: asJsonInt(map['fame']),
      money: asJsonInt(map['money']),
      reputation: repList,
      ipLoc: _parseIpLocation(map),
    );
  }
}

String? _parseIpLocation(Map map) {
  final raw = map['ipLoc'] ?? map['ip_loc'] ?? map['iploc'];
  if (raw == null) return null;
  final cleaned = code_utils.unescapeHtml(raw.toString()).trim();
  return cleaned.isEmpty ? null : cleaned;
}

class ForumReputation {
  const ForumReputation({this.id, this.name, this.value, this.description});

  final int? id;
  final String? name;
  final int? value;
  final String? description;

  factory ForumReputation.fromJson(Map map) => ForumReputation(
        id: asJsonInt(map['id']),
        name: map['0']?.toString(),
        value: asJsonInt(map['1']),
        description: map['2']?.toString(),
      );
}

({String? avatar, List<String?> avatarList}) _parseAvatarField(
  dynamic rawAvatar,
) {
  final avatarList = <String?>[];
  if (rawAvatar is String) {
    avatarList.add(rawAvatar);
  } else if (rawAvatar is List) {
    for (final item in rawAvatar) {
      final url = _extractAvatarItem(item);
      if (url != null) avatarList.add(url);
    }
  } else if (rawAvatar is Map) {
    final size = asJsonInt(rawAvatar['l']);
    if (size != null) {
      for (var i = 0; i < size; i++) {
        avatarList.add(_extractAvatarItem(rawAvatar['$i']));
      }
    } else {
      for (final entry in rawAvatar.entries) {
        if (int.tryParse('${entry.key}') == null) continue;
        final url = _extractAvatarItem(entry.value);
        if (url != null) avatarList.add(url);
      }
    }
  }
  return (
    avatar: avatarList.isNotEmpty ? avatarList.first : null,
    avatarList: avatarList,
  );
}

String? _extractAvatarItem(dynamic item) {
  if (item is String) return item;
  if (item is Map) return item[0]?.toString() ?? item['0']?.toString();
  return null;
}
