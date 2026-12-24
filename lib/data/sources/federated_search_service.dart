import 'dart:async';

import 'forum_source.dart';

/// 跨站并发聚合搜索引擎：
/// - 并行请求所有选中的 [ForumSearchAdapter]
/// - 单个站点失败或超时隔离处理，不阻断其余站点结果展示
/// - 支持综合轮询混排、最新时间排序与热议回复数排序
class FederatedSearchService {
  FederatedSearchService(
    List<ForumSearchAdapter> adapters, {
    this.perSourceTimeout = const Duration(seconds: 12),
  }) : _adapters = {for (final a in adapters) a.source: a};

  final Map<ForumSource, ForumSearchAdapter> _adapters;
  final Duration perSourceTimeout;

  List<ForumSource> get availableSources => _adapters.keys.toList();

  Future<FederatedSearchResult> search({
    required String keyword,
    required Set<ForumSource> sources,
    int page = 1,
    bool includeContent = false,
    FederatedSortMode sort = FederatedSortMode.relevance,
    Set<String> existingKeys = const <String>{},
  }) async {
    final activeAdapters = <ForumSearchAdapter>[
      for (final source in sources)
        if (_adapters.containsKey(source)) _adapters[source]!,
    ];

    if (activeAdapters.isEmpty) {
      return const FederatedSearchResult(
        items: [],
        hasMoreBySource: {},
        errorsBySource: {},
      );
    }

    final pageResults = await Future.wait(
      activeAdapters.map((adapter) async {
        try {
          return await adapter
              .searchTopics(
                keyword: keyword,
                page: page,
                includeContent: includeContent,
                sort: sort,
              )
              .timeout(perSourceTimeout);
        } catch (e) {
          return UnifiedSearchPageResult(
            source: adapter.source,
            items: const [],
            hasMore: false,
            error: _formatError(e),
          );
        }
      }),
    );

    final hasMoreBySource = <ForumSource, bool>{};
    final errorsBySource = <ForumSource, String>{};
    final perSourceItems = <List<UnifiedTopic>>[];

    for (final res in pageResults) {
      hasMoreBySource[res.source] = res.hasMore;
      if (res.error != null && res.error!.isNotEmpty) {
        errorsBySource[res.source] = res.error!;
      }
      if (res.items.isNotEmpty) {
        perSourceItems.add(res.items);
      }
    }

    final seen = Set<String>.of(existingKeys);
    final merged = <UnifiedTopic>[];

    if (sort == FederatedSortMode.relevance && perSourceItems.length > 1) {
      // 综合排序采用轮询交错（round-robin），保留各站相关性顺序且避免单一站点刷屏。
      var maxLen = 0;
      for (final list in perSourceItems) {
        if (list.length > maxLen) maxLen = list.length;
      }
      for (var i = 0; i < maxLen; i++) {
        for (final list in perSourceItems) {
          if (i < list.length) {
            final item = list[i];
            if (seen.add(item.uniqueKey)) {
              merged.add(item);
            }
          }
        }
      }
    } else {
      for (final list in perSourceItems) {
        for (final item in list) {
          if (seen.add(item.uniqueKey)) {
            merged.add(item);
          }
        }
      }
      sortItems(merged, sort);
    }

    return FederatedSearchResult(
      items: merged,
      hasMoreBySource: hasMoreBySource,
      errorsBySource: errorsBySource,
    );
  }

  /// 对聚合结果列表进行原地排序。
  static void sortItems(List<UnifiedTopic> items, FederatedSortMode sort) {
    switch (sort) {
      case FederatedSortMode.relevance:
        break;
      case FederatedSortMode.latest:
        items.sort((a, b) => b.sortTimestamp.compareTo(a.sortTimestamp));
        break;
      case FederatedSortMode.replies:
        items.sort((a, b) {
          final byReplies = b.replies.compareTo(a.replies);
          if (byReplies != 0) return byReplies;
          return b.lights.compareTo(a.lights);
        });
        break;
    }
  }

  static String _formatError(Object e) {
    if (e is TimeoutException) return '请求超时';
    final text = e.toString().trim();
    if (text.startsWith('Exception: ')) {
      return text.substring('Exception: '.length);
    }
    return text.isEmpty ? '请求失败' : text;
  }
}
