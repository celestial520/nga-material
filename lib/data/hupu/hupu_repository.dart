import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/app_logger.dart';
import '../core/topic_parse_worker.dart';
import '../sources/forum_source.dart';
import 'hupu_models.dart';
import 'hupu_parser.dart';

class _CachedHupuDetail {
  const _CachedHupuDetail(this.data, this.cachedAt);

  final HupuTopicDetail data;
  final DateTime cachedAt;
}

/// 虎扑公开接口与移动端 SSR 仓库（完全独立于 NGA Cookie，内置第 1 页 LRU 热缓存与点击预取合并）。
class HupuRepository {
  HupuRepository(this._dio);

  final Dio _dio;

  static const int _maxDetailCacheEntries = 20;
  static const Duration _detailCacheTtl = Duration(seconds: 90);

  final LinkedHashMap<String, _CachedHupuDetail> _detailCache =
      LinkedHashMap<String, _CachedHupuDetail>();
  final Map<String, Future<HupuTopicDetail>> _inFlightDetails = {};

  static const String mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static const String desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  /// 创建虎扑专用 Dio，并通过严格域名白名单仅向 `*.hupu.com` 注入虎扑 Cookie。
  static Dio createDefaultDio({String? Function()? cookieProvider}) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 12),
        sendTimeout: const Duration(seconds: 10),
        headers: const {
          'User-Agent': mobileUserAgent,
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
        },
        followRedirects: true,
        maxRedirects: 5,
      ),
    );
    if (cookieProvider != null) {
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (isHupuHost(options.uri.host)) {
              final cookie = cookieProvider()?.trim();
              if (cookie != null && cookie.isNotEmpty) {
                options.headers['Cookie'] = cookie;
              }
            }
            handler.next(options);
          },
        ),
      );
    }
    return dio;
  }

  static String _detailCacheKey(String tid, int page) => '${tid.trim()}:$page';

  /// 同步读取未过期的内存缓存（支持任意页码，供详情页 0ms 秒开）。
  HupuTopicDetail? getCachedTopicDetail(String tid, {int page = 1}) {
    final key = _detailCacheKey(tid, page);
    final entry = _detailCache[key];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) > _detailCacheTtl) {
      _detailCache.remove(key);
      return null;
    }
    // 刷新 LRU 热度
    _detailCache.remove(key);
    _detailCache[key] = entry;
    return entry.data;
  }

  void _storeDetailCache(String tid, int page, HupuTopicDetail data) {
    final key = _detailCacheKey(tid, page);
    _detailCache.remove(key);
    _detailCache[key] = _CachedHupuDetail(data, DateTime.now());
    while (_detailCache.length > _maxDetailCacheEntries) {
      _detailCache.remove(_detailCache.keys.first);
    }
  }

  /// 清理某篇帖子全部已缓存页码或清空全部详情缓存。
  void invalidateTopicDetailCache([String? tid]) {
    if (tid == null) {
      _detailCache.clear();
      return;
    }
    final prefix = '${tid.trim()}:';
    _detailCache.removeWhere((k, _) => k.startsWith(prefix));
  }

  /// 列表点击帖子时静默预取指定页码（默认第 1 页），与进入详情页后的请求自动合并。
  void prefetchTopicDetail(String tid, {int page = 1}) {
    final cleanTid = tid.trim();
    if (cleanTid.isEmpty) return;
    if (getCachedTopicDetail(cleanTid, page: page) != null) return;
    final key = _detailCacheKey(cleanTid, page);
    if (_inFlightDetails.containsKey(key)) return;
    unawaited(
      fetchTopicDetail(cleanTid, page: page).then<void>((_) {}, onError: (_) {}),
    );
  }

  /// 尝试拉取已登录虎扑账号的云端关注版块列表（需已持有有效虎扑 Cookie）。
  Future<List<HupuBoard>> fetchFollowedBoards() async {
    const endpoints = <({String url, String userAgent})>[
      (url: 'https://bbs.hupu.com/api/v2/nav', userAgent: desktopUserAgent),
      (url: 'https://bbs.hupu.com/all-gambia', userAgent: desktopUserAgent),
      (url: 'https://m.hupu.com/bbs', userAgent: mobileUserAgent),
    ];

    for (final ep in endpoints) {
      try {
        final raw = await _getString(ep.url, userAgent: ep.userAgent);
        final boards = HupuParser.parseFollowedBoards(raw);
        if (boards.isNotEmpty) {
          return boards;
        }
      } catch (e) {
        AppLogger.instance.warn(
          'HupuRepository',
          '拉取虎扑关注版块 (${ep.url}) 失败: $e',
        );
      }
    }
    return const [];
  }

  /// 拉取虎扑实时全站版块目录并与内置已验证目录合并去重。
  Future<List<HupuBoard>> fetchAllBoardDirectory() async {
    const endpoints = <({String url, String userAgent})>[
      (url: 'https://bbs.hupu.com/api/v2/nav', userAgent: desktopUserAgent),
      (url: 'https://bbs.hupu.com/', userAgent: desktopUserAgent),
      (url: 'https://bbs.hupu.com/all-gambia', userAgent: desktopUserAgent),
    ];

    final collected = <HupuBoard>[...kHupuDefaultBoards];

    for (final ep in endpoints) {
      try {
        final raw = await _getString(ep.url, userAgent: ep.userAgent);
        collected.addAll(HupuParser.parseBoardDirectory(raw));
      } catch (e) {
        AppLogger.instance.warn(
          'HupuRepository',
          '拉取虎扑全部版块目录 (${ep.url}) 失败: $e',
        );
      }
    }

    return dedupeHupuBoards(collected, normalizeCategory: true);
  }

  /// 获取虎扑版块帖子列表（优先桌面端 UA 拉取 `bbs.hupu.com/{slug}` 完整 SSR，
  /// 避免移动端 UA 被重定向到空壳 SPA；失败自动降级 `-hot` 与 `m.hupu.com`）。
  Future<HupuTopicListPage> fetchBoardTopics(
    String slug, {
    int page = 1,
    String? boardName,
    bool sortByHot = false,
  }) async {
    final resolvedSlug = normalizeHupuBoardSlug(slug);
    if (resolvedSlug.isEmpty) {
      throw ArgumentError('虎扑版块标识不能为空');
    }

    final canHotSuffix =
        !resolvedSlug.endsWith('-hot') && !resolvedSlug.startsWith('all-');
    final primarySlug = (sortByHot && canHotSuffix)
        ? '$resolvedSlug-hot'
        : resolvedSlug;

    final attempts = <({String url, String userAgent})>[
      (
        url: page <= 1
            ? 'https://bbs.hupu.com/$primarySlug'
            : 'https://bbs.hupu.com/$primarySlug-$page',
        userAgent: desktopUserAgent,
      ),
      if (sortByHot && canHotSuffix)
        (
          url: page <= 1
              ? 'https://bbs.hupu.com/$resolvedSlug'
              : 'https://bbs.hupu.com/$resolvedSlug-$page',
          userAgent: desktopUserAgent,
        )
      else if (page <= 1 && canHotSuffix)
        (
          url: 'https://bbs.hupu.com/$resolvedSlug-hot',
          userAgent: desktopUserAgent,
        ),
      if (page <= 1)
        (
          url: 'https://m.hupu.com/bbs/$resolvedSlug',
          userAgent: mobileUserAgent,
        ),
    ];

    Object? lastError;
    for (final attempt in attempts) {
      try {
        final bytes = await _getBytes(
          attempt.url,
          userAgent: attempt.userAgent,
        );
        final parsed = await TopicParseWorker.instance.parseHupuBoardHtmlBytes(
          bytes,
          boardSlug: resolvedSlug,
          boardName: boardName,
          page: page,
        );
        if (parsed.topics.isNotEmpty) {
          return parsed;
        }
      } catch (e, st) {
        lastError = e;
        AppLogger.instance.warn(
          'HupuRepository',
          '拉取版块 $resolvedSlug (${attempt.url}) 失败: $e',
          detail: '$st',
        );
      }
    }

    if (lastError != null) {
      throw Exception('加载虎扑版块失败：$lastError');
    }
    return HupuTopicListPage(topics: const [], page: page, hasMore: false);
  }

  /// 获取虎扑帖子详情、亮评与回复列表。
  ///
  /// 支持第 1 页 90s LRU 缓存与同键在途请求去重合并；[forceRefresh] 为 true 时强制跳过缓存。
  Future<HupuTopicDetail> fetchTopicDetail(
    String tid, {
    int page = 1,
    bool forceRefresh = false,
  }) {
    final cleanTid = tid.trim();
    if (cleanTid.isEmpty) {
      return Future.error(ArgumentError('虎扑帖子 ID 不能为空'));
    }

    if (!forceRefresh) {
      final cached = getCachedTopicDetail(cleanTid, page: page);
      if (cached != null) return Future.value(cached);
    }

    final key = _detailCacheKey(cleanTid, page);
    if (!forceRefresh) {
      final existing = _inFlightDetails[key];
      if (existing != null) return existing;
    }

    final future = _fetchTopicDetailNetwork(cleanTid, page: page).then((data) {
      _storeDetailCache(cleanTid, page, data);
      return data;
    });
    _inFlightDetails[key] = future;
    future.whenComplete(() {
      if (identical(_inFlightDetails[key], future)) {
        _inFlightDetails.remove(key);
      }
    });
    return future;
  }

  Future<HupuTopicDetail> _fetchTopicDetailNetwork(
    String cleanTid, {
    required int page,
  }) async {
    Object? lastError;
    HupuTopicDetail? partialFallback;

    bool isCompleteDetail(HupuTopicDetail d) {
      if (d.replies.isNotEmpty || d.lights.isNotEmpty) return true;
      return d.contentHtml.isNotEmpty && d.repliesCount <= 0;
    }

    // 1. 优先尝试公开 v2 JSON API（字节流直接转入常驻后台 Isolate 解析）
    try {
      final res = await _dio.get<List<int>>(
        'https://bbs.hupu.com/api/v2/threads',
        queryParameters: {'tid': cleanTid, 'page': page},
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 7),
          headers: const {
            'Accept': 'application/json, text/plain, */*',
            'Referer': 'https://bbs.hupu.com/',
          },
        ),
      );
      final bytes = res.data ?? const <int>[];
      final parsed = await TopicParseWorker.instance.parseHupuThreadApiBytes(
        bytes,
        tid: cleanTid,
        page: page,
      );
      if (parsed != null) {
        if (isCompleteDetail(parsed)) return parsed;
        partialFallback ??= parsed;
      }
    } catch (e, st) {
      lastError = e;
      AppLogger.instance.warn(
        'HupuRepository',
        '虎扑 v2 API 读取 #$cleanTid 失败，降级 SSR: $e',
        detail: '$st',
      );
    }

    // 2. 降级 bbs.hupu.com 桌面端 Next.js SSR（完整含 detail.replies.list / allLightCount / puname），
    //    再兜底 m.hupu.com 移动端 SSR
    final suffix = page > 1 ? '-$page' : '';
    final fallbackAttempts = <({String url, String userAgent})>[
      (
        url: 'https://bbs.hupu.com/$cleanTid$suffix.html',
        userAgent: desktopUserAgent,
      ),
      (
        url: 'https://m.hupu.com/bbs/$cleanTid$suffix.html',
        userAgent: mobileUserAgent,
      ),
    ];
    for (final attempt in fallbackAttempts) {
      try {
        final bytes = await _getBytes(
          attempt.url,
          userAgent: attempt.userAgent,
        );
        final parsed = await TopicParseWorker.instance.parseHupuThreadHtmlBytes(
          bytes,
          tid: cleanTid,
          page: page,
        );
        if (parsed != null) {
          if (isCompleteDetail(parsed)) return parsed;
          partialFallback ??= parsed;
        }
      } catch (e, st) {
        lastError = e;
        AppLogger.instance.warn(
          'HupuRepository',
          '虎扑 SSR 读取 ${attempt.url} 失败: $e',
          detail: '$st',
        );
      }
    }

    if (partialFallback != null) {
      return partialFallback;
    }

    throw Exception(
      lastError != null
          ? '加载虎扑帖子失败：$lastError'
          : '未能解析虎扑帖子内容（可能需要网页验证或帖子已删除）',
    );
  }

  /// 虎扑关键词搜索（`bbs.hupu.com/search`，失败降级 `m.hupu.com/search`）。
  Future<HupuTopicListPage> searchTopics({
    required String keyword,
    int page = 1,
    FederatedSortMode sort = FederatedSortMode.relevance,
  }) async {
    final q = keyword.trim();
    if (q.isEmpty) {
      return HupuTopicListPage(topics: const [], page: page, hasMore: false);
    }

    final sortBy = switch (sort) {
      FederatedSortMode.relevance => 'general',
      FederatedSortMode.latest => 'createtime',
      FederatedSortMode.replies => 'replies',
    };

    final encoded = Uri.encodeQueryComponent(q);
    final urls = <String>[
      'https://bbs.hupu.com/search?q=$encoded&topicId=&sortby=$sortBy&page=$page',
      'https://m.hupu.com/search?q=$encoded&page=$page',
    ];

    Object? lastError;
    for (final url in urls) {
      try {
        final bytes = await _getBytes(url);
        final parsed = await TopicParseWorker.instance.parseHupuSearchHtmlBytes(
          bytes,
          page: page,
        );
        if (parsed.topics.isNotEmpty) {
          return parsed;
        }
      } catch (e, st) {
        lastError = e;
        AppLogger.instance.warn(
          'HupuRepository',
          '虎扑搜索 $url 失败: $e',
          detail: '$st',
        );
      }
    }

    if (lastError != null) {
      throw Exception('虎扑搜索失败：$lastError');
    }
    return HupuTopicListPage(topics: const [], page: page, hasMore: false);
  }

  /// 点亮虎扑回复（若接口触发虎扑风控/CSRF 校验，自动返回 `needsWebFallback: true` 供界面引导至网页版）。
  Future<HupuActionResult> lightReply({
    required String tid,
    required String pid,
  }) async {
    final cleanTid = tid.trim();
    final cleanPid = pid.trim();
    if (cleanTid.isEmpty || cleanPid.isEmpty) {
      return const HupuActionResult(success: false, message: '参数无效，无法点亮');
    }

    try {
      final res = await _dio.post<dynamic>(
        'https://bbs.hupu.com/api/v2/threads/light',
        data: {'tid': cleanTid, 'pid': cleanPid},
        options: Options(
          responseType: ResponseType.plain,
          contentType: Headers.formUrlEncodedContentType,
          headers: {
            'Accept': 'application/json, text/plain, */*',
            'Origin': 'https://bbs.hupu.com',
            'Referer': 'https://bbs.hupu.com/$cleanTid.html',
            'X-Requested-With': 'XMLHttpRequest',
          },
          validateStatus: (code) => code != null && code < 500,
        ),
      );
      return _parseActionResponse(
        res.statusCode ?? 0,
        res.data?.toString() ?? '',
        successMessage: '已点亮',
        actionLabel: '点亮',
      );
    } catch (e) {
      AppLogger.instance.warn(
        'HupuRepository',
        '虎扑点亮 #$cleanTid/$cleanPid 异常: $e',
      );
      return const HupuActionResult(
        success: false,
        message: '虎扑点亮接口受限，可前往网页版完成操作',
        needsWebFallback: true,
      );
    }
  }

  /// 回复虎扑帖子或引用楼层（若触发风控/签名校验，自动返回 `needsWebFallback: true`）。
  Future<HupuActionResult> postReply({
    required String tid,
    required String content,
    String? quotePid,
  }) async {
    final cleanTid = tid.trim();
    final cleanContent = content.trim();
    if (cleanTid.isEmpty || cleanContent.isEmpty) {
      return const HupuActionResult(success: false, message: '回复内容不能为空');
    }

    try {
      final res = await _dio.post<dynamic>(
        'https://bbs.hupu.com/api/v2/threads/reply',
        data: {
          'tid': cleanTid,
          'content': cleanContent,
          if (quotePid != null && quotePid.trim().isNotEmpty)
            'quotePid': quotePid.trim(),
        },
        options: Options(
          responseType: ResponseType.plain,
          contentType: Headers.formUrlEncodedContentType,
          headers: {
            'Accept': 'application/json, text/plain, */*',
            'Origin': 'https://bbs.hupu.com',
            'Referer': 'https://bbs.hupu.com/$cleanTid.html',
            'X-Requested-With': 'XMLHttpRequest',
          },
          validateStatus: (code) => code != null && code < 500,
        ),
      );
      final parsed = _parseActionResponse(
        res.statusCode ?? 0,
        res.data?.toString() ?? '',
        successMessage: '回复已发送',
        actionLabel: '回复',
      );
      if (parsed.success) {
        invalidateTopicDetailCache(cleanTid);
      }
      return parsed;
    } catch (e) {
      AppLogger.instance.warn(
        'HupuRepository',
        '虎扑回复 #$cleanTid 异常: $e',
      );
      return const HupuActionResult(
        success: false,
        message: '虎扑回复接口受限，已保留草稿，可前往网页版提交',
        needsWebFallback: true,
      );
    }
  }

  HupuActionResult _parseActionResponse(
    int statusCode,
    String raw, {
    required String successMessage,
    required String actionLabel,
  }) {
    if (statusCode == 401 || statusCode == 403) {
      return HupuActionResult(
        success: false,
        message: '虎扑登录态已失效或触发风控，建议重新登录或前往网页版$actionLabel',
        needsWebFallback: true,
      );
    }

    final trimmed = raw.trim();
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          final status = decoded['status'];
          final code = decoded['code'];
          final result = decoded['result'];
          final msg = (decoded['msg'] ?? decoded['message'] ?? '')
              .toString()
              .trim();
          final hasExplicitFailure =
              result == 0 ||
              result == false ||
              (code != null &&
                  code != 0 &&
                  code != 200 &&
                  code != '0' &&
                  code != '200');
          final isOk =
              !hasExplicitFailure &&
              (status == 200 ||
                  status == '200' ||
                  code == 0 ||
                  code == 200 ||
                  code == '0' ||
                  code == '200' ||
                  result == 1 ||
                  result == true);
          if (isOk) {
            return HupuActionResult(
              success: true,
              message: msg.isNotEmpty ? msg : successMessage,
            );
          }
          return HupuActionResult(
            success: false,
            message: msg.isNotEmpty ? msg : '虎扑$actionLabel未通过接口校验，可前往网页版完成',
            needsWebFallback: true,
          );
        }
      } catch (_) {}
    }

    return HupuActionResult(
      success: false,
      message: '虎扑$actionLabel需要网页验证，可前往网页版完成',
      needsWebFallback: true,
    );
  }

  Future<String> _getString(String url, {String? userAgent}) async {
    final res = await _dio.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: userAgent != null ? {'User-Agent': userAgent} : null,
      ),
    );
    return res.data ?? '';
  }

  Future<List<int>> _getBytes(String url, {String? userAgent}) async {
    final res = await _dio.get<List<int>>(
      url,
      options: Options(
        responseType: ResponseType.bytes,
        headers: userAgent != null ? {'User-Agent': userAgent} : null,
      ),
    );
    return res.data ?? const <int>[];
  }
}
