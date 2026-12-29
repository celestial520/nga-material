import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/layout.dart';
import '../../core/page_transitions.dart';
import '../../core/search_paging.dart';
import '../../data/hupu/hupu_models.dart';
import '../../data/models/block.dart';
import '../../data/models/forum.dart';
import '../../data/models/topic.dart';
import '../../data/sources/federated_search_service.dart';
import '../../data/sources/forum_source.dart';
import '../../providers/app_providers.dart';
import '../widgets/blocked_topic_tile.dart';
import '../widgets/topic_action_mixin.dart';
import '../widgets/topic_list_tile.dart';
import '../widgets/unified_topic_tile.dart';
import 'forum_detail_page.dart';
import 'hupu/hupu_board_page.dart';
import 'hupu/hupu_topic_detail_page.dart';
import 'topic_detail_page.dart';
import 'topic_route_helper.dart';

/// 聚合搜索页：
/// - 带 [initialFid] 时保持 NGA 版内搜索（与原行为一致）。
/// - 全站模式支持跨站并发搜索（NGA + 虎扑），单列表混排带来源标签，支持按来源筛选与排序。
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({
    super.key,
    this.initialFid,
    this.initialType = 0,
    this.initialSource,
  });

  final int? initialFid;
  final int initialType;
  final ForumSource? initialSource;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage>
    with TopicActionMixin<SearchPage> {
  final _ctrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _searchFocusNode = FocusNode();

  bool _searchContent = false;
  bool _searchForumMode = false;
  bool _loading = false;
  Object? _error;

  /// 全站聚合搜索的来源筛选：`null` 表示全部，否则只看单一站点。
  ForumSource? _sourceFilter;
  FederatedSortMode _sortMode = FederatedSortMode.relevance;

  // 版内搜索（NGA 单站）数据
  List<Topic> _boardTopics = [];

  // 全站聚合搜索数据
  List<UnifiedTopic> _unifiedTopics = [];
  Map<ForumSource, String> _sourceErrors = const {};
  Map<ForumSource, bool> _hasMoreBySource = const {};

  // 版块搜索数据（同时包含 NGA 远程搜索与虎扑本地预设匹配）
  List<Forum> _ngaForums = [];
  List<HupuBoard> _hupuBoards = [];

  // 平板双栏选中态
  SelectedTopic? _selectedNgaTopic;
  UnifiedTopic? _selectedHupuTopic;

  int _page = 1;
  bool _loadingMore = false;
  bool _hasMore = false;
  Object? _loadMoreError;

  String _activeKeyword = '';
  bool _activeSearchContent = false;
  int _searchGeneration = 0;

  final Set<String> _expandedBlockedKeys = {};
  final Set<int> _expandedBlocked = {};

  bool get _isBoardScoped => widget.initialFid != null;

  Set<ForumSource> get _activeSources => _sourceFilter == null
      ? {ForumSource.nga, ForumSource.hupu}
      : {_sourceFilter!};

  static const _kPrefSourceFilter = 'search_source_filter';
  static const _kPrefForumMode = 'search_forum_mode';
  static const _kPrefIncludeContent = 'search_include_content';
  static const _kPrefSortMode = 'search_sort_mode';

  SharedPreferences? _tryReadPrefs() {
    try {
      return ref.read(appStorageProvider).prefs;
    } catch (_) {
      return null;
    }
  }

  static String _encodeSourceFilter(ForumSource? source) => switch (source) {
    ForumSource.nga => 'nga',
    ForumSource.hupu => 'hupu',
    null => 'all',
  };

  static ForumSource? _decodeSourceFilter(String? raw) => switch (raw) {
    'hupu' => ForumSource.hupu,
    'all' => null,
    'nga' || null || _ => ForumSource.nga,
  };

  static FederatedSortMode _decodeSortMode(String? raw) {
    for (final mode in FederatedSortMode.values) {
      if (mode.name == raw) return mode;
    }
    return FederatedSortMode.relevance;
  }

  void _restoreSearchPrefs() {
    final prefs = _tryReadPrefs();
    if (prefs == null) {
      _sourceFilter = widget.initialSource ?? ForumSource.nga;
      return;
    }
    _sourceFilter = widget.initialSource ??
        _decodeSourceFilter(prefs.getString(_kPrefSourceFilter));
    _searchContent = prefs.getBool(_kPrefIncludeContent) ?? false;
    if (!_isBoardScoped) {
      _searchForumMode = prefs.getBool(_kPrefForumMode) ?? false;
      _sortMode = _decodeSortMode(prefs.getString(_kPrefSortMode));
    }
  }

  @override
  void initState() {
    super.initState();
    _restoreSearchPrefs();
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    _scrollCtrl.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  void _dismissKeyboard() {
    _searchFocusNode.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _onScroll() {
    if (_searchForumMode || _loading || _loadingMore || !_hasMore) return;
    if (_loadMoreError != null) return;
    if (!_scrollCtrl.hasClients) return;
    if (_scrollCtrl.position.extentAfter < 350) {
      _loadMore();
    }
  }

  void _openNgaTopic(
    BuildContext context,
    Topic topic, {
    required bool isTwoPane,
    Rect? sourceRect,
  }) {
    if (topic.tid == null) return;
    _dismissKeyboard();
    if (isTwoPane) {
      setState(() {
        _selectedHupuTopic = null;
        _selectedNgaTopic = (
          tid: topic.tid!,
          fid: topic.fid,
          subject: topic.subject,
          authorId: null,
        );
      });
    } else {
      Navigator.of(context)
          .push(
            buildTopicRoute<void>(
              mode: ref.read(settingsProvider).threadReadMode,
              tid: topic.tid!,
              fid: topic.fid,
              subject: topic.subject,
              sourceRect: sourceRect,
            ),
          )
          .then((_) {
            if (mounted) _dismissKeyboard();
          });
    }
  }

  void _openUnifiedTopic(
    BuildContext context,
    UnifiedTopic item, {
    required bool isTwoPane,
    Rect? sourceRect,
  }) {
    _dismissKeyboard();
    if (item.source == ForumSource.nga) {
      final ngaTopic =
          item.ngaTopic ??
          Topic(
            tid: int.tryParse(item.id),
            fid: int.tryParse(item.boardId ?? ''),
            subject: item.title,
            author: item.author,
            replies: item.replies,
          );
      _openNgaTopic(
        context,
        ngaTopic,
        isTwoPane: isTwoPane,
        sourceRect: sourceRect,
      );
      return;
    }

    if (isTwoPane) {
      setState(() {
        _selectedNgaTopic = null;
        _selectedHupuTopic = item;
      });
    } else {
      Navigator.of(context)
          .push(
            SourceContainerPageRoute<void>(
              sourceRect: sourceRect,
              sourceBorderRadius: 16.0,
              builder: (_) => HupuTopicDetailPage(
                tid: item.id,
                initialTitle: item.title,
                boardName: item.boardName,
              ),
            ),
          )
          .then((_) {
            if (mounted) _dismissKeyboard();
          });
    }
  }

  Future<void> _submit() async {
    final keyword = _ctrl.text.trim();
    if (keyword.isEmpty) return;
    _dismissKeyboard();
    final generation = ++_searchGeneration;
    setState(() {
      _loading = true;
      _error = null;
      _loadMoreError = null;
      _loadingMore = false;
      _sourceErrors = const {};
      if (!_searchForumMode) {
        _page = 1;
        _boardTopics = [];
        _unifiedTopics = [];
        _hasMore = true;
        _hasMoreBySource = const {};
        _activeKeyword = keyword;
        _activeSearchContent = _searchContent;
      }
    });

    try {
      if (_searchForumMode) {
        final hupuMatches = _sourceFilter == ForumSource.nga
            ? const <HupuBoard>[]
            : searchHupuBoards(
                keyword,
                source: ref.read(hupuBoardDirectoryProvider),
              );
        List<Forum> ngaMatches = const [];
        Object? ngaErr;
        if (_sourceFilter != ForumSource.hupu) {
          try {
            ngaMatches = await ref
                .read(forumRepositoryProvider)
                .searchForumByName(keyword);
          } catch (e) {
            ngaErr = e;
          }
        }
        if (!mounted || generation != _searchGeneration) return;
        setState(() {
          _ngaForums = ngaMatches;
          _hupuBoards = hupuMatches;
          _loading = false;
          if (ngaErr != null && hupuMatches.isEmpty) {
            _error = ngaErr;
          } else if (ngaErr != null) {
            _sourceErrors = {ForumSource.nga: '$ngaErr'};
          }
        });
      } else if (_isBoardScoped) {
        final data = await ref
            .read(topicRepositoryProvider)
            .searchTopic(
              keyword: keyword,
              fid: widget.initialFid,
              type: widget.initialType,
              content: _activeSearchContent,
              page: 1,
            );
        if (!mounted || generation != _searchGeneration) return;
        setState(() {
          _boardTopics = data.topics;
          _page = 1;
          _loading = false;
          _hasMore =
              data.topics.isNotEmpty &&
              (data.maxPage == 0 || 1 < data.maxPage);
        });
      } else {
        final result = await ref
            .read(federatedSearchServiceProvider)
            .search(
              keyword: keyword,
              sources: _activeSources,
              page: 1,
              includeContent: _activeSearchContent,
              sort: _sortMode,
            );
        if (!mounted || generation != _searchGeneration) return;
        setState(() {
          _unifiedTopics = result.items;
          _sourceErrors = result.errorsBySource;
          _hasMoreBySource = Map<ForumSource, bool>.of(result.hasMoreBySource);
          _page = 1;
          _loading = false;
          _hasMore = result.hasMore;
          if (result.items.isEmpty && result.errorsBySource.isNotEmpty) {
            _error = result.errorsBySource.entries
                .map((e) => '${e.key.displayName}: ${e.value}')
                .join('\n');
          }
        });
      }
    } catch (e) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _error = e;
        _loading = false;
        if (!_searchForumMode) _hasMore = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _loadMoreError != null) return;
    final keyword = _activeKeyword;
    if (keyword.isEmpty) return;
    final generation = _searchGeneration;
    final nextPage = _page + 1;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });

    try {
      if (_isBoardScoped) {
        final data = await ref
            .read(topicRepositoryProvider)
            .searchTopic(
              keyword: keyword,
              fid: widget.initialFid,
              type: widget.initialType,
              content: _activeSearchContent,
              page: nextPage,
            );
        if (!mounted || generation != _searchGeneration) return;
        final merged = mergeSearchPage(
          current: _boardTopics,
          incoming: data.topics,
          nextPage: nextPage,
          maxPage: data.maxPage,
        );
        setState(() {
          _boardTopics = merged.topics;
          _page = nextPage;
          _hasMore = merged.hasMore;
          _loadingMore = false;
        });
      } else {
        final sourcesToQuery = <ForumSource>{
          for (final s in _activeSources)
            if (_hasMoreBySource[s] ?? true) s,
        };
        if (sourcesToQuery.isEmpty) {
          setState(() {
            _hasMore = false;
            _loadingMore = false;
          });
          return;
        }
        final existingKeys = {for (final t in _unifiedTopics) t.uniqueKey};
        final result = await ref
            .read(federatedSearchServiceProvider)
            .search(
              keyword: keyword,
              sources: sourcesToQuery,
              page: nextPage,
              includeContent: _activeSearchContent,
              sort: _sortMode,
              existingKeys: existingKeys,
            );
        if (!mounted || generation != _searchGeneration) return;
        final nextItems = [..._unifiedTopics, ...result.items];
        if (_sortMode != FederatedSortMode.relevance) {
          FederatedSearchService.sortItems(nextItems, _sortMode);
        }
        final nextHasMoreBySource = <ForumSource, bool>{
          ..._hasMoreBySource,
          for (final s in sourcesToQuery) s: result.hasMoreBySource[s] ?? false,
        };
        setState(() {
          _unifiedTopics = nextItems;
          _page = nextPage;
          _hasMoreBySource = nextHasMoreBySource;
          _hasMore =
              _activeSources.any((s) => nextHasMoreBySource[s] ?? false) &&
              result.items.isNotEmpty;
          _loadingMore = false;
          if (result.errorsBySource.isNotEmpty) {
            _sourceErrors = {..._sourceErrors, ...result.errorsBySource};
          }
        });
      }
    } catch (e) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _loadMoreError = e;
        _loadingMore = false;
      });
    }
  }

  void _retryLoadMore() {
    setState(() => _loadMoreError = null);
    _loadMore();
  }

  void _onSelectSourceFilter(ForumSource? next) {
    if (_sourceFilter == next) return;
    setState(() => _sourceFilter = next);
    _tryReadPrefs()?.setString(_kPrefSourceFilter, _encodeSourceFilter(next));
    if (_ctrl.text.trim().isNotEmpty) {
      _submit();
    }
  }

  void _onSelectSortMode(FederatedSortMode next) {
    if (_sortMode == next) return;
    setState(() {
      _sortMode = next;
    });
    _tryReadPrefs()?.setString(_kPrefSortMode, next.name);
    if (_ctrl.text.trim().isNotEmpty) {
      _submit();
    }
  }

  void _onSelectSearchForumMode(bool forumMode) {
    if (_searchForumMode == forumMode) return;
    setState(() {
      _searchGeneration++;
      _searchForumMode = forumMode;
      _loading = false;
      _loadingMore = false;
      _error = null;
      _loadMoreError = null;
      _sourceErrors = const {};
    });
    _tryReadPrefs()?.setBool(_kPrefForumMode, forumMode);
  }

  void _onToggleSearchContent(bool includeContent) {
    if (_searchContent == includeContent) return;
    setState(() => _searchContent = includeContent);
    _tryReadPrefs()?.setBool(_kPrefIncludeContent, includeContent);
  }

  @override
  void onTopicBlocked(BlockedTopicRule rule) {
    setState(() => _expandedBlocked.remove(rule.tid));
  }

  Widget _buildListFooter(ColorScheme scheme) {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }
    if (_loadMoreError != null) {
      return InkWell(
        onTap: _retryLoadMore,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Center(
            child: Text(
              '加载更多失败，点击重试',
              style: TextStyle(color: scheme.error, fontSize: 12.5),
            ),
          ),
        ),
      );
    }
    if (!_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            '没有更多结果了',
            style: TextStyle(color: scheme.outline, fontSize: 12),
          ),
        ),
      );
    }
    return const SizedBox(height: 8);
  }

  Widget? _buildPartialErrorBanner(ColorScheme scheme) {
    if (_sourceErrors.isEmpty || _error != null) return null;
    final details = _sourceErrors.entries
        .map((e) => '${e.key.displayName}：${e.value}')
        .join('；');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: scheme.tertiaryContainer.withValues(alpha: 0.45),
      child: Row(
        children: [
          Icon(
            Icons.info_outline,
            size: 16,
            color: scheme.onTertiaryContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$details（已优先展示其他站点结果）',
              style: TextStyle(
                fontSize: 12,
                color: scheme.onTertiaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final blockMatcher = ref.watch(blockMatcherProvider);
    final blockedRules = ref.watch(blockedTopicRulesProvider);
    final hupuBlockedRules = ref.watch(hupuBlockedTopicRulesProvider);
    final visitedIds =
        ref.watch(historyTopicIdsProvider).value ?? const <int>{};
    final hupuVisitedIds = ref.watch(hupuVisitedTopicIdsProvider);

    // 过滤版内搜索结果
    final boardRows = <({Topic topic, BlockedTopicRule? rule})>[];
    for (final topic in _boardTopics) {
      if (blockMatcher.matchesTopic(topic)) continue;
      final tid = topic.tid;
      final rule = tid == null ? null : blockedRules[tid];
      if (rule != null && rule.mode == BlockedTopicMode.hide) continue;
      boardRows.add((topic: topic, rule: rule));
    }

    // 过滤全站聚合搜索结果（NGA 与虎扑各自隔离按来源匹配屏蔽规则）
    final unifiedRows = <({UnifiedTopic item, BlockedTopicRule? rule})>[];
    for (final item in _unifiedTopics) {
      if (item.ngaTopic != null) {
        if (blockMatcher.matchesTopic(item.ngaTopic!)) continue;
        final tid = item.ngaTopic!.tid;
        final rule = tid == null ? null : blockedRules[tid];
        if (rule != null && rule.mode == BlockedTopicMode.hide) continue;
        unifiedRows.add((item: item, rule: rule));
      } else {
        if (blockMatcher.matchesTopic(
          Topic(subject: item.title, author: item.author),
        )) {
          continue;
        }
        final numTid = int.tryParse(item.id);
        final rule = numTid == null ? null : hupuBlockedRules[numTid];
        if (rule != null && rule.mode == BlockedTopicMode.hide) continue;
        unifiedRows.add((item: item, rule: rule));
      }
    }

    final partialBanner = _buildPartialErrorBanner(scheme);

    return MasterDetailLayout(
      masterBuilder: (_, isTwoPane) => Scaffold(
        appBar: AppBar(
          title: Text(_isBoardScoped ? '版内搜索' : '聚合搜索'),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: SearchBar(
                controller: _ctrl,
                focusNode: _searchFocusNode,
                hintText: _searchForumMode
                    ? '输入 NGA / 虎扑版块名称...'
                    : _isBoardScoped
                    ? '输入版内帖子关键词...'
                    : switch (_sourceFilter) {
                        ForumSource.nga => '搜索 NGA 帖子...',
                        ForumSource.hupu => '搜索虎扑帖子...',
                        null => '聚合搜索 NGA 与虎扑帖子...',
                      },
                leading: const Icon(Icons.search),
                trailing: [
                  IconButton(
                    tooltip: '搜索',
                    onPressed: _submit,
                    icon: const Icon(Icons.arrow_forward),
                  ),
                ],
                onSubmitted: (_) => _submit(),
              ),
            ),
            // 模式 + 来源筛选行
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (!_isBoardScoped) ...[
                      ChoiceChip(
                        label: const Text('搜帖子'),
                        selected: !_searchForumMode,
                        onSelected: (_) => _onSelectSearchForumMode(false),
                      ),
                      ChoiceChip(
                        label: const Text('搜版块'),
                        selected: _searchForumMode,
                        onSelected: (_) => _onSelectSearchForumMode(true),
                      ),
                      const SizedBox(width: 2),
                      ChoiceChip(
                        label: const Text('NGA'),
                        selected: _sourceFilter == ForumSource.nga,
                        onSelected: (_) =>
                            _onSelectSourceFilter(ForumSource.nga),
                      ),
                      ChoiceChip(
                        label: const Text('虎扑'),
                        selected: _sourceFilter == ForumSource.hupu,
                        onSelected: (_) =>
                            _onSelectSourceFilter(ForumSource.hupu),
                      ),
                      ChoiceChip(
                        label: const Text('NGA+虎扑'),
                        selected: _sourceFilter == null,
                        onSelected: (_) => _onSelectSourceFilter(null),
                      ),
                    ],
                    if (!_searchForumMode &&
                        (_isBoardScoped || _sourceFilter != ForumSource.hupu))
                      FilterChip(
                        label: const Text('包含正文'),
                        selected: _searchContent,
                        onSelected: _onToggleSearchContent,
                      ),
                  ],
                ),
              ),
            ),
            // 全站帖子搜索排序行
            if (!_isBoardScoped && !_searchForumMode)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                child: Row(
                  children: [
                    Text(
                      '排序：',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 6),
                    for (final mode in FederatedSortMode.values) ...[
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(mode.label),
                        selected: _sortMode == mode,
                        onSelected: (_) => _onSelectSortMode(mode),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
            const Divider(height: 1),
            ?partialBanner,
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('搜索失败：$_error'),
                      ),
                    )
                  : _searchForumMode
                  ? _buildForumSearchResults(context, scheme)
                  : _isBoardScoped
                  ? _buildBoardScopedResults(
                      context,
                      scheme,
                      boardRows,
                      visitedIds,
                      isTwoPane,
                    )
                  : _buildFederatedResults(
                      context,
                      scheme,
                      unifiedRows,
                      visitedIds,
                      hupuVisitedIds,
                      isTwoPane,
                    ),
            ),
          ],
        ),
      ),
      detailBuilder: (_) {
        if (_selectedHupuTopic != null) {
          return HupuTopicDetailPage(
            key: ValueKey('search-hupu-${_selectedHupuTopic!.id}'),
            tid: _selectedHupuTopic!.id,
            initialTitle: _selectedHupuTopic!.title,
            boardName: _selectedHupuTopic!.boardName,
            embedded: true,
            onClose: () => setState(() => _selectedHupuTopic = null),
          );
        }
        if (_selectedNgaTopic != null) {
          return TopicDetailPage(
            key: ValueKey('search-${_selectedNgaTopic!.tid}'),
            tid: _selectedNgaTopic!.tid,
            fid: _selectedNgaTopic!.fid,
            subject: _selectedNgaTopic!.subject,
            embedded: true,
            onClose: () => setState(() => _selectedNgaTopic = null),
          );
        }
        return const MasterDetailEmptyPlaceholder(
          icon: Icons.search,
          title: '选择搜索结果阅读',
        );
      },
    );
  }

  Widget _buildForumSearchResults(BuildContext context, ColorScheme scheme) {
    final total = _hupuBoards.length + _ngaForums.length;
    if (total == 0) {
      return const Center(child: Text('输入版块名称搜索 NGA 与虎扑版块'));
    }
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: total,
      itemBuilder: (context, index) {
        if (index < _hupuBoards.length) {
          final b = _hupuBoards[index];
          return Builder(
            builder: (itemCtx) => ListTile(
              leading: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '虎扑',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: scheme.onErrorContainer,
                  ),
                ),
              ),
              title: Text(b.name),
              subtitle: Text('${b.category} · bbs.hupu.com/${b.slug}'),
              onTap: () {
                _dismissKeyboard();
                final rect = captureWidgetRect(itemCtx);
                Navigator.of(context).push(
                  SourceContainerPageRoute<void>(
                    sourceRect: rect,
                    sourceBorderRadius: 14.0,
                    builder: (_) => HupuBoardPage(slug: b.slug, title: b.name),
                  ),
                );
              },
            ),
          );
        }

        final f = _ngaForums[index - _hupuBoards.length];
        return Builder(
          builder: (itemCtx) => ListTile(
            leading: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'NGA',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
            title: Text(f.name),
            subtitle: Text('FID: ${f.fid}'),
            onTap: () {
              _dismissKeyboard();
              final rect = captureWidgetRect(itemCtx);
              Navigator.of(context).push(
                SourceContainerPageRoute<void>(
                  sourceRect: rect,
                  sourceBorderRadius: 14.0,
                  builder: (_) => ForumDetailPage(
                    fid: f.fid,
                    title: f.name,
                    type: f.type,
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildBoardScopedResults(
    BuildContext context,
    ColorScheme scheme,
    List<({Topic topic, BlockedTopicRule? rule})> rows,
    Set<int> visitedIds,
    bool isTwoPane,
  ) {
    if (_boardTopics.isEmpty) {
      return Center(
        child: Text(_activeKeyword.isNotEmpty ? '未找到相关帖子' : '输入关键词开始搜索'),
      );
    }
    return ListView.builder(
      controller: _scrollCtrl,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      scrollCacheExtent: ScrollCacheExtent.pixels(800),
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      itemCount: rows.length + 1,
      itemBuilder: (context, index) {
        if (index >= rows.length) return _buildListFooter(scheme);
        final row = rows[index];
        final topic = row.topic;
        final rule = row.rule;
        if (rule != null && !_expandedBlocked.contains(rule.tid)) {
          return BlockedTopicTile(
            rule: rule,
            onExpand: () => setState(() => _expandedBlocked.add(rule.tid)),
            onRemove: () async {
              await ref
                  .read(settingsProvider.notifier)
                  .removeBlockedTopic(rule.tid, source: ForumSource.nga);
              if (!mounted) return;
              setState(() => _expandedBlocked.remove(rule.tid));
            },
          );
        }
        return TopicListTile(
          topic: topic,
          onLongPress: () => showTopicActions(topic),
          isSelected: isTwoPane && _selectedNgaTopic?.tid == topic.tid,
          isVisited: topic.tid != null && visitedIds.contains(topic.tid),
          onTap: () => _openNgaTopic(context, topic, isTwoPane: isTwoPane),
          onTapWithRect: (rect) => _openNgaTopic(
            context,
            topic,
            isTwoPane: isTwoPane,
            sourceRect: rect,
          ),
        );
      },
    );
  }

  Widget _buildFederatedResults(
    BuildContext context,
    ColorScheme scheme,
    List<({UnifiedTopic item, BlockedTopicRule? rule})> rows,
    Set<int> visitedIds,
    Set<String> hupuVisitedIds,
    bool isTwoPane,
  ) {
    if (_unifiedTopics.isEmpty) {
      final emptyHint = _activeKeyword.isNotEmpty
          ? '未找到相关帖子'
          : switch (_sourceFilter) {
              ForumSource.nga => '输入关键词搜索 NGA 帖子',
              ForumSource.hupu => '输入关键词搜索虎扑帖子',
              null => '输入关键词同时搜索 NGA 与虎扑',
            };
      return Center(child: Text(emptyHint));
    }
    return ListView.builder(
      controller: _scrollCtrl,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      scrollCacheExtent: ScrollCacheExtent.pixels(800),
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      itemCount: rows.length + 1,
      itemBuilder: (context, index) {
        if (index >= rows.length) return _buildListFooter(scheme);
        final row = rows[index];
        final item = row.item;
        final rule = row.rule;
        final blockKey = '${item.source.id}:${item.id}';
        if (rule != null && !_expandedBlockedKeys.contains(blockKey)) {
          return BlockedTopicTile(
            rule: rule,
            onExpand: () => setState(() => _expandedBlockedKeys.add(blockKey)),
            onRemove: () async {
              await ref
                  .read(settingsProvider.notifier)
                  .removeBlockedTopic(rule.tid, source: item.source);
              if (!mounted) return;
              setState(() => _expandedBlockedKeys.remove(blockKey));
            },
          );
        }
        final isSelected =
            isTwoPane &&
            ((item.source == ForumSource.nga &&
                    _selectedNgaTopic?.tid == int.tryParse(item.id)) ||
                (item.source == ForumSource.hupu &&
                    _selectedHupuTopic?.id == item.id));
        final isVisited = item.source == ForumSource.nga
            ? visitedIds.contains(int.tryParse(item.id) ?? -1)
            : hupuVisitedIds.contains(item.id);

        return UnifiedTopicTile(
          item: item,
          isSelected: isSelected,
          isVisited: isVisited,
          onLongPress: item.ngaTopic != null
              ? () => showTopicActions(item.ngaTopic!)
              : null,
          onTap: () => _openUnifiedTopic(context, item, isTwoPane: isTwoPane),
          onTapWithRect: (rect) => _openUnifiedTopic(
            context,
            item,
            isTwoPane: isTwoPane,
            sourceRect: rect,
          ),
        );
      },
    );
  }
}
