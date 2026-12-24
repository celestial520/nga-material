import '../models/topic.dart';

/// 支持的论坛数据源。
enum ForumSource {
  nga(id: 'nga', displayName: 'NGA', shortLabel: 'NGA'),
  hupu(id: 'hupu', displayName: '虎扑', shortLabel: '虎扑');

  const ForumSource({
    required this.id,
    required this.displayName,
    required this.shortLabel,
  });

  final String id;
  final String displayName;
  final String shortLabel;
}

/// 聚合搜索排序模式。
enum FederatedSortMode {
  relevance('综合'),
  latest('最新'),
  replies('热议');

  const FederatedSortMode(this.label);

  final String label;
}

/// 跨站点统一帖子摘要模型，供聚合搜索与多源列表复用。
class UnifiedTopic {
  const UnifiedTopic({
    required this.source,
    required this.id,
    required this.title,
    required this.author,
    this.postTimestamp,
    this.lastPostTimestamp,
    this.timeText,
    this.replies = 0,
    this.lights = 0,
    this.boardId,
    this.boardName,
    this.url,
    this.hasImage = false,
    this.ngaTopic,
  });

  final ForumSource source;
  final String id;
  final String title;
  final String author;

  /// 发帖 Unix 秒级时间戳（如有）。
  final int? postTimestamp;

  /// 最后回复 Unix 秒级时间戳（如有）。
  final int? lastPostTimestamp;

  /// 站点直接返回的相对/格式化时间文案（当缺少精确时间戳时兜底展示）。
  final String? timeText;

  final int replies;
  final int lights;
  final String? boardId;
  final String? boardName;
  final String? url;
  final bool hasImage;

  /// NGA 来源时保留原始 [Topic]，便于复用现有屏蔽/收藏/操作菜单逻辑。
  final Topic? ngaTopic;

  /// 跨站唯一键，用于混排去重。
  String get uniqueKey => '${source.id}:$id';

  /// 用于时间排序的统一时间戳（秒）。
  int get sortTimestamp => lastPostTimestamp ?? postTimestamp ?? 0;

  factory UnifiedTopic.fromNgaTopic(Topic topic) {
    return UnifiedTopic(
      source: ForumSource.nga,
      id: '${topic.tid ?? 0}',
      title: topic.subject ?? '',
      author: topic.author ?? '',
      postTimestamp: topic.postDate,
      lastPostTimestamp: topic.lastPost,
      replies: topic.replies ?? 0,
      boardId: topic.fid != null ? '${topic.fid}' : null,
      boardName: topic.parent?.name,
      hasImage: topic.hasAttachment,
      ngaTopic: topic,
    );
  }
}

/// 单个数据源单页搜索返回结果。
class UnifiedSearchPageResult {
  const UnifiedSearchPageResult({
    required this.source,
    required this.items,
    required this.hasMore,
    this.error,
  });

  final ForumSource source;
  final List<UnifiedTopic> items;
  final bool hasMore;
  final String? error;
}

/// 跨站聚合搜索返回结果。
class FederatedSearchResult {
  const FederatedSearchResult({
    required this.items,
    required this.hasMoreBySource,
    required this.errorsBySource,
  });

  final List<UnifiedTopic> items;
  final Map<ForumSource, bool> hasMoreBySource;
  final Map<ForumSource, String> errorsBySource;

  bool get hasMore => hasMoreBySource.values.any((v) => v);
  bool get hasAnyError => errorsBySource.isNotEmpty;
}

/// 多源论坛搜索适配器统一接口。
abstract class ForumSearchAdapter {
  ForumSource get source;

  Future<UnifiedSearchPageResult> searchTopics({
    required String keyword,
    int page = 1,
    bool includeContent = false,
    FederatedSortMode sort = FederatedSortMode.relevance,
  });
}
