import '../../core/json_cast.dart';

/// 云端收藏夹目录条目。
class FavoriteFolder {
  const FavoriteFolder({
    required this.id,
    required this.name,
    this.length = 0,
    this.isDefault = false,
  });

  /// 收藏夹 id（默认夹通常为 0 或空串）。
  final String id;

  final String name;

  /// 夹内帖子数。
  final int length;

  final bool isDefault;

  factory FavoriteFolder.fromJson(Map<String, dynamic> map) {
    final id = map['id']?.toString() ?? '';
    final defaultRaw = map['default'] ?? map['isdefault'];
    final isDefault = defaultRaw == 1 ||
        defaultRaw == '1' ||
        defaultRaw == true ||
        defaultRaw == 'true';
    return FavoriteFolder(
      id: id,
      name: map['name']?.toString() ?? '',
      length: asJsonInt(map['length']) ?? 0,
      isDefault: isDefault,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'length': length,
        'default': isDefault,
      };

  FavoriteFolder copyWith({String? name, int? length, bool? isDefault}) =>
      FavoriteFolder(
        id: id,
        name: name ?? this.name,
        length: length ?? this.length,
        isDefault: isDefault ?? this.isDefault,
      );

  @override
  bool operator ==(Object other) =>
      other is FavoriteFolder && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// 解析收藏夹列表（兼容 `result` 为数组或索引 Map）。
List<FavoriteFolder> parseFavoriteFolders(Map<String, dynamic> map) {
  final raw = map['result'];
  final result = <FavoriteFolder>[];
  if (raw is List) {
    for (final item in raw) {
      if (item is Map) {
        result.add(FavoriteFolder.fromJson(asJsonMap(item, 'folder')));
      }
    }
  } else if (raw is Map) {
    final indexed = asJsonIndexedMap(raw, 'folder');
    for (final entry in indexed.entries) {
      if (entry.value is Map) {
        result.add(
          FavoriteFolder.fromJson(asJsonMap(entry.value, 'folder.${entry.key}')),
        );
      }
    }
  }
  result.sort((a, b) {
    if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
    return a.id.compareTo(b.id);
  });
  return result;
}
