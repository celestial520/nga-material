import 'package:dio/dio.dart';
import 'package:sembast/sembast.dart';

import '../../core/code_utils.dart' as code_utils;
import '../core/nga_dio_configurator.dart';
import '../models/forum.dart';
import '../models/user.dart';

class ForumRepository {
  ForumRepository(this.database, this._dio, this._loadDefaultUser);

  static const _favouriteApiPath =
      'nuke.php?__lib=forum_favor2&__act=forum_favor&__inchst=UTF8&__output=8';
  static const _forumCategoryApiPath =
      'app_api.php?__lib=home&__act=category&__inchst=UTF8&__output=8';

  final Database database;
  final Dio _dio;
  final Future<CacheUser?> Function() _loadDefaultUser;

  final _categoryStore = stringMapStoreFactory.store('forum_categories');

  StoreRef<int, dynamic> _favouriteStore(String? uid) =>
      intMapStoreFactory.store(uid == null ? 'forums_guest' : 'forums_$uid');

  /// Built-in popular NGA boards as immediate fallback before first network sync.
  static const List<Forum> defaultRecommendedForums = [
    Forum(7, '艾泽拉斯议事厅'),
    Forum(-7, '大漩涡'),
    Forum(414, '游戏综合讨论'),
    Forum(334, '硬件配置'),
    Forum(436, '消费电子 IT新闻'),
    Forum(-447601, '二次元国家地理'),
    Forum(540, '原神'),
    Forum(650, '崩坏：星穹铁道'),
    Forum(422, '炉石传说'),
    Forum(310, '英雄联盟'),
    Forum(-152678, 'DOTA2'),
    Forum(485, '篮球足球'),
  ];

  static const Duration categoryCacheTtl = Duration(hours: 24);

  Future<({List<ForumCategory> categories, DateTime? updatedAt})?>
      getCachedForumCategoriesEntry() async {
    try {
      final value = await _categoryStore.record('categories').get(database);
      if (value == null) return null;
      final list = value['categories'];
      if (list is! List) return null;
      final categories = list
          .whereType<Map<dynamic, dynamic>>()
          .map(ForumCategory.fromJson)
          .toList();
      if (categories.isEmpty) return null;
      final rawUpdatedAt = value['updatedAt'];
      final updatedAt = rawUpdatedAt is int
          ? DateTime.fromMillisecondsSinceEpoch(rawUpdatedAt)
          : null;
      return (categories: categories, updatedAt: updatedAt);
    } catch (_) {
      return null;
    }
  }

  Future<List<ForumCategory>?> getCachedForumCategories() async =>
      (await getCachedForumCategoriesEntry())?.categories;

  Future<List<ForumCategory>> fetchForumCategories() async {
    final response = await _dio.post<dynamic>(
      _forumCategoryApiPath,
      data: FormData(),
    );
    final categories = _parseRemoteCategories(response.data);
    await _categoryStore.record('categories').put(database, {
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
      'categories': categories.map((c) => c.toJson()).toList(),
    });
    return categories;
  }

  List<ForumCategory> _parseRemoteCategories(Object? data) {
    final categories = <ForumCategory>[];
    for (final rawCategory in _jsonValues(data)) {
      if (rawCategory is! Map) continue;
      final id = rawCategory['_id']?.toString();
      final name = rawCategory['name']?.toString();
      if (id == null || name == null) continue;
      final groups = <ForumGroup>[];
      for (final rawGroup in _jsonValues(rawCategory['groups'])) {
        if (rawGroup is! Map) continue;
        final forums = <Forum>[];
        for (final rawForum in _jsonValues(rawGroup['forums'])) {
          if (rawForum is! Map) continue;
          try {
            forums.add(Forum.fromJson(rawForum));
          } on FormatException {
            continue;
          }
        }
        if (forums.isNotEmpty) {
          groups.add(ForumGroup(rawGroup['name']?.toString() ?? name, forums));
        }
      }
      if (groups.isNotEmpty) {
        categories.add(ForumCategory(id, name, groups));
      }
    }
    if (categories.isEmpty) {
      throw const FormatException('Invalid forum category response.');
    }
    return categories;
  }

  Iterable<Object?> _jsonValues(Object? value) {
    if (value is Map) return value.values;
    if (value is List) return value;
    return const [];
  }

  Future<List<Forum>> getFavouriteList() async {
    final user = await _loadDefaultUser();
    final store = _favouriteStore(user?.uid);
    final records = await store.find(database);
    if (records.isEmpty && user == null) {
      return List<Forum>.from(defaultRecommendedForums);
    }
    return records.map((r) => Forum.fromJson(r.value as Map)).toList();
  }

  Future<bool> isFavourite(Forum forum) async {
    final list = await getFavouriteList();
    return list.any((f) => f.identity == forum.identity);
  }

  Future<void> saveFavourite(Forum forum) async {
    final user = await _loadDefaultUser();
    final store = _favouriteStore(user?.uid);
    final existing = await store.find(
      database,
      finder: Finder(filter: Filter.equals('fid', forum.fid)),
    );
    final alreadyHas = existing.any(
      (r) => Forum.fromJson(r.value as Map).identity == forum.identity,
    );
    if (!alreadyHas) {
      await store.add(database, forum.toJson());
    }
    if (user != null) {
      try {
        await _postFavourite(user, {'action': 'add', 'fid': '${forum.fid}'});
      } catch (_) {}
    }
  }

  Future<void> deleteFavourite(Forum forum) async {
    final user = await _loadDefaultUser();
    final store = _favouriteStore(user?.uid);
    final records = await store.find(
      database,
      finder: Finder(filter: Filter.equals('fid', forum.fid)),
    );
    for (final r in records) {
      if (Forum.fromJson(r.value as Map).identity == forum.identity) {
        await store.record(r.key).delete(database);
      }
    }
    if (user != null) {
      try {
        await _postFavourite(user, {'action': 'del', 'fid': '${forum.fid}'});
      } catch (_) {}
    }
  }

  Future<List<Forum>> syncFavouriteList() async {
    final user = await _loadDefaultUser();
    if (user == null) return getFavouriteList();
    final response = await _postFavourite(user, {'action': 'get'});
    final data = response.data;
    final rawForums = data is Map ? data['0'] : null;
    final Iterable<dynamic>? rawValues = rawForums is Map
        ? rawForums.values
        : (rawForums is List ? rawForums : null);
    if (rawValues == null) return getFavouriteList();
    final remoteForums = <Forum>[];
    for (final v in rawValues) {
      if (v is Map) {
        try {
          remoteForums.add(Forum.fromJson(v));
        } catch (_) {}
      }
    }
    final existing = await getFavouriteList();
    final remoteById = {for (final f in remoteForums) f.identity: f};
    final ordered = <Forum>[];
    for (final local in existing) {
      final match = remoteById.remove(local.identity);
      if (match != null) ordered.add(match);
    }
    ordered.addAll(remoteById.values);
    await saveFavouriteOrder(ordered);
    return ordered;
  }

  /// Persist the user's custom favourite board ordering locally.
  Future<void> saveFavouriteOrder(List<Forum> ordered) async {
    final user = await _loadDefaultUser();
    final store = _favouriteStore(user?.uid);
    await database.transaction((tx) async {
      await store.delete(tx);
      for (final f in ordered) {
        await store.add(tx, f.toJson());
      }
    });
  }

  Future<Response<dynamic>> _postFavourite(
    CacheUser user,
    Map<String, String> fields,
  ) {
    final formData = FormData.fromMap({
      ...fields,
      'access_token': user.cid,
      'access_uid': user.uid,
    });
    return _dio.post<dynamic>(
      _favouriteApiPath,
      data: formData,
      options: Options(
        headers: {'Cookie': '$kTagUid=${user.uid};$kTagCid=${user.cid}'},
      ),
    );
  }

  Future<List<Forum>> searchForumByName(String keyword) async {
    final response = await _dio.get<Map<String, dynamic>>(
      'forum.php?__output=8&key=${code_utils.urlEncodeGbk(keyword)}',
    );
    final map = response.data ?? const {};
    final forums = <Forum>[];
    map.forEach((_, v) {
      if (v is Map) {
        try {
          forums.add(Forum.fromJson(v));
        } catch (_) {}
      }
    });
    return forums;
  }

  /// 设置子版块/合集是否在主板面主题列表中展示。
  ///
  /// NGA 服务端以 `add_to_block_tids` 维护屏蔽列表：
  /// `visible == true` 传 `del=<subTid>`（展示），`visible == false` 传 `add=<subTid>`（隐藏）。
  Future<void> setSubForumVisible({
    required int parentFid,
    required int subTid,
    required bool visible,
  }) async {
    final user = await _loadDefaultUser();
    if (user == null) {
      throw const FormatException('请先登录后再设置子版块展示');
    }
    final actionKey = visible ? 'del' : 'add';
    final response = await _dio.post<dynamic>(
      'nuke.php?__lib=user_option&__act=set&__output=8',
      data:
          '__lib=user_option&__act=set&raw=3&fid=$parentFid&type=1&info=add_to_block_tids&$actionKey=$subTid',
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final data = response.data;
    if (data is Map) {
      final err = data['error'];
      if (err is Map && err.isNotEmpty) {
        final msg = err.values.first?.toString().trim();
        if (msg != null && msg.isNotEmpty) {
          throw FormatException(msg);
        }
      } else if (err is String && err.trim().isNotEmpty) {
        throw FormatException(err.trim());
      }
    }
  }
}
