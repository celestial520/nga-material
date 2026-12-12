import '../../core/json_cast.dart';
import '../../core/nga_domains.dart';

typedef ForumIdentity = ({int id, int type});

extension ForumIdentityX on ForumIdentity {
  String get storageKey => '$type:$id';
}

class Forum {
  const Forum(this.fid, this.name, {this.type = 0, this.iconId});

  final int fid;
  final String name;
  final int type;
  final int? iconId;

  ForumIdentity get identity => (id: fid, type: type);

  factory Forum.fromJson(Map map) {
    final stid = _parseNonZeroInt(map['stid']);
    final fid = stid ?? asJsonInt(map['fid']);
    final name = map['name']?.toString();
    if (fid == null || name == null) {
      throw const FormatException('Invalid forum data.');
    }
    return Forum(
      fid,
      name,
      type: stid == null ? asJsonInt(map['type']) ?? 0 : 1,
      iconId: asJsonInt(map['id'] ?? map['iconId']),
    );
  }

  Map<String, dynamic> toJson() => {
        'fid': fid,
        'name': name,
        'type': type,
        if (iconId != null) 'iconId': iconId,
      };

  String get iconUrl {
    final imageId = iconId ?? fid;
    return '$ngaImage4Origin/ngabbs/nga_classic/f/app/$imageId.png';
  }
}

class ChildForum extends Forum {
  const ChildForum(
    super.fid,
    super.name,
    this.tid, {
    this.parentId,
    this.desc,
    super.type = 0,
    this.selected = false,
  });

  final int? tid;
  final String? desc;
  final bool selected;
  final int? parentId;

  ChildForum copyWith({bool? selected}) => ChildForum(
        fid,
        name,
        tid,
        parentId: parentId,
        desc: desc,
        type: type,
        selected: selected ?? this.selected,
      );
}

class ForumGroup {
  const ForumGroup(this.name, this.forumList);

  final String name;
  final List<Forum> forumList;

  factory ForumGroup.fromJson(Map map) {
    final name = map['name']?.toString();
    final forums = map['forums'];
    if (name == null || forums is! List) {
      throw const FormatException('Invalid forum group data.');
    }
    return ForumGroup(
      name,
      forums.map((f) => Forum.fromJson(f as Map)).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'forums': forumList.map((f) => f.toJson()).toList(),
      };
}

class ForumCategory {
  const ForumCategory(this.id, this.name, this.groups);

  final String id;
  final String name;
  final List<ForumGroup> groups;

  factory ForumCategory.fromJson(Map map) {
    final id = map['id']?.toString();
    final name = map['name']?.toString();
    final groups = map['groups'];
    if (id == null || name == null || groups is! List) {
      throw const FormatException('Invalid forum category data.');
    }
    return ForumCategory(
      id,
      name,
      groups.map((g) => ForumGroup.fromJson(g as Map)).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'groups': groups.map((g) => g.toJson()).toList(),
      };
}

int? _parseNonZeroInt(Object? value) {
  final parsed = asJsonInt(value);
  return parsed == null || parsed == 0 ? null : parsed;
}
