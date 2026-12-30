import 'package:dio/dio.dart';
import 'package:sembast/sembast.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/json_cast.dart';
import '../core/nga_dio_configurator.dart';
import '../models/block.dart';
import '../models/user.dart';

class UserRepository {
  UserRepository(this.database, this._dio);

  final Database database;
  final Dio _dio;
  final _store = intMapStoreFactory.store('users');

  /// 按 Sembast Database 实例共享的默认账号内存缓存，消除每次 HTTP 请求重复查库。
  static final Map<int, ({bool hasValue, CacheUser? user})>
  _defaultUserCacheByDb = {};

  void _invalidateDefaultUserCache() {
    _defaultUserCacheByDb.remove(identityHashCode(database));
  }

  Future<CacheUser> saveLoginCookies(String cookies) async {
    String? uid;
    String? cid;
    String? username;
    for (final entry in cookies.split(';')) {
      final value = entry.trim();
      final eq = value.indexOf('=');
      if (eq <= 0) continue;
      final key = value.substring(0, eq).trim();
      final raw = value.substring(eq + 1).trim();
      if (key == kTagUid) {
        uid = raw;
      } else if (key == kTagCid) {
        cid = raw;
      } else if (key == kTagUserName) {
        username = code_utils.decodeNgaUsername(raw);
      }
    }
    final missing = <String>[
      if (uid == null || uid.isEmpty) kTagUid,
      if (cid == null || cid.isEmpty) kTagCid,
    ];
    if (missing.isEmpty) {
      return saveLogin(
        uid!,
        cid!,
        (username == null || username.isEmpty) ? 'UID $uid' : username,
      );
    }
    throw FormatException('Cookies 缺少必要字段：${missing.join('、')}');
  }

  CacheUser _normalizeUser(CacheUser user) {
    final decoded = code_utils.decodeNgaUsername(user.nickname);
    if (decoded == user.nickname || decoded.isEmpty) return user;
    return CacheUser(user.uid, user.cid, decoded, user.enabled);
  }

  Future<CacheUser> saveLogin(String uid, String token, String username) async {
    final cleanName = code_utils.decodeNgaUsername(username);
    final existing = await getAllLoginUsers();
    for (final old in existing) {
      if (old.uid != uid && old.enabled) {
        await _saveCacheUser(
          CacheUser(old.uid, old.cid, old.nickname, false),
        );
      }
    }
    return _saveCacheUser(
      CacheUser(
        uid,
        token,
        cleanName.isEmpty ? 'UID $uid' : cleanName,
        true,
      ),
    );
  }

  Future<CacheUser?> getDefaultUser() async {
    final dbKey = identityHashCode(database);
    final cached = _defaultUserCacheByDb[dbKey];
    if (cached != null && cached.hasValue) {
      return cached.user;
    }
    final record = await _store.findFirst(
      database,
      finder: Finder(filter: Filter.equals('enabled', true)),
    );
    final user = record == null ? null : _normalizeUser(CacheUser.fromJson(record.value));
    _defaultUserCacheByDb[dbKey] = (hasValue: true, user: user);
    return user;
  }

  Future<List<CacheUser>> getAllLoginUsers() async {
    final list = await _store.find(database);
    return list.map((m) => _normalizeUser(CacheUser.fromJson(m.value))).toList();
  }

  Future<void> quitAllLoginUsers() async {
    await _store.delete(database);
    _invalidateDefaultUserCache();
  }

  /// 从备份全量替换已登录账号列表，确保非空时至少且仅有一个活跃账号。
  Future<void> replaceAllLoginUsers(List<CacheUser> users) async {
    final cleaned = <CacheUser>[];
    final seen = <String>{};
    for (final u in users) {
      final uid = u.uid.trim();
      final cid = u.cid.trim();
      if (uid.isEmpty || cid.isEmpty || !seen.add(uid)) continue;
      final name = code_utils.decodeNgaUsername(u.nickname).trim();
      cleaned.add(
        CacheUser(uid, cid, name.isEmpty ? 'UID $uid' : name, u.enabled),
      );
    }
    if (cleaned.isEmpty) return;

    var enabledIdx = cleaned.indexWhere((u) => u.enabled);
    if (enabledIdx < 0) enabledIdx = 0;

    await database.transaction((tx) async {
      await _store.delete(tx);
      for (var i = 0; i < cleaned.length; i++) {
        final u = cleaned[i];
        await _store.add(
          tx,
          CacheUser(u.uid, u.cid, u.nickname, i == enabledIdx).toJson(),
        );
      }
    });
    _invalidateDefaultUserCache();
  }

  Future<bool> setDefault(CacheUser target) async {
    final prev = await getDefaultUser();
    if (prev != null) {
      if (prev.uid == target.uid) return false;
      await _saveCacheUser(
        CacheUser(prev.uid, prev.cid, prev.nickname, false),
      );
    }
    await _saveCacheUser(
      CacheUser(target.uid, target.cid, target.nickname, true),
    );
    return true;
  }

  Future<CacheUser> _saveCacheUser(CacheUser user) async {
    final finder = Finder(filter: Filter.equals('uid', user.uid));
    await _store.delete(database, finder: finder);
    await _store.add(database, user.toJson());
    _invalidateDefaultUserCache();
    return user;
  }

  Future<bool> deleteCacheUser(CacheUser user) async {
    final count = await _store.delete(
      database,
      finder: Finder(filter: Filter.equals('uid', user.uid)),
    );
    _invalidateDefaultUserCache();
    final def = await getDefaultUser();
    if (def == null) {
      final first = await _store.findFirst(database);
      if (first != null) {
        final u = CacheUser.fromJson(first.value);
        await _saveCacheUser(CacheUser(u.uid, u.cid, u.nickname, true));
      }
    }
    return count > 0;
  }

  Future<UserInfo> getUserInfoByUid(String uid) async {
    final response = await _dio.get<Map<String, dynamic>>(
      'nuke.php?__lib=ucp&__act=get&__output=8&uid=$uid',
    );
    final userInfoMap = asJsonMap(
      response.data?['0'],
      'UserRepository.getUserInfoByUid',
    );
    return UserInfo.fromJson(userInfoMap);
  }

  Future<UserInfo> getUserInfoByName(String username) async {
    final encoded = code_utils.urlEncodeGbk(username);
    final response = await _dio.get<Map<String, dynamic>>(
      'nuke.php?__lib=ucp&__act=get&__output=8&username=$encoded',
    );
    final userInfoMap = asJsonMap(
      response.data?['0'],
      'UserRepository.getUserInfoByName',
    );
    return UserInfo.fromJson(userInfoMap);
  }

  Future<BlockInfoData> getBlockInfo() async {
    final user = await getDefaultUser();
    if (user == null) return const BlockInfoData([], []);
    final response = await _dio.post<Map<String, dynamic>>(
      'nuke.php',
      data: '__lib=ucp&__act=get_block_word&__output=8&uid=${user.uid}',
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    return BlockInfoData.fromJson(response.data ?? const {});
  }

  Future<String> setBlockInfo(BlockInfoData blockInfo) async {
    final response = await _dio.post<Map<String, dynamic>>(
      'nuke.php',
      data:
          '__lib=ucp&__act=set_block_word&__output=3&data=${code_utils.urlEncodeGbk(blockInfo.toData())}',
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    return response.data?['0']?.toString() ?? '';
  }

  /// 每日签到。返回服务端文案（成功 / 已签到 / 失败提示）。
  ///
  /// Cookie 由 [NgaDioConfigurator] 拦截器按域名自动附加。
  Future<String> checkIn() async {
    final response = await _dio.post<dynamic>(
      'nuke.php',
      data: '__lib=check_in&__act=check_in&__output=8',
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final data = response.data;
    if (data is Map) {
      final msg = data['0']?.toString();
      if (msg != null && msg.isNotEmpty) return msg;
      final err = data['error']?.toString();
      if (err != null && err.isNotEmpty) return err;
    }
    return '';
  }
}
