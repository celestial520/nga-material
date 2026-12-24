import '../hupu/hupu_repository.dart';
import '../repositories/topic_repository.dart';
import 'forum_source.dart';

/// NGA 聚合搜索适配器：把现有 [TopicRepository.searchTopic] 适配为统一接口。
class NgaSearchAdapter implements ForumSearchAdapter {
  NgaSearchAdapter(this._topicRepository);

  final TopicRepository _topicRepository;

  @override
  ForumSource get source => ForumSource.nga;

  @override
  Future<UnifiedSearchPageResult> searchTopics({
    required String keyword,
    int page = 1,
    bool includeContent = false,
    FederatedSortMode sort = FederatedSortMode.relevance,
  }) async {
    final data = await _topicRepository.searchTopic(
      keyword: keyword,
      content: includeContent,
      page: page,
    );
    final items = data.topics.map(UnifiedTopic.fromNgaTopic).toList();
    final hasMore =
        data.topics.isNotEmpty && (data.maxPage == 0 || page < data.maxPage);
    return UnifiedSearchPageResult(
      source: ForumSource.nga,
      items: items,
      hasMore: hasMore,
    );
  }
}

/// 虎扑聚合搜索适配器：把 [HupuRepository.searchTopics] 适配为统一接口。
class HupuSearchAdapter implements ForumSearchAdapter {
  HupuSearchAdapter(this._hupuRepository);

  final HupuRepository _hupuRepository;

  @override
  ForumSource get source => ForumSource.hupu;

  @override
  Future<UnifiedSearchPageResult> searchTopics({
    required String keyword,
    int page = 1,
    bool includeContent = false,
    FederatedSortMode sort = FederatedSortMode.relevance,
  }) async {
    final result = await _hupuRepository.searchTopics(
      keyword: keyword,
      page: page,
      sort: sort,
    );
    return UnifiedSearchPageResult(
      source: ForumSource.hupu,
      items: result.topics.map((t) => t.toUnifiedTopic()).toList(),
      hasMore: result.hasMore,
    );
  }
}
