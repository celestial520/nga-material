import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sembast/sembast.dart';

import '../../core/app_logger.dart';
import '../../core/code_utils.dart' as code_utils;
import '../../core/json_cast.dart';
import '../core/nga_app_signer.dart';
import '../core/nga_dio_configurator.dart';
import '../core/topic_parse_worker.dart';
import '../models/base_url_config.dart';
import '../models/favorite_folder.dart';
import '../models/topic.dart';
import '../models/topic_detail.dart';
import '../models/topic_history.dart';
import '../models/user.dart';

enum _TopicFetchStrategy {
  /// 官方 App 签名通道：`POST ngabbs.com/read.php` + `__output=17` UTF-8 HTML 包装。
  appSignedHtml,

  /// 桌面网页 HTML（GBK/UTF-8 自适应）。
  desktopHtml,

  /// 旧 JSON 通道中相对完整的 `__output=11`。
  verboseJson,

  /// 无 Cookie 游客 JSON，用于公开帖子兜底。
  guestNoCookie,
}

class TopicRepository {
  TopicRepository(this.database, this._dio, [this._loadDefaultUser]);

  final Database database;
  final Dio _dio;
  final Future<CacheUser?> Function()? _loadDefaultUser;
  final _historyStore = intMapStoreFactory.store('topic_histories');

  /// 帖子第 1 页短期内存 LRU 缓存（回看同帖 90 秒内 0ms 秒开）。
  static const int detailCacheMaxEntries = 20;
  static const Duration detailCacheTtl = Duration(seconds: 90);
  static const Duration primaryChannelTimeout = Duration(seconds: 6);

  final LinkedHashMap<String, ({TopicDetailData data, DateTime cachedAt})>
  _detailCache = LinkedHashMap();
  final Map<String, Future<TopicDetailData>> _inFlightDetails = {};

  static String _detailCacheKey(int tid, int page, int? authorId) =>
      '$tid:$page:${authorId ?? 0}';

  /// 同步读取未过期的短期内存缓存（命中时刷新 LRU 顺序）。
  TopicDetailData? getCachedTopicDetail(
    int tid,
    int page, {
    int? authorId,
  }) {
    final key = _detailCacheKey(tid, page, authorId);
    final entry = _detailCache[key];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) > detailCacheTtl) {
      _detailCache.remove(key);
      return null;
    }
    _detailCache.remove(key);
    _detailCache[key] = entry;
    return entry.data;
  }

  void _putCachedTopicDetail(
    int tid,
    int page,
    int? authorId,
    TopicDetailData data,
  ) {
    if (page != 1 || data.isPartialTruncated) return;
    final key = _detailCacheKey(tid, page, authorId);
    _detailCache.remove(key);
    _detailCache[key] = (data: data, cachedAt: DateTime.now());
    while (_detailCache.length > detailCacheMaxEntries) {
      _detailCache.remove(_detailCache.keys.first);
    }
  }

  /// 清理指定帖子的短期内存缓存（发回帖或强制刷新时调用）。
  void invalidateTopicDetailCache(int tid) {
    final prefix = '$tid:';
    _detailCache.removeWhere((k, _) => k.startsWith(prefix));
  }

  /// 清空全部帖子详情内存缓存（切换账号或退出登录时调用）。
  void clearTopicDetailCache() {
    _detailCache.clear();
  }

  /// 点击帖子瞬间触发预取，与 [getTopicDetail] 自动合并为同一次请求，绝不重复发包。
  void prefetchTopicDetail(int tid, {int page = 1, int? authorId}) {
    if (getCachedTopicDetail(tid, page, authorId: authorId) != null) return;
    final key = _detailCacheKey(tid, page, authorId);
    if (_inFlightDetails.containsKey(key)) return;
    unawaited(
      getTopicDetail(tid, page, authorId: authorId).then<void>(
        (_) {},
        onError: (_) {},
      ),
    );
  }

  /// 通过常驻后台 Worker Isolate 解析桌面网页 HTML，避免主线程卡顿与反复拉起 Isolate。
  Future<TopicDetailData?> _parseTopicHtmlOffMainThread(
    String html, {
    required int? tid,
    required int page,
  }) {
    return TopicParseWorker.instance.parseDesktopHtml(
      html,
      tid: tid,
      page: page,
    );
  }


  Future<TopicListData> getTopicList({
    int? fid,
    int? authorId,
    int? page,
    bool recommend = false,
    int type = 0,
  }) async {
    final buffer = StringBuffer('thread.php?__output=8');
    if (fid != null) {
      buffer.write(type == 1 ? '&stid=$fid' : '&fid=$fid');
    }
    if (authorId != null) buffer.write('&authorid=$authorId');
    if (page != null) buffer.write('&page=$page');
    if (recommend) buffer.write('&recommend=1&order_by=postdatedesc');

    final response = await _dio.get<Map<String, dynamic>>(buffer.toString());
    return TopicListData.fromJson(response.data ?? const {}, page);
  }

  Future<TopicListData> getUserReplies(int authorId, int page) async {
    final response = await _dio.get<Map<String, dynamic>>(
      'thread.php?__output=8&searchpost=1&authorid=$authorId&page=$page',
    );
    return TopicListData.fromJson(response.data ?? const {}, page);
  }

  Future<TopicListData> getFavouriteTopicList(
    int page, {
    String? folderId,
  }) async {
    final folderParam = folderId == null ? '' : '&folder=$folderId';
    final response = await _dio.get<Map<String, dynamic>>(
      'thread.php?favor=1$folderParam&__output=8&page=$page',
    );
    return TopicListData.fromJson(response.data ?? const {}, page);
  }

  /// 官方签名通道 POST 到 nuke.php 收藏夹接口，返回解码后的 Map。
  Future<Map<String, dynamic>> _postFolderApi({
    required String act,
    required Map<String, String> params,
    required String output,
    String signParams = '',
  }) async {
    final user = await _loadDefaultUser?.call();
    final fields = NgaAppSigner.buildSignedFields(
      params: params,
      accessUid: user?.uid ?? '',
      accessToken: user?.cid ?? '',
      signParams: signParams,
      output: output,
    );
    final resp = await _dio.post<List<int>>(
      '${NgaAppSigner.appApiBaseUrl}/nuke.php?__lib=topic_favor_v2&__act=$act',
      data: NgaAppSigner.encodeFormBody(fields),
      options: Options(
        headers: NgaAppSigner.buildSignedHeaders(),
        contentType: 'application/x-www-form-urlencoded;charset=UTF-8',
        sendTimeout: primaryChannelTimeout,
        receiveTimeout: primaryChannelTimeout,
        validateStatus: (s) => s != null && s < 500,
        extra: const {NgaDioConfigurator.rawResponseKey: true},
      ),
    );
    final raw = resp.data ?? const <int>[];
    final body = utf8.decode(raw, allowMalformed: true);
    if (body.trim().isEmpty) return const {};
    try {
      final decoded = json.decode(body);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return {'0': body};
  }

  /// 获取账号收藏夹目录。
  Future<List<FavoriteFolder>> getFavoriteFolders(String uid) async {
    final map = await _postFolderApi(
      act: 'list_folder',
      output: '12',
      params: {'uid': uid, 'page': '1'},
    );
    return parseFavoriteFolders(map);
  }

  Future<String?> createFavoriteFolder(
    String name, {
    bool setDefault = false,
  }) async {
    final map = await _postFolderApi(
      act: 'new_folder',
      output: '14',
      params: {'name': name, 'opt': setDefault ? '0' : '1'},
    );
    return map['0']?.toString();
  }

  Future<String?> renameFavoriteFolder(
    String folderId,
    String newName, {
    bool isDefault = false,
  }) async {
    final map = await _postFolderApi(
      act: 'modify_folder',
      output: '14',
      params: {
        'folder': folderId,
        'name': newName,
        'opt': isDefault ? '0' : '1',
      },
    );
    return map['0']?.toString();
  }

  Future<String?> deleteFavoriteFolder(String folderId) async {
    final map = await _postFolderApi(
      act: 'del_folder',
      output: '14',
      params: {'folder': folderId},
    );
    return map['0']?.toString();
  }

  Future<String?> addTopicToFolder(int tid, {String? folderId}) async {
    final params = <String, String>{'tid': '$tid', 'pid': '0'};
    if (folderId != null) params['folder'] = folderId;
    final map = await _postFolderApi(
      act: 'add',
      output: '12',
      params: params,
    );
    return map['0']?.toString();
  }

  Future<String?> removeTopicFromFolder(int tid, String folderId) async {
    final map = await _postFolderApi(
      act: 'del',
      output: '14',
      params: {'folder': folderId, 'del': '$tid'},
    );
    return map['0']?.toString();
  }

  Future<String?> addFavouriteTopic(int tid) async {
    final response = await _dio.post<Map<String, dynamic>>(
      'nuke.php?__lib=topic_favor&__output=8&__act=topic_favor&action=add&tid=$tid',
    );
    return response.data?['0']?.toString();
  }

  Future<String?> deleteFavouriteTopic(int tid, int page) async {
    final response = await _dio.post<Map<String, dynamic>>(
      'nuke.php',
      data:
          '__output=8&__lib=topic_favor&__act=topic_favor&action=del&page=$page&tidarray=$tid',
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    return response.data?['0']?.toString();
  }

  Future<TopicDetailData> getTopicDetail(
    int tid,
    int page, {
    int? authorId,
    bool forceRefresh = false,
  }) async {
    final key = _detailCacheKey(tid, page, authorId);
    if (!forceRefresh) {
      final cached = getCachedTopicDetail(tid, page, authorId: authorId);
      if (cached != null) return cached;
      final existing = _inFlightDetails[key];
      if (existing != null) return existing;
    } else {
      _detailCache.remove(key);
    }

    final query =
        'tid=$tid&page=$page${authorId == null ? '' : '&authorid=$authorId'}';
    final future = _fetchTopicDetailWithFallback(
      query,
      tid: tid,
      page: page,
      authorId: authorId,
    ).then((data) {
      _putCachedTopicDetail(tid, page, authorId, data);
      return data;
    });

    _inFlightDetails[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightDetails[key], future)) {
        _inFlightDetails.remove(key);
      }
    }
  }

  Future<TopicDetailData> getTopicByPid(int pid) async {
    return _fetchTopicDetailWithFallback('pid=$pid', pid: pid, page: 1);
  }

  Future<TopicDetailData> _fetchTopicDetailWithFallback(
    String baseQuery, {
    int? tid,
    int? pid,
    int? authorId,
    required int page,
  }) async {
    Object? firstError;
    Object? lastError;
    StackTrace? firstStack;
    final truncatedBodies = <String>[];

    bool shouldCloseConnection(Object? err) {
      if (err is DioException) {
        return err.error is IOException ||
            err.type == DioExceptionType.connectionError ||
            err.type == DioExceptionType.receiveTimeout;
      }
      return err is IOException;
    }

    for (var i = 0; i < _TopicFetchStrategy.values.length; i++) {
      final strategy = _TopicFetchStrategy.values[i];
      try {
        if (strategy == _TopicFetchStrategy.appSignedHtml) {
          return await _fetchByAppSignedHtml(
            tid: tid,
            pid: pid,
            authorId: authorId,
            page: page,
          );
        }

        if (strategy == _TopicFetchStrategy.desktopHtml) {
          final htmlResp = await _dio.get<String>(
            'read.php?$baseQuery',
            options: Options(
              headers: {
                if (shouldCloseConnection(lastError)) 'Connection': 'close',
                'User-Agent': UserAgentPreset.desktop.userAgent,
              },
              extra: const {NgaDioConfigurator.textResponseKey: true},
            ),
          );
          final parsedHtml = await _parseTopicHtmlOffMainThread(
            htmlResp.data ?? '',
            tid: tid,
            page: page,
          );
          if (parsedHtml == null) {
            throw const FormatException('HTML 网页解析未提取到有效楼层');
          }
          AppLogger.instance.info(
            'TopicRepo',
            '帖子详情通过桌面网页 HTML 兜底加载成功 ($baseQuery)',
          );
          return parsedHtml;
        }

        final path = switch (strategy) {
          _TopicFetchStrategy.verboseJson => 'read.php?__output=11&$baseQuery',
          _TopicFetchStrategy.guestNoCookie => 'read.php?__output=8&$baseQuery',
          _ => 'read.php?$baseQuery',
        };
        final headers = <String, dynamic>{};
        if (i > 0 && shouldCloseConnection(lastError)) {
          headers['Connection'] = 'close';
        }
        if (strategy == _TopicFetchStrategy.verboseJson) {
          headers['User-Agent'] = UserAgentPreset.windowsPhone.userAgent;
        }
        final extra = strategy == _TopicFetchStrategy.guestNoCookie
            ? const {NgaDioConfigurator.skipLoginCookieKey: true}
            : null;
        final response = await _dio.get<Map<String, dynamic>>(
          path,
          options: (headers.isEmpty && extra == null)
              ? null
              : Options(headers: headers.isEmpty ? null : headers, extra: extra),
        );
        final data = response.data;
        if (data == null) throw const FormatException('响应体为空');
        final parsed = TopicDetailData.fromJson(data);
        if (i > 0) {
          AppLogger.instance.info(
            'TopicRepo',
            '帖子详情通过备用策略 ${strategy.name} 加载成功 ($baseQuery)',
          );
        }
        return parsed;
      } catch (err, st) {
        if (strategy != _TopicFetchStrategy.guestNoCookie &&
            strategy != _TopicFetchStrategy.desktopHtml &&
            NgaDioConfigurator.isExplicitServerError(err)) {
          rethrow;
        }
        if (err is NgaDioException &&
            err.isTruncated &&
            err.partialRawBody != null &&
            err.partialRawBody!.isNotEmpty) {
          truncatedBodies.add(err.partialRawBody!);
        }
        firstError ??= err;
        lastError = err;
        firstStack ??= st;
        AppLogger.instance.warn(
          'TopicRepo',
          '策略 ${strategy.name} 获取失败 ($baseQuery)',
          detail: '$err',
        );
        debugPrint('TopicDetail fallback ${strategy.name} failed: $err');
      }
    }

    TopicDetailData? bestRecovered;
    var bestScore = -1;
    for (final raw in truncatedBodies) {
      final map = code_utils.recoverTruncatedJsonMap(raw);
      if (map == null) continue;
      final payloadRaw = map['data'];
      final payload = payloadRaw is Map
          ? Map<String, dynamic>.from(payloadRaw)
          : map;
      payload['__nga_partial_truncated'] = true;
      try {
        final candidate = TopicDetailData.fromJson(payload);
        if (candidate.replyList.isEmpty) continue;
        final contentChars = candidate.replyList.values.fold<int>(
          0,
          (sum, r) => sum + r.content.length,
        );
        final score = candidate.replyList.length * 100000 + contentChars;
        if (score > bestScore) {
          bestScore = score;
          bestRecovered = candidate;
        }
      } catch (_) {}
    }

    if (bestRecovered != null) {
      AppLogger.instance.warn(
        'TopicRepo',
        '服务端截断响应已自动恢复 ${bestRecovered.replyList.length} 条已收楼层 ($baseQuery)',
      );
      return bestRecovered;
    }

    AppLogger.instance.error(
      'TopicRepo',
      '帖子详情全部策略均失败 ($baseQuery)',
      detail: '$firstError',
    );
    Error.throwWithStackTrace(firstError!, firstStack!);
  }

  /// 官方 App 签名通道：`POST https://ngabbs.com/read.php` + `__output=17`。
  ///
  /// 返回 UTF-8 HTML 包装，避免旧网页 JSON 被服务端截断导致的反复重试。
  Future<TopicDetailData> _fetchByAppSignedHtml({
    int? tid,
    int? pid,
    int? authorId,
    required int page,
  }) async {
    final user = await _loadDefaultUser?.call();
    final fields = NgaAppSigner.buildSignedFields(
      params: {
        'tid': tid?.toString() ?? '',
        'pid': pid?.toString() ?? '',
        'topid': '',
        'authorid': authorId?.toString() ?? '',
        'opt': '',
        'page': '$page',
        '__localres': '1',
      },
      accessUid: user?.uid ?? '',
      accessToken: user?.cid ?? '',
      signParams: '',
      output: '17',
    );

    final resp = await _dio.post<List<int>>(
      '${NgaAppSigner.appApiBaseUrl}/read.php',
      data: NgaAppSigner.encodeFormBody(fields),
      options: Options(
        headers: NgaAppSigner.buildSignedHeaders(),
        contentType: 'application/x-www-form-urlencoded;charset=UTF-8',
        sendTimeout: primaryChannelTimeout,
        receiveTimeout: primaryChannelTimeout,
        validateStatus: (s) => s != null && s < 500,
        extra: const {NgaDioConfigurator.rawResponseKey: true},
      ),
    );

    final raw = resp.data;
    final outcome = await TopicParseWorker.instance.parseAppSignedBytes(
      raw is List<int> ? raw : const <int>[],
      tid: tid,
      page: page,
      pid: pid,
      statusCode: resp.statusCode ?? 0,
    );
    if (outcome.serverErrorMessage != null) {
      final text = outcome.serverErrorMessage!;
      throw NgaDioException(
        requestOptions: resp.requestOptions,
        response: resp,
        error: text,
        message: text,
        kind: NgaDioErrorKind.serverError,
      );
    }
    if (outcome.data != null) {
      AppLogger.instance.info(
        'TopicRepo',
        '帖子详情通过官方 App 通道加载成功 (tid=$tid, pid=$pid, page=$page)',
      );
      return outcome.data!;
    }
    throw FormatException(
      outcome.formatErrorMessage ?? '官方 App 通道返回空内容',
    );
  }


  Future<List<TopicTag>> getTopicTagList(int fid) async {
    final response = await _dio.get<Map<String, dynamic>>(
      'nuke.php?fid=$fid&__output=8&__lib=topic_key&__act=get',
    );
    final raw = response.data?['0'];
    if (raw is! Map && raw is! List) return const [];
    final tagMap = asJsonIndexedMap(raw, 'TopicRepository.tags');
    final list = <TopicTag>[];
    tagMap.forEach((k, v) {
      final id = int.tryParse(k);
      if (id == null) return;
      String? content;
      if (v is Map) {
        content = (v['0'] ?? v[0])?.toString();
      } else if (v is List && v.isNotEmpty) {
        content = v[0]?.toString();
      } else if (v is String) {
        content = v;
      }
      if (content != null && content.isNotEmpty) {
        list.add((id: id, content: content));
      }
    });
    return list;
  }

  Future<String?> getAuthCode(int? fid, int? tid, String action) async {
    final response = await _dio.get<Map<String, dynamic>>(
      'post.php?__output=8&fid=$fid${tid != null ? '&tid=$tid' : ''}&action=$action',
    );
    return response.data?['auth']?.toString();
  }

  Future<Map<String, dynamic>> uploadAttachment(
    int? fid,
    String? authCode,
    String filePath,
  ) async {
    final fileName = p.basename(filePath);
    final formData = FormData.fromMap({
      'attachment_file1': await MultipartFile.fromFile(
        filePath,
        filename: fileName,
      ),
      'attachment_file1_url_utf8_name': fileName,
      'fid': '$fid',
      'auth': authCode,
      'func': 'upload',
      '__output': '11',
      'attachment_file1_auto_size': '',
      'attachment_file1_watermark': '',
      'attachment_file1_dscp': '',
      'attachment_file1_img': '1',
      'origin_domain': 'bbs.nga.cn',
      'noprefix': '',
    });
    final response = await _dio.post<Map<String, dynamic>>(
      'https://img8.nga.cn/attach.php',
      data: formData,
    );
    return response.data ?? const {};
  }

  Future<String> createTopic({
    required int fid,
    required String subject,
    required String content,
    bool isAnonymous = false,
    String attachments = '',
    String attachmentsCheck = '',
  }) {
    final postData =
        'step=2'
        '&post_content=${code_utils.urlEncodeGbk(content)}'
        '&action=new'
        '&post_subject=${code_utils.urlEncodeGbk(subject)}'
        '&fid=$fid${isAnonymous ? '&anony=1' : ''}'
        '${attachments.isNotEmpty ? '&attachments=${Uri.encodeQueryComponent(attachments)}' : ''}'
        '${attachmentsCheck.isNotEmpty ? '&attachments_check=${Uri.encodeQueryComponent(attachmentsCheck)}' : ''}';
    return _submitPostForm(postData);
  }

  Future<String> createReply({
    required int tid,
    required int fid,
    String subject = '',
    required String content,
    bool isAnonymous = false,
    String attachments = '',
    String attachmentsCheck = '',
  }) async {
    final postData =
        'step=2'
        '&post_content=${code_utils.urlEncodeGbk(content)}'
        '&tid=$tid'
        '&action=reply'
        '&post_subject=${code_utils.urlEncodeGbk(subject)}'
        '&fid=$fid${isAnonymous ? '&anony=1' : ''}'
        '${attachments.isNotEmpty ? '&attachments=${Uri.encodeQueryComponent(attachments)}' : ''}'
        '${attachmentsCheck.isNotEmpty ? '&attachments_check=${Uri.encodeQueryComponent(attachmentsCheck)}' : ''}';
    final result = await _submitPostForm(postData);
    invalidateTopicDetailCache(tid);
    return result;
  }

  Future<String> _submitPostForm(String postData) async {
    final response = await _dio.post<String>(
      'post.php',
      data: postData,
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final result = parsePostResultHtml(response.data ?? '');
    if (result.isError) {
      throw DioException(
        requestOptions: response.requestOptions,
        response: response,
        error: result.message,
      );
    }
    return result.message;
  }

  static final _msgInfoPattern = RegExp(
    r'<!--msginfostart-->([\s\S]*?)<!--msginfoend-->',
    caseSensitive: false,
  );
  static final _msgCodePattern = RegExp(
    r'<!--msgcodestart-->\s*(-?\d+)\s*<!--msgcodeend-->',
    caseSensitive: false,
  );
  static final _spanMessagePattern = RegExp(
    r'<span[^>]*>&gt;</span>\s*([\s\S]*?)<br\s*/?>',
    caseSensitive: false,
  );
  static final _titlePattern = RegExp(
    r'<title>([\s\S]*?)</title>',
    caseSensitive: false,
  );
  static final _titleSuccessPattern = RegExp(
    r'(?<![未不没无非])(发[贴帖]完毕|发表成功|修改完毕|回复成功|操作成功)',
  );
  static final _htmlTagPattern = RegExp(r'<!--[\s\S]*?-->|<[^>]+>');

  static ({bool isError, String message}) parsePostResultHtml(String html) {
    String? clean(String? raw) {
      if (raw == null) return null;
      final s = code_utils
          .unescapeHtml(raw.replaceAll(_htmlTagPattern, ''))
          .trim();
      return s.isEmpty ? null : s;
    }

    final msgInfo = clean(_msgInfoPattern.firstMatch(html)?.group(1));
    final spanMsg = clean(_spanMessagePattern.firstMatch(html)?.group(1));
    final titleMsg = clean(_titlePattern.firstMatch(html)?.group(1));
    final message = msgInfo ?? spanMsg ?? titleMsg;
    if (message == null) return (isError: true, message: '发帖失败');
    final code = _msgCodePattern.firstMatch(html)?.group(1);
    final hasErrorPrefix = html.contains('(ERROR:');
    final hasVerifiedSuccess = msgInfo != null || code == '0';
    final unverified =
        !hasVerifiedSuccess && !_titleSuccessPattern.hasMatch(message);
    final isError =
        hasErrorPrefix || (code != null && code != '0') || unverified;
    return (isError: isError, message: message);
  }

  /// 提交帖子投票（官方 App 签名通道）。`code == 0` 视为成功。
  Future<bool> submitVote(int tid, List<String> voteIds) async {
    if (voteIds.isEmpty) return false;
    final user = await _loadDefaultUser?.call();
    final voteIdStr = voteIds.join(',');
    final fields = NgaAppSigner.buildSignedFields(
      params: {
        'raw': '3',
        'tid': '$tid',
        'voteid': voteIdStr,
      },
      accessUid: user?.uid ?? '',
      accessToken: user?.cid ?? '',
      signParams: '$tid$voteIdStr',
      output: '12',
    );
    final resp = await _dio.post<List<int>>(
      '${NgaAppSigner.appApiBaseUrl}/app_api.php?__lib=subject&__act=vote',
      data: NgaAppSigner.encodeFormBody(fields),
      options: Options(
        headers: NgaAppSigner.buildSignedHeaders(),
        contentType: 'application/x-www-form-urlencoded;charset=UTF-8',
        sendTimeout: primaryChannelTimeout,
        receiveTimeout: primaryChannelTimeout,
        validateStatus: (s) => s != null && s < 500,
        extra: const {NgaDioConfigurator.rawResponseKey: true},
      ),
    );
    final raw = resp.data ?? const <int>[];
    final body = utf8.decode(raw, allowMalformed: true);
    if (body.trim().isEmpty) return false;
    try {
      final decoded = json.decode(body);
      if (decoded is Map) {
        final code = decoded['code']?.toString();
        if (code != null) return code == '0';
        final err = decoded['error']?.toString();
        if (err != null) return int.tryParse(err) == 0;
      }
      if (decoded is List && decoded.isNotEmpty) {
        return decoded.first?.toString() == '0';
      }
    } catch (_) {}
    return body.contains('"code":0') || body.contains("'code':0");
  }

  Future<ToggleLikeReaction> likeReply(int tid, int pid) =>
      _recommendReply(tid, pid, 1);

  Future<ToggleLikeReaction> dislikeReply(int tid, int pid) =>
      _recommendReply(tid, pid, -1);

  Future<ToggleLikeReaction> _recommendReply(int tid, int pid, int value) async {
    final response = await _dio.post<Map<String, dynamic>>(
      'nuke.php',
      data:
          '__output=8&__lib=topic_recommend&__act=add&raw=3&pid=$pid&value=$value&tid=$tid',
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    return ToggleLikeReaction.fromJson(response.data ?? const {});
  }

  static bool _isEmptySearchMessage(Object error) {
    if (!NgaDioConfigurator.isExplicitServerError(error)) return false;
    final msg = error.toString();
    return msg.contains('没有符合条件') ||
        msg.contains('没有找到') ||
        msg.contains('未找到');
  }

  static String buildSearchQueryPath({
    required String keyword,
    int? fid,
    int type = 0,
    bool content = false,
    int page = 1,
    String? fidGroup,
  }) {
    final encodedKey = Uri.encodeQueryComponent(keyword);
    final buffer = StringBuffer(
      'thread.php?__output=8&__inchst=UTF8&key=$encodedKey&page=$page',
    );
    if (fid != null) {
      if (type == 1) {
        buffer.write('&stid=$fid');
      } else {
        buffer.write('&fid=$fid');
        if (fid < 0 && (fidGroup == null || fidGroup.isEmpty)) {
          buffer.write('&fidgroup=user');
        }
      }
    }
    if (fidGroup != null && fidGroup.isNotEmpty) {
      buffer.write('&fidgroup=$fidGroup');
    }
    if (content) {
      buffer.write('&content=1');
    }
    return buffer.toString();
  }

  Future<TopicListData> _searchSingleScope({
    required String keyword,
    int? fid,
    int type = 0,
    bool content = false,
    int page = 1,
    String? fidGroup,
  }) async {
    final path = buildSearchQueryPath(
      keyword: keyword,
      fid: fid,
      type: type,
      content: content,
      page: page,
      fidGroup: fidGroup,
    );
    try {
      final response = await _dio.get<Map<String, dynamic>>(path);
      return TopicListData.fromJson(response.data ?? const {}, page);
    } on DioException catch (e) {
      if (_isEmptySearchMessage(e)) {
        return TopicListData.fromJson(const {}, page);
      }
      rethrow;
    }
  }

  static TopicListData _mergeSearchScopes(
    TopicListData official,
    TopicListData user,
  ) {
    final seenTids = <int>{};
    final seenFallbackKeys = <String>{};
    final merged = <Topic>[];

    void addAll(List<Topic> items) {
      for (final t in items) {
        final tid = t.tid;
        if (tid != null) {
          if (!seenTids.add(tid)) continue;
        } else {
          final key = '${t.subject}|${t.author}|${t.postDate}';
          if (!seenFallbackKeys.add(key)) continue;
        }
        merged.add(t);
      }
    }

    addAll(official.topics);
    addAll(user.topics);

    merged.sort((a, b) {
      final ta = a.lastPost ?? a.postDate ?? 0;
      final tb = b.lastPost ?? b.postDate ?? 0;
      return tb.compareTo(ta);
    });

    final rowsA = official.rows ?? official.topics.length;
    final rowsB = user.rows ?? user.topics.length;
    final effectiveRows = rowsA >= rowsB ? rowsA : rowsB;
    final topicRows = official.topicRows > 0
        ? official.topicRows
        : (user.topicRows > 0 ? user.topicRows : 35);
    final rRows = official.rRows > 0
        ? official.rRows
        : (user.rRows > 0 ? user.rRows : 20);

    return TopicListData(
      forum: official.forum,
      rows: merged.isEmpty ? 0 : effectiveRows,
      topics: merged,
      currentRows: merged.length,
      topicRows: topicRows,
      rRows: rRows,
    );
  }

  Future<TopicListData> searchTopic({
    required String keyword,
    int? fid,
    int type = 0,
    bool content = false,
    int page = 1,
  }) async {
    if (fid != null) {
      return _searchSingleScope(
        keyword: keyword,
        fid: fid,
        type: type,
        content: content,
        page: page,
      );
    }

    // 全站搜索：NGA 默认只查非用户版（fid > 0），需并发补查 fidgroup=user（用户版，fid < 0）后合并去重。
    Object? officialErr;
    Object? userErr;
    TopicListData? officialData;
    TopicListData? userData;

    await Future.wait([
      _searchSingleScope(
        keyword: keyword,
        content: content,
        page: page,
      ).then((v) {
        officialData = v;
      }).catchError((Object e) {
        officialErr = e;
      }),
      _searchSingleScope(
        keyword: keyword,
        content: content,
        page: page,
        fidGroup: 'user',
      ).then((v) {
        userData = v;
      }).catchError((Object e) {
        userErr = e;
      }),
    ]);

    if (officialData == null && userData == null) {
      throw officialErr ?? userErr!;
    }
    return _mergeSearchScopes(
      officialData ?? TopicListData.fromJson(const {}, page),
      userData ?? TopicListData.fromJson(const {}, page),
    );
  }

  Future<int> insertTopicHistory(TopicHistory history) async {
    final finder = Finder(
      limit: 1,
      filter: Filter.equals('tid', history.tid),
      sortOrders: [SortOrder('time', false)],
    );
    final record = await _historyStore.query(finder: finder).getSnapshot(database);
    if (record != null) {
      await _historyStore.record(record.key).update(database, history.toJson());
      return record.key;
    }
    return _historyStore.add(database, history.toJson());
  }

  Future<List<TopicHistory>> getTopicHistories({int limit = 100}) async {
    final results = await _historyStore.find(
      database,
      finder: Finder(limit: limit, sortOrders: [SortOrder('time', false)]),
    );
    return results
        .map((r) => TopicHistory.fromJson(r.value as Map, id: r.key))
        .toList();
  }

  Future<Set<int>> getHistoryTopicIds() async {
    final records = await _historyStore.find(database);
    return {
      for (final r in records)
        if (r.value['tid'] is int) r.value['tid'] as int,
    };
  }

  Future<void> deleteHistoryById(int id) => _historyStore.record(id).delete(database);

  Future<int> deleteAllHistory() => _historyStore.delete(database);

  /// 从备份全量替换 NGA 浏览历史（按 tid 去重）。
  Future<void> replaceAllHistories(List<TopicHistory> histories) async {
    final seen = <int>{};
    final deduped = <TopicHistory>[];
    for (final h in histories) {
      if (seen.add(h.tid)) deduped.add(h);
    }
    await database.transaction((tx) async {
      await _historyStore.delete(tx);
      for (final h in deduped) {
        await _historyStore.add(tx, h.toJson());
      }
    });
  }
}
