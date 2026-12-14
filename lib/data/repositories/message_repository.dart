import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/code_utils.dart' as code_utils;
import '../core/nga_app_signer.dart';
import '../core/nga_dio_configurator.dart';
import '../models/message.dart';
import '../models/notification.dart';
import '../models/user.dart';

class MessageRepository {
  MessageRepository(this._dio, {Future<CacheUser?> Function()? loadDefaultUser})
      // ignore: prefer_initializing_formals
      : _loadDefaultUser = loadDefaultUser;

  final Dio _dio;
  final Future<CacheUser?> Function()? _loadDefaultUser;

  Future<String?> sendMessage({
    required List<String> recipients,
    required String subject,
    required String content,
    int? mid,
  }) async {
    final isNew = mid == null || mid == 0;
    final body = StringBuffer(
      '__lib=message&__act=message&__output=8&act=${isNew ? 'new' : 'reply'}',
    );
    final params = <String, String>{
      if (isNew)
        'to': recipients
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .join(','),
      'mid': '${mid ?? 0}',
      'subject': subject,
      'content': content,
    };
    params.forEach((key, value) {
      body.write('&$key=${code_utils.urlEncodeGbk(value)}');
    });
    final response = await _dio.post<dynamic>(
      'nuke.php',
      data: body.toString(),
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final data = response.data;
    if (data is Map) {
      final msg = data['0']?.toString();
      if (msg != null && msg.isNotEmpty) return msg;
    }
    return null;
  }

  /// 通知列表（回复 / 贴条 / @ / 赞踩 / 系统）。
  Future<NotificationData> getNotifications() async {
    final user = await _loadDefaultUser?.call();
    final uid = user?.uid ?? '';
    final fields = NgaAppSigner.buildSignedFields(
      params: {
        'time_limit': '0',
        'get': '111',
      },
      accessUid: uid,
      accessToken: user?.cid ?? '',
      signParams: '',
      output: '14',
    );
    fields['__ngaClientChecksum'] =
        NgaAppSigner.makeClientChecksum(uid);

    final map = await _postAppApi(
      path: 'app_api.php?__lib=notify&__act=list',
      fields: fields,
    );
    return NotificationData.fromJson(map);
  }

  /// 私信会话列表。
  Future<MessageListData> getMessageList(int page) async {
    final user = await _loadDefaultUser?.call();
    final fields = NgaAppSigner.buildSignedFields(
      params: {'page': '$page'},
      accessUid: user?.uid ?? '',
      accessToken: user?.cid ?? '',
      signParams: '',
      output: '12',
    );
    final map = await _postAppApi(
      path: 'app_api.php?__lib=message&__act=list',
      fields: fields,
    );
    return MessageListData.fromJson(map);
  }

  /// 私信会话详情。
  Future<MessageDetailData> getMessageDetail(int did, int page) async {
    final user = await _loadDefaultUser?.call();
    final fields = NgaAppSigner.buildSignedFields(
      params: {
        'did': '$did',
        'page': '$page',
      },
      accessUid: user?.uid ?? '',
      accessToken: user?.cid ?? '',
      signParams: '$did',
      output: '12',
    );
    final map = await _postAppApi(
      path: 'app_api.php?__lib=message&__act=detail',
      fields: fields,
    );
    return MessageDetailData.fromJson(map);
  }

  /// 通过官方 App 签名通道 POST 请求并以 UTF-8 解析 JSON。
  Future<Map<String, dynamic>> _postAppApi({
    required String path,
    required Map<String, String> fields,
  }) async {
    final resp = await _dio.post<List<int>>(
      '${NgaAppSigner.appApiBaseUrl}/$path',
      data: NgaAppSigner.encodeFormBody(fields),
      options: Options(
        headers: NgaAppSigner.buildSignedHeaders(),
        contentType: 'application/x-www-form-urlencoded;charset=UTF-8',
        validateStatus: (s) => s != null && s < 500,
        extra: const {NgaDioConfigurator.rawResponseKey: true},
      ),
    );
    final raw = resp.data ?? const <int>[];
    final body = utf8.decode(raw, allowMalformed: true);
    if (body.trim().isEmpty) return const {};
    try {
      final decoded = json.decode(body);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return const {};
  }
}
