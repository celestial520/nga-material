import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/app_logger.dart';
import '../sources/forum_source.dart';
import 'hupu_models.dart';
import 'hupu_parser.dart';

/// 虎扑公开接口与移动端 SSR 仓库（完全独立于 NGA Cookie，免登录只读浏览）。
class HupuRepository {
  HupuRepository(this._dio);

  final Dio _dio;

  static const String mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36';

  static Dio createDefaultDio() {
    return Dio(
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
  }

  /// 获取虎扑版块帖子列表（优先 `bbs.hupu.com/{slug}` SSR，失败自动降级 `m.hupu.com`）。
  Future<HupuTopicListPage> fetchBoardTopics(
    String slug, {
    int page = 1,
    String? boardName,
  }) async {
    final cleanSlug = slug.trim();
    if (cleanSlug.isEmpty) {
      throw ArgumentError('虎扑版块标识不能为空');
    }

    final urls = <String>[
      page <= 1
          ? 'https://bbs.hupu.com/$cleanSlug'
          : 'https://bbs.hupu.com/$cleanSlug-$page',
      if (page <= 1) 'https://m.hupu.com/bbs/$cleanSlug',
    ];

    Object? lastError;
    for (final url in urls) {
      try {
        final html = await _getString(url);
        final parsed = HupuParser.parseBoardTopics(
          html,
          boardSlug: cleanSlug,
          boardName: boardName,
          page: page,
        );
        if (parsed.topics.isNotEmpty) {
          return parsed;
        }
      } catch (e, st) {
        lastError = e;
        AppLogger.instance.warn('HupuRepository', '拉取版块 $cleanSlug ($url) 失败: $e', detail: '$st');
      }
    }

    if (lastError != null) {
      throw Exception('加载虎扑版块失败：$lastError');
    }
    return HupuTopicListPage(topics: const [], page: page, hasMore: false);
  }

  /// 获取虎扑帖子详情、亮评与回复列表。
  ///
  /// 多路降级链路：
  /// 1. `https://bbs.hupu.com/api/v2/threads?tid={tid}&page={page}` JSON API
  /// 2. `https://m.hupu.com/bbs/{tid}[-{page}].html` 移动端 SSR (`__NEXT_DATA__`)
  /// 3. `https://bbs.hupu.com/{tid}[-{page}].html` 桌面/移动 SSR 兜底
  Future<HupuTopicDetail> fetchTopicDetail(
    String tid, {
    int page = 1,
  }) async {
    final cleanTid = tid.trim();
    if (cleanTid.isEmpty) {
      throw ArgumentError('虎扑帖子 ID 不能为空');
    }

    Object? lastError;

    // 1. 优先尝试公开 v2 JSON API
    try {
      final res = await _dio.get<dynamic>(
        'https://bbs.hupu.com/api/v2/threads',
        queryParameters: {'tid': cleanTid, 'page': page},
        options: Options(
          responseType: ResponseType.plain,
          headers: const {
            'Accept': 'application/json, text/plain, */*',
            'Referer': 'https://m.hupu.com/',
          },
        ),
      );
      final raw = res.data?.toString() ?? '';
      if (raw.trim().startsWith('{')) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final parsed = HupuParser.parseThreadApiJson(
            decoded,
            tid: cleanTid,
            page: page,
          );
          if (parsed != null &&
              (parsed.contentHtml.isNotEmpty ||
                  parsed.replies.isNotEmpty ||
                  parsed.lights.isNotEmpty)) {
            return parsed;
          }
        }
      }
    } catch (e, st) {
      lastError = e;
      AppLogger.instance.warn('HupuRepository', '虎扑 v2 API 读取 #$cleanTid 失败，降级 SSR: $e', detail: '$st');
    }

    // 2. 降级 m.hupu.com / bbs.hupu.com SSR
    final suffix = page > 1 ? '-$page' : '';
    final fallbackUrls = <String>[
      'https://m.hupu.com/bbs/$cleanTid$suffix.html',
      'https://bbs.hupu.com/$cleanTid$suffix.html',
    ];
    for (final url in fallbackUrls) {
      try {
        final html = await _getString(url);
        final parsed = HupuParser.parseThreadHtml(
          html,
          tid: cleanTid,
          page: page,
        );
        if (parsed != null) {
          return parsed;
        }
      } catch (e, st) {
        lastError = e;
        AppLogger.instance.warn('HupuRepository', '虎扑 SSR 读取 $url 失败: $e', detail: '$st');
      }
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
        final html = await _getString(url);
        final parsed = HupuParser.parseSearchHtml(html, page: page);
        if (parsed.topics.isNotEmpty) {
          return parsed;
        }
      } catch (e, st) {
        lastError = e;
        AppLogger.instance.warn('HupuRepository', '虎扑搜索 $url 失败: $e', detail: '$st');
      }
    }

    if (lastError != null) {
      throw Exception('虎扑搜索失败：$lastError');
    }
    return HupuTopicListPage(topics: const [], page: page, hasMore: false);
  }

  Future<String> _getString(String url) async {
    final res = await _dio.get<String>(
      url,
      options: Options(responseType: ResponseType.plain),
    );
    return res.data ?? '';
  }
}
