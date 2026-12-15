import '../data/models/topic.dart';

/// 搜索结果分页合并的结果。
class SearchPageMerge {
  const SearchPageMerge({
    required this.topics,
    required this.added,
    required this.hasMore,
  });

  /// 合并后的完整结果，保持原有顺序，新一页追加在末尾。
  final List<Topic> topics;

  /// 去重后真正新增的条数。
  final int added;

  /// 是否还有下一页可以继续加载。
  final bool hasMore;
}

/// 把第 [nextPage] 页的搜索结果 [incoming] 合并进已有结果 [current]。
///
/// - 按 `tid` 去重：翻页越界、置顶贴重复出现都不会产生重复条目；
/// - 本页返回为空、去重后没有新增、或已到达 [maxPage] 时，视为没有更多结果。
SearchPageMerge mergeSearchPage({
  required List<Topic> current,
  required List<Topic> incoming,
  required int nextPage,
  required int maxPage,
}) {
  final seen = <int>{
    for (final topic in current)
      if (topic.tid != null) topic.tid!,
  };
  final merged = List<Topic>.of(current);
  var added = 0;
  for (final topic in incoming) {
    final tid = topic.tid;
    if (tid != null && !seen.add(tid)) continue;
    merged.add(topic);
    added++;
  }
  final reachedEnd = maxPage > 0 && nextPage >= maxPage;
  return SearchPageMerge(
    topics: merged,
    added: added,
    hasMore: incoming.isNotEmpty && added > 0 && !reachedEnd,
  );
}
