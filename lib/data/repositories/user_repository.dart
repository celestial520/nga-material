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
        username = code_utils.urlDecodeGbk(raw);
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

  Future<CacheUser> saveLogin(String uid, String token, String username) async {
    final existing = await getAllLoginUsers();
    for (final old in existing) {
      if (old.uid != uid && old.enabled) {
        await _saveCacheUser(
          CacheUser(old.uid, old.cid, old.nickname, false),
        );
      }
    }
    return _saveCacheUser(CacheUser(uid, token, username, true));
  }

  Future<CacheUser?> getDefaultUser() async {
    final record = await _store.findFirst(
      database,
      finder: Finder(filter: Filter.equals('enabled', true)),
    );
    if (record == null) return null;
    return CacheUser.fromJson(record.value);
  }

  Future<List<CacheUser>> getAllLoginUsers() async {
    final list = await _store.find(database);
    return list.map((m) => CacheUser.fromJson(m.value)).toList();
  }

  Future<void> quitAllLoginUsers() => _store.delete(database);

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
    return user;
  }

  Future<bool> deleteCacheUser(CacheUser user) async {
    final count = await _store.delete(
      database,
      finder: Finder(filter: Filter.equals('uid', user.uid)),
    );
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
