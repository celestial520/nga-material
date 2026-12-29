import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/name_utils.dart';
import '../../core/nga_domains.dart';
import '../../core/page_transitions.dart';
import '../../core/scroll_behavior.dart';
import '../../core/scroll_visibility_controller.dart';
import '../../core/thread_read_mode.dart';
import '../../core/ui_motion.dart';
import '../../data/models/topic.dart';
import '../../data/models/topic_detail.dart';
import '../../data/models/user.dart';
import '../../data/repositories/topic_repository.dart';
import '../../parser/content_parser.dart';
import '../../parser/thread_tree_builder.dart';
import '../../providers/app_providers.dart';
import '../widgets/error_retry_view.dart';
import '../widgets/favorite_folder_sheet.dart';
import '../widgets/reply_card.dart';
import '../widgets/reply_composer_sheet.dart';
import '../widgets/save_topic_dialog.dart';
import '../widgets/send_message_dialog.dart';
import '../widgets/spring_popup_menu.dart';
import '../widgets/threaded_tree_tile.dart';
import 'forum_detail_page.dart';
import 'share_card_page.dart';
import 'topic_images_page.dart';
import 'user_profile_page.dart';

typedef _JumpSnapshot = ({int page, double offset, int? pid, String label});

enum _InlineTreeKind { main, node }

class _InlineTreeEntry {
  const _InlineTreeEntry({
    required this.kind,
    this.reply,
    this.treeNode,
  });

  final _InlineTreeKind kind;
  final Reply? reply;
  final ThreadedTreeNode? treeNode;
}

class TopicDetailPage extends ConsumerStatefulWidget {
  const TopicDetailPage({
    super.key,
    required this.tid,
    this.fid,
    this.subject,
    this.authorId,
    this.embedded = false,
    this.onClose,
    this.offlinePages,
    this.initialPid,
    this.initialPage,
    this.initialTreeMode,
  });

  final int tid;
  final int? fid;
  final String? subject;
  final int? authorId;
  final bool embedded;
  final VoidCallback? onClose;

  /// 通知跳转：进入后定位到该楼层并高亮。
  final int? initialPid;

  /// 通知跳转：直接从该页开始加载（配合 [initialPid]）。
  final int? initialPage;

  /// 离线阅读：直接使用本地已保存的整帖楼层，不再请求网络。
  final List<TopicDetailData>? offlinePages;

  /// 是否默认以递进树（楼中楼）模式展示。
  final bool? initialTreeMode;

  @override
  ConsumerState<TopicDetailPage> createState() => _TopicDetailPageState();
}

class _TopicDetailPageState extends ConsumerState<TopicDetailPage> {
  final ValueNotifier<int> _currentPageNotifier = ValueNotifier<int>(1);
  int get _currentPage => _currentPageNotifier.value;
  set _currentPage(int value) => _currentPageNotifier.value = value;
  int _loadedStartPage = 1;
  int _loadedEndPage = 1;
  int _maxPage = 1;
  int? _onlyAuthorId;
  late bool _treeMode;
  static const int _treeAutoLoadMaxPages = 20;
  bool _loading = true;
  bool _loadingMore = false;
  bool _treeAutoLoading = false;
  Object? _error;
  Object? _loadMoreError;
  TopicDetailData? _data;
  bool _isFavourited = false;
  bool _programmaticJumping = false;
  int _loadGeneration = 0;

  final ScrollController _scrollCtrl = ScrollController();
  final ScrollVisibilityController _scrollVis = ScrollVisibilityController();
  final List<_JumpSnapshot> _jumpStack = [];
  final Map<int, GlobalKey> _replyKeys = {};
  final Map<int, TopicDetailData> _pagesData = {};
  final Map<int, int> _pidPageMap = {};
  List<Reply> _mergedReplies = const [];
  int _mergedRepliesVersion = 0;
  Object? _derivedViewKey;
  List<Reply> _cachedFilteredReplies = const [];
  List<_InlineTreeEntry> _cachedTreeEntries = const [];
  Map<int, String> _cachedQuoteCache = const {};
  final Map<int, Map<int, String>> _pageQuoteCaches = {};
  Map<String, User> _mergedUsers = const {};
  Map<String, Group> _mergedGroups = const {};
  Set<int> _mergedHotReplies = const {};
  bool _anyPartialTruncated = false;

  int? _highlightedPid;
  Timer? _highlightTimer;
  Timer? _centerPidThrottle;
  Timer? _expandCacheExtentTimer;
  Timer? _historyTimer;
  bool _expandedCacheExtent = false;
  Animation<double>? _routeAnimation;

  @override
  void initState() {
    super.initState();
    _onlyAuthorId = widget.authorId;
    _treeMode =
        widget.initialTreeMode ??
        (ref.read(settingsProvider).threadReadMode == ThreadReadMode.tree);
    _scrollCtrl.addListener(_onScroll);
    final offline = widget.offlinePages;
    if (offline != null && offline.isNotEmpty) {
      _expandedCacheExtent = true;
      _applyOfflinePages(offline);
    } else {
      final pid = widget.initialPid;
      final page = widget.initialPage;
      if (pid != null && page != null && page > 1) {
        _loadPage(page, highlightPid: pid, initial: true);
      } else {
        _loadPage(1, highlightPid: pid, initial: true);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeAnimation = ModalRoute.of(context)?.animation;
  }

  @override
  void dispose() {
    _scrollVis.dispose();
    _scrollCtrl.removeListener(_onScroll);
    _highlightTimer?.cancel();
    _centerPidThrottle?.cancel();
    _expandCacheExtentTimer?.cancel();
    _historyTimer?.cancel();
    _currentPageNotifier.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  GlobalKey _keyForPid(int pid) =>
      _replyKeys.putIfAbsent(pid, () => GlobalKey());

  double get _currentScrollOffset =>
      _scrollCtrl.hasClients ? _scrollCtrl.offset : 0.0;

  void _onScroll() {
    if (!mounted || !_scrollCtrl.hasClients || _data == null) return;
    if (_programmaticJumping) return;

    final pos = _scrollCtrl.position;
    if (pos.pixels <= 24) {
      _centerPidThrottle?.cancel();
      _centerPidThrottle = null;
      if (_currentPage != _loadedStartPage) {
        _currentPage = _loadedStartPage;
      }
    } else if (pos.maxScrollExtent > 24 && pos.extentAfter <= 24) {
      _centerPidThrottle?.cancel();
      _centerPidThrottle = null;
      if (_currentPage != _loadedEndPage) {
        _currentPage = _loadedEndPage;
      }
    } else {
      _scheduleCenterPidUpdate();
    }

    // 底部自动加载保持逐帧实时判断，只有「当前页码」的定位被节流。
    if (!_loading &&
        !_loadingMore &&
        _loadMoreError == null &&
        _loadedEndPage < _maxPage &&
        pos.pixels > 40 &&
        pos.extentAfter < 600) {
      _loadNextPage();
    }
  }

  /// 滚动时每帧遍历 `_replyKeys` 做 `localToGlobal` 代价太高，
  /// 页码跟随最多每 120ms 计算一次（肉眼无感，掉帧明显减少）。
  void _scheduleCenterPidUpdate() {
    if (_centerPidThrottle != null) return;
    _centerPidThrottle = Timer(const Duration(milliseconds: 120), () {
      _centerPidThrottle = null;
      _syncCurrentPageFromScroll();
    });
  }

  void _syncCurrentPageFromScroll() {
    if (!mounted || !_scrollCtrl.hasClients || _data == null) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels <= 24) {
      if (_currentPage != _loadedStartPage) {
        _currentPage = _loadedStartPage;
      }
      return;
    }
    if (pos.maxScrollExtent > 24 && pos.extentAfter <= 24) {
      if (_currentPage != _loadedEndPage) {
        _currentPage = _loadedEndPage;
      }
      return;
    }
    final centerPid = _findCenterVisiblePid();
    final visiblePage = centerPid != null ? _pidPageMap[centerPid] : null;
    if (visiblePage != null && visiblePage != _currentPage) {
      _currentPage = visiblePage;
    }
  }

  void _rebuildMergedCaches() {
    final sortedPages = _pagesData.keys.toList()..sort();
    final users = <String, User>{};
    final groups = <String, Group>{};
    final hot = <int>{};
    final replies = <Reply>[];
    final seenPids = <int>{};
    var partial = false;
    _pidPageMap.clear();

    for (final page in sortedPages) {
      final d = _pagesData[page]!;
      users.addAll(d.userList);
      groups.addAll(d.groupList);
      hot.addAll(d.hotReplies);
      if (d.isPartialTruncated) partial = true;
      for (final r in d.replyList.values) {
        final pid = r.pid;
        if (pid != null) {
          if (!seenPids.add(pid)) continue;
          _pidPageMap[pid] = page;
        }
        replies.add(r);
      }
    }

    _mergedUsers = users;
    _mergedGroups = groups;
    _mergedHotReplies = hot;
    _mergedReplies = replies;
    // 按页增量维护引用摘要缓存，避免每次翻页或树形批量加载时在主线程全量重跑正则。
    _pageQuoteCaches.removeWhere((p, _) => !_pagesData.containsKey(p));
    final mergedQuotes = <int, String>{};
    for (final page in sortedPages) {
      final pageQuotes = _pageQuoteCaches.putIfAbsent(
        page,
        () => NgaContentParser.buildQuoteBodyCache([
          for (final r in _pagesData[page]!.replyList.values)
            (pid: r.pid, content: r.content),
        ]),
      );
      mergedQuotes.addAll(pageQuotes);
    }
    _cachedQuoteCache = mergedQuotes;
    _anyPartialTruncated = partial;
    _mergedRepliesVersion++;
  }

  int? _findCenterVisiblePid() {
    if (!_scrollCtrl.hasClients) return null;
    final viewportBox = context.findRenderObject() as RenderBox?;
    final viewportCenterY = viewportBox != null
        ? viewportBox.localToGlobal(Offset(0, viewportBox.size.height * 0.5)).dy
        : 400.0;
    int? bestPid;
    var bestDistance = double.infinity;
    for (final entry in _replyKeys.entries) {
      final render = entry.value.currentContext?.findRenderObject();
      if (render is! RenderBox || !render.hasSize) continue;
      final top = render.localToGlobal(Offset.zero).dy;
      final itemCenter = top + render.size.height * 0.5;
      final dist = (itemCenter - viewportCenterY).abs();
      if (dist < bestDistance) {
        bestDistance = dist;
        bestPid = entry.key;
      }
    }
    return bestPid;
  }

  void _pushJumpSnapshot({int? sourcePid}) {
    final pid = sourcePid ?? _findCenterVisiblePid();
    final page = (pid != null ? _pidPageMap[pid] : null) ?? _currentPage;
    _jumpStack.add((
      page: page,
      offset: _currentScrollOffset,
      pid: pid,
      label: '第 $page 页',
    ));
  }

  void _flashHighlightPid(int pid) {
    _highlightTimer?.cancel();
    setState(() => _highlightedPid = pid);
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _highlightedPid == pid) {
        setState(() => _highlightedPid = null);
      }
    });
  }

  bool get _offline => widget.offlinePages != null;

  void _applyOfflinePages(List<TopicDetailData> pages) {
    _replyKeys.clear();
    _pagesData.clear();
    for (var i = 0; i < pages.length; i++) {
      _pagesData[i + 1] = pages[i];
    }
    _rebuildMergedCaches();
    _data = pages.first;
    _loadedStartPage = 1;
    _loadedEndPage = pages.length;
    _currentPage = 1;
    _maxPage = pages.length;
    _loading = false;
    _loadingMore = false;
    _error = null;
  }

  Future<void> _loadPage(
    int page, {
    double scrollToOffset = 0,
    int? highlightPid,
    bool initial = false,
    bool forceRefresh = false,
  }) async {
    if (_offline) return;
    final gen = ++_loadGeneration;
    final repo = ref.read(topicRepositoryProvider);

    // 命中短期内存缓存时直接 0ms 秒开，跳过转圈与动画等待。
    if (initial && !forceRefresh) {
      final cached = repo.getCachedTopicDetail(
        widget.tid,
        page,
        authorId: _onlyAuthorId,
      );
      if (cached != null) {
        _replyKeys.clear();
        _pageQuoteCaches.clear();
        _pagesData
          ..clear()
          ..[page] = cached;
        _rebuildMergedCaches();
        _data = cached;
        _loadedStartPage = page;
        _loadedEndPage = page;
        _currentPage = page;
        _maxPage = cached.maxPage;
        _expandedCacheExtent = true;
        _loading = false;
        _loadingMore = false;
        _treeAutoLoading = false;
        _error = null;
        _loadMoreError = null;
        if (highlightPid != null || scrollToOffset > 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || gen != _loadGeneration) return;
            if (highlightPid != null) {
              _scrollToPidOnCurrentPage(highlightPid);
            } else if (_scrollCtrl.hasClients) {
              final maxExtent = _scrollCtrl.position.maxScrollExtent;
              _scrollCtrl.jumpTo(scrollToOffset.clamp(0.0, maxExtent));
            }
          });
        }
        _recordHistory(repo, cached);
        if (_treeMode && _maxPage > 1) {
          unawaited(_autoLoadTreePages(gen));
        }
        return;
      }
    }

    if (initial) {
      _loading = true;
      _loadingMore = false;
      _treeAutoLoading = false;
      _error = null;
      _loadMoreError = null;
      _currentPage = page;
    } else {
      setState(() {
        _loading = true;
        _loadingMore = false;
        _treeAutoLoading = false;
        _error = null;
        _loadMoreError = null;
        _currentPage = page;
      });
    }
    try {
      final data = await repo.getTopicDetail(
        widget.tid,
        page,
        authorId: _onlyAuthorId,
        forceRefresh: forceRefresh,
      );
      if (!mounted || gen != _loadGeneration) return;
      // 等待进场弹簧动画基本落位（最多 450ms，动画提前结束则 0ms 放行），
      // 避免未读冷帖在动画高速运动期抢跑构建大量未缓存富文本导致掉帧。
      await waitForRouteTransition(
        _routeAnimation,
        maxWait: const Duration(milliseconds: 450),
      );
      if (!mounted || gen != _loadGeneration) return;
      _replyKeys.clear();
      _pageQuoteCaches.clear();
      _pagesData
        ..clear()
        ..[page] = data;
      _rebuildMergedCaches();
      if (initial) {
        _expandedCacheExtent = false;
      }
      setState(() {
        _data = data;
        _loadedStartPage = page;
        _loadedEndPage = page;
        _currentPage = page;
        _maxPage = data.maxPage;
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || gen != _loadGeneration) return;
        if (highlightPid != null) {
          _scrollToPidOnCurrentPage(highlightPid);
        } else if (_scrollCtrl.hasClients) {
          final maxExtent = _scrollCtrl.position.maxScrollExtent;
          _scrollCtrl.jumpTo(scrollToOffset.clamp(0.0, maxExtent));
        }
        // 首帧仅渲染可见区域附近，稳定后再平滑展开 1200px 预渲染缓冲区
        if (!_expandedCacheExtent) {
          _expandCacheExtentTimer?.cancel();
          _expandCacheExtentTimer = Timer(
            const Duration(milliseconds: 120),
            () {
              if (!mounted || _expandedCacheExtent) return;
              setState(() => _expandedCacheExtent = true);
            },
          );
        }
      });
      _recordHistory(repo, data);
      if (_treeMode && _maxPage > 1) {
        unawaited(_autoLoadTreePages(gen));
      }
    } catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _recordHistory(TopicRepository repo, TopicDetailData data) {
    final tid = data.topic.tid;
    if (tid == null || tid <= 0) return;
    final history = data.topic.createHistory();
    _historyTimer?.cancel();
    // 等进场动画彻底结束并错开首帧渲染后再落盘历史记录，
    // 且已读帖子跳过不必要的全量 invalidate，避免底层列表页抢帧重建。
    unawaited(
      waitForRouteTransition(
        _routeAnimation,
        maxWait: const Duration(milliseconds: 520),
      ).then((_) {
        if (!mounted) return;
        _historyTimer?.cancel();
        _historyTimer = Timer(const Duration(milliseconds: 220), () async {
          if (!mounted) return;
          final alreadyVisited =
              ref.read(historyTopicIdsProvider).value?.contains(tid) ?? false;
          await repo.insertTopicHistory(history);
          if (mounted && !alreadyVisited) {
            ref.invalidate(historyTopicIdsProvider);
          }
        });
      }),
    );
  }

  Future<void> _loadNextPage() async {
    if (_offline) return;
    if (_loading || _loadingMore || _loadedEndPage >= _maxPage) return;
    final nextPage = _loadedEndPage + 1;
    final gen = _loadGeneration;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final repo = ref.read(topicRepositoryProvider);
      final data = await repo.getTopicDetail(
        widget.tid,
        nextPage,
        authorId: _onlyAuthorId,
      );
      if (!mounted || gen != _loadGeneration) return;
      _pagesData[nextPage] = data;
      _rebuildMergedCaches();
      setState(() {
        _loadedEndPage = nextPage;
        _maxPage = math.max(_maxPage, data.maxPage);
        _loadingMore = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncCurrentPageFromScroll();
      });
    } catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _loadMoreError = e;
        _loadingMore = false;
      });
    }
  }

  Future<void> _goToPage(int page) async {
    if (page >= _loadedStartPage && page <= _loadedEndPage) {
      if (page == _loadedStartPage) {
        setState(() => _currentPage = page);
        if (_scrollCtrl.hasClients) {
          await _scrollCtrl.animateTo(
            0,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          );
        }
        return;
      }
      final firstReplyOnPage = _filteredReplies().firstWhere(
        (r) => r.pid != null && _pidPageMap[r.pid] == page,
        orElse: () => Reply(content: '', commentList: const [], attachmentList: const []),
      );
      if (firstReplyOnPage.pid != null) {
        setState(() => _currentPage = page);
        _scrollToPidStep(firstReplyOnPage.pid!, alignment: 0.1);
        return;
      }
    }
    await _loadPage(page);
  }

  List<Reply> _filteredReplies() {
    final blockMatcher = ref.read(blockMatcherProvider);
    return _mergedReplies.where((r) {
      final user = _mergedUsers['${r.authorId}'];
      return !blockMatcher.matchesReply(r, username: user?.username);
    }).toList();
  }

  void _scrollToPidOnCurrentPage(int pid) {
    _flashHighlightPid(pid);
    _scrollToPidStep(pid);
  }

  void _scrollToPidStep(
    int pid, {
    int attempt = 0,
    // 点击引用楼层跳转与「返回原位」都对齐到顶部并留 10% 余量，不再居中。
    double alignment = 0.1,
  }) {
    if (!mounted) return;
    final keyCtx = _replyKeys[pid]?.currentContext;
    if (keyCtx != null) {
      _programmaticJumping = false;
      Scrollable.ensureVisible(
        keyCtx,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: alignment,
      );
      return;
    }

    if (attempt >= 5 || !_scrollCtrl.hasClients) {
      _programmaticJumping = false;
      return;
    }
    final replies = _filteredReplies();
    final idx = replies.indexWhere((r) => r.pid == pid);
    if (idx < 0) {
      _programmaticJumping = false;
      return;
    }

    _programmaticJumping = true;
    final pos = _scrollCtrl.position;
    final maxExt = pos.maxScrollExtent;
    double targetOffset;
    if (attempt == 0) {
      targetOffset = replies.length <= 1
          ? 0.0
          : (idx / (replies.length - 1)) * maxExt;
    } else {
      var minMounted = replies.length;
      var maxMounted = -1;
      for (var i = 0; i < replies.length; i++) {
        final p = replies[i].pid;
        if (p != null && _replyKeys[p]?.currentContext != null) {
          if (i < minMounted) minMounted = i;
          if (i > maxMounted) maxMounted = i;
        }
      }
      final step = (pos.viewportDimension * 0.75).clamp(240.0, 900.0);
      if (maxMounted >= 0 && idx > maxMounted) {
        targetOffset = _scrollCtrl.offset + step;
      } else if (minMounted < replies.length && idx < minMounted) {
        targetOffset = _scrollCtrl.offset - step;
      } else {
        targetOffset =
            (idx / (replies.length - 1).clamp(1, replies.length)) * maxExt;
      }
    }
    _scrollCtrl.jumpTo(targetOffset.clamp(0.0, maxExt));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToPidStep(pid, attempt: attempt + 1, alignment: alignment);
    });
  }

  Future<void> _jumpToTopOfThread({int? sourcePid}) async {
    if (_loading) return;
    if (_loadedStartPage == 1) {
      if (_currentScrollOffset > 80 || _currentPage > 1) {
        _pushJumpSnapshot(sourcePid: sourcePid);
        setState(() => _currentPage = 1);
        await _scrollCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
      } else if (_scrollCtrl.hasClients) {
        await _scrollCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        );
      }
    } else {
      _pushJumpSnapshot(sourcePid: sourcePid);
      await _loadPage(1, scrollToOffset: 0);
    }
  }

  Future<void> _returnToPreviousLocation() async {
    if (_jumpStack.isEmpty) return;
    final snap = _jumpStack.last;
    _jumpStack.clear();
    setState(() {});
    if (snap.pid != null &&
        _filteredReplies().any((r) => r.pid == snap.pid)) {
      _scrollToPidOnCurrentPage(snap.pid!);
      return;
    }
    if (snap.page >= _loadedStartPage && snap.page <= _loadedEndPage) {
      if (_scrollCtrl.hasClients) {
        final target = snap.offset.clamp(
          0.0,
          _scrollCtrl.position.maxScrollExtent,
        );
        await _scrollCtrl.animateTo(
          target,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      }
    } else {
      await _loadPage(
        snap.page,
        scrollToOffset: snap.offset,
        highlightPid: snap.pid,
      );
    }
  }

  Future<void> _jumpToPid(int pid, {int? sourcePid}) async {
    final currentReplies = _filteredReplies();
    if (currentReplies.any((r) => r.pid == pid)) {
      _pushJumpSnapshot(sourcePid: sourcePid);
      setState(() {});
      _scrollToPidOnCurrentPage(pid);
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('正在定位楼层...'),
        duration: Duration(milliseconds: 900),
      ),
    );
    try {
      final single = await ref.read(topicRepositoryProvider).getTopicByPid(pid);
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      final reply = single.replyList.values.firstOrNull;
      if (reply != null &&
          reply.tid == widget.tid &&
          reply.lou != null &&
          _onlyAuthorId == null) {
        final perPage = (_data?.replyPageRows ?? 20).clamp(1, 100);
        final targetPage = (reply.lou! ~/ perPage) + 1;
        _pushJumpSnapshot(sourcePid: sourcePid);
        await _loadPage(targetPage, highlightPid: pid);
        return;
      }
      await _showSingleReplyDialogWithData(pid, single);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('定位楼层失败: $e')));
      }
    }
  }

  Future<void> _toggleFavourite() async {
    final repo = ref.read(topicRepositoryProvider);
    try {
      if (_isFavourited) {
        await repo.deleteFavouriteTopic(widget.tid, 1);
        if (mounted) {
          setState(() => _isFavourited = false);
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('已取消收藏')));
        }
      } else {
        // 收藏夹选择器自己会给出成功/失败提示。
        final added = await showFavoriteFolderPicker(
          context: context,
          ref: ref,
          tid: widget.tid,
        );
        if (mounted && added) setState(() => _isFavourited = true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('操作失败: $e')));
      }
    }
  }

  Future<void> _toggleOnlyAuthor(int? targetAuthorId) async {
    if (targetAuthorId == null) return;
    setState(() {
      _onlyAuthorId =
          _onlyAuthorId == targetAuthorId ? null : targetAuthorId;
    });
    await _loadPage(1);
  }

  Future<void> _editUserNote(String uid, String displayName) async {
    final existing = ref.read(settingsProvider).userNotes[uid] ?? '';
    final ctrl = TextEditingController(text: existing);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('为 $displayName 添加备注'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '备注名称（留空则清除备注）',
            isDense: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null && mounted) {
      await ref.read(settingsProvider.notifier).setUserNote(uid, result);
    }
  }

  Future<void> _openReplyComposer({Reply? quoteReply}) async {
    final fid = _data?.topic.fid ?? widget.fid ?? 7;
    ReplyQuoteContext? quote;
    if (quoteReply != null && quoteReply.pid != null) {
      final user = _mergedUsers['${quoteReply.authorId}'];
      final rawName = user?.username ?? '';
      final fallbackName = quoteReply.authorId != null
          ? 'UID ${quoteReply.authorId}'
          : '匿名用户';
      final displayName = getShowName(
        rawName.isEmpty ? fallbackName : rawName,
      );
      final snippet = NgaContentParser.extractQuoteSnippet(quoteReply.content);
      quote = ReplyQuoteContext(
        pid: quoteReply.pid!,
        tid: widget.tid,
        authorName: displayName,
        rawAuthorName: rawName,
        snippet: snippet,
        authorId: quoteReply.authorId,
        lou: quoteReply.lou,
      );
    }
    final sent = await showReplyComposerSheet(
      context: context,
      fid: fid,
      tid: widget.tid,
      quote: quote,
    );
    if (sent == true && mounted) {
      await _loadPage(_maxPage, forceRefresh: true);
    }
  }

  Future<void> _react(Reply reply, bool isLike) async {
    if (reply.pid == null) return;
    try {
      final res = isLike
          ? await ref
                .read(topicRepositoryProvider)
                .likeReply(widget.tid, reply.pid!)
          : await ref
                .read(topicRepositoryProvider)
                .dislikeReply(widget.tid, reply.pid!);
      if (!mounted) return;
      setState(() {
        if (isLike) {
          reply.score += res.countChange;
        } else {
          reply.score2 = (reply.score2 ?? 0) + res.countChange;
        }
      });
      if (res.message.isNotEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(res.message)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('操作失败: $e')));
      }
    }
  }

  static const int _shareChoiceSingle = 1;
  static const int _shareChoicePrefix = 2;
  static const int _shareChoiceMainWithHot = 3;
  static const int _maxShareCardHotReplies = 5;

  ShareCardEntry _cardEntry(
    Reply reply,
    Map<int, String> quoteCache, {
    Map<String, User>? extraUsers,
    bool? isHotOverride,
  }) {
    final authorKey = '${reply.authorId}';
    final user = _mergedUsers[authorKey] ?? extraUsers?[authorKey];
    final name = getShowName(user?.username ?? '${reply.authorId ?? ''}');
    final ts = reply.postDateTimestamp;
    final timeText = ts != null && ts > 0
        ? code_utils.formatPostDate(ts * 1000)
        : (reply.postDate ?? '');
    final isHot =
        isHotOverride ??
        (reply.pid != null && _mergedHotReplies.contains(reply.pid));
    return ShareCardEntry(
      author: name,
      lou: reply.lou ?? 0,
      timeText: timeText,
      content: reply.content,
      authorId: reply.authorId,
      tid: reply.tid ?? widget.tid,
      pid: reply.pid,
      postDateTimestamp: ts,
      quoteBodyByPid: quoteCache,
      likeCount: reply.score,
      isHot: isHot,
    );
  }

  Reply? _findMainPost() {
    for (final r in _mergedReplies) {
      if (r.lou == 0) return r;
    }
    return null;
  }

  Future<void> _pushShareCard(
    String subject,
    List<Reply> replies, {
    Map<String, User>? extraUsers,
    bool markTrailingAsHot = false,
  }) async {
    if (!mounted || replies.isEmpty) return;
    // 用全部已加载楼层与额外拉取的楼层构建引用正文缓存，避免卡片丢失 Reply-to 引用内容。
    final quoteCache = NgaContentParser.buildQuoteBodyCache([
      for (final r in _mergedReplies) (pid: r.pid, content: r.content),
      for (final r in replies) (pid: r.pid, content: r.content),
    ]);
    if (!_offline) {
      final missingPids = <int>{};
      for (final r in replies) {
        for (final pid in NgaContentParser.extractReferencedPids(r.content)) {
          if (!quoteCache.containsKey(pid)) missingPids.add(pid);
        }
      }
      for (final pid in missingPids.take(5)) {
        try {
          final single = await ref
              .read(topicRepositoryProvider)
              .getTopicByPid(pid);
          final target = single.replyList.values.firstOrNull;
          if (target != null) {
            final snippet = NgaContentParser.extractQuoteSnippet(target.content);
            if (snippet.isNotEmpty) quoteCache[pid] = snippet;
          }
        } catch (_) {}
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      SpringOptionPageRoute<void>(
        builder: (_) => ShareCardPage(
          subject: subject,
          entries: [
            for (var i = 0; i < replies.length; i++)
              _cardEntry(
                replies[i],
                quoteCache,
                extraUsers: extraUsers,
                isHotOverride: markTrailingAsHot ? i > 0 : null,
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openMainWithHotShareCard(String subject, Reply mainPost) async {
    final loadedByPid = <int, Reply>{
      for (final r in _mergedReplies)
        if (r.pid != null) r.pid!: r,
    };
    final officialPids = _mergedHotReplies
        .where((pid) => pid != mainPost.pid)
        .toList();
    final fetchedByPid = <int, Reply>{};
    final extraUsers = <String, User>{};

    if (!_offline && officialPids.isNotEmpty) {
      final missingPids = officialPids
          .where((pid) => !loadedByPid.containsKey(pid))
          .take(8)
          .toList();
      if (missingPids.isNotEmpty) {
        final results = await Future.wait(
          missingPids.map((pid) async {
            try {
              final single = await ref
                  .read(topicRepositoryProvider)
                  .getTopicByPid(pid);
              Reply? matched;
              for (final r in single.replyList.values) {
                if (r.pid == pid) {
                  matched = r;
                  break;
                }
              }
              matched ??= single.replyList.values.firstOrNull;
              return (pid: pid, reply: matched, users: single.userList);
            } catch (_) {
              return (pid: pid, reply: null, users: const <String, User>{});
            }
          }),
        );
        for (final item in results) {
          extraUsers.addAll(item.users);
          if (item.reply != null) {
            fetchedByPid[item.pid] = item.reply!;
          }
        }
      }
    }

    final hotReplies = selectShareCardHotReplies(
      loadedReplies: _mergedReplies,
      officialHotPids: _mergedHotReplies,
      mainPostPid: mainPost.pid,
      fetchedOfficialReplies: fetchedByPid,
      maxCount: _maxShareCardHotReplies,
    );

    if (!mounted) return;
    if (hotReplies.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('暂未获取到热评，已仅生成主楼')),
      );
      await _pushShareCard(subject, [mainPost]);
      return;
    }

    await _pushShareCard(
      subject,
      [mainPost, ...hotReplies],
      extraUsers: extraUsers,
      markTrailingAsHot: true,
    );
  }

  Future<void> _openShareCard(Reply reply) async {
    final replies = _filteredReplies();
    var index = -1;
    for (var i = 0; i < replies.length; i++) {
      final same = reply.pid != null
          ? replies[i].pid == reply.pid
          : identical(replies[i], reply);
      if (same) {
        index = i;
        break;
      }
    }
    final subject = code_utils.unescapeHtml(
      _data?.topic.subject ?? widget.subject ?? '',
    );
    final mainPost = _findMainPost();
    final loadedPids = {
      for (final r in _mergedReplies)
        if (r.pid != null) r.pid!,
    };
    final usableOfficialPids = _mergedHotReplies
        .where(
          (pid) =>
              pid != mainPost?.pid && (!_offline || loadedPids.contains(pid)),
        )
        .toList();
    final fallbackHotCount = selectShareCardHotReplies(
      loadedReplies: _mergedReplies,
      officialHotPids: const {},
      mainPostPid: mainPost?.pid,
      maxCount: _maxShareCardHotReplies,
    ).length;
    final hasOfficialHot = usableOfficialPids.isNotEmpty;
    final canShareMainWithHot =
        mainPost != null && (hasOfficialHot || fallbackHotCount > 0);

    if (index <= 0 && !canShareMainWithHot) {
      await _pushShareCard(subject, [reply]);
      return;
    }
    if (!mounted) return;
    final hotCount = hasOfficialHot
        ? usableOfficialPids.length.clamp(1, _maxShareCardHotReplies)
        : fallbackHotCount;
    final hotSubtitle = hasOfficialHot
        ? '#0 主楼 + $hotCount 条官方热评'
        : '#0 主楼 + 前 $hotCount 条高赞回复';
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      sheetAnimationStyle: AppMotion.sheetAnimationStyle,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.crop_portrait),
              title: const Text('仅生成当前楼层'),
              subtitle: Text('#${reply.lou ?? (index >= 0 ? index : 0)} 单层卡片'),
              onTap: () => Navigator.of(ctx).pop(_shareChoiceSingle),
            ),
            if (canShareMainWithHot)
              ListTile(
                leading: const Icon(Icons.local_fire_department_outlined),
                title: const Text('生成主楼 + 热评'),
                subtitle: Text(hotSubtitle),
                onTap: () => Navigator.of(ctx).pop(_shareChoiceMainWithHot),
              ),
            if (index > 0)
              ListTile(
                leading: const Icon(Icons.article_outlined),
                title: Text('生成前 ${index + 1} 层'),
                subtitle: Text('#0 至 #${reply.lou ?? index}（含主楼）'),
                onTap: () => Navigator.of(ctx).pop(_shareChoicePrefix),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null) return;
    if (choice == _shareChoiceSingle) {
      await _pushShareCard(subject, [reply]);
    } else if (choice == _shareChoiceMainWithHot && mainPost != null) {
      await _openMainWithHotShareCard(subject, mainPost);
    } else {
      await _pushShareCard(subject, replies.sublist(0, index + 1));
    }
  }

  void _showPagePicker() {
    var target = _currentPage.toDouble();
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('跳转到页码'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('第 ${target.round()} 页 / 共 $_maxPage 页'),
              Slider(
                min: 1,
                max: _maxPage.toDouble().clamp(1, 9999),
                divisions: _maxPage > 1 ? _maxPage - 1 : 1,
                value: target.clamp(1, _maxPage.toDouble()),
                onChanged: (v) => setDialogState(() => target = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final page = target.round();
                Navigator.of(ctx).pop();
                if (page != _currentPage) {
                  _goToPage(page);
                }
              },
              child: const Text('跳转'),
            ),
          ],
        ),
      ),
    );
  }

  void _handleLink(String rawUrl, {int? sourcePid}) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    if (isNgaHost(uri.host) || rawUrl.startsWith('/')) {
      final path = uri.path;
      final q = uri.queryParameters;
      if (path.contains('read.php')) {
        final tid = int.tryParse(q['tid'] ?? '');
        final pid = int.tryParse(q['pid'] ?? '');
        if (pid != null) {
          _jumpToPid(pid, sourcePid: sourcePid);
          return;
        }
        if (tid != null) {
          Navigator.of(context).push(
            SpringOptionPageRoute<void>(
              builder: (_) => TopicDetailPage(tid: tid),
            ),
          );
          return;
        }
      } else if (path.contains('thread.php')) {
        final stid = int.tryParse(q['stid'] ?? '');
        final fid = stid ?? int.tryParse(q['fid'] ?? '');
        if (fid != null) {
          Navigator.of(context).push(
            SpringOptionPageRoute<void>(
              builder: (_) => ForumDetailPage(
                fid: fid,
                title: '版块 $fid',
                type: stid != null ? 1 : 0,
              ),
            ),
          );
          return;
        }
      } else if (path.contains('nuke.php') && q['func'] == 'ucp') {
        Navigator.of(context).push(
          SpringOptionPageRoute<void>(
            builder: (_) => UserProfilePage(
              uid: q['uid'],
              username: q['username'],
            ),
          ),
        );
        return;
      }
    }
    launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _handleQuoteTap(String? pidStr, String? tidStr, {int? sourcePid}) {
    final pid = int.tryParse(pidStr ?? '');
    if (pid != null) {
      _jumpToPid(pid, sourcePid: sourcePid);
      return;
    }
    final tid = int.tryParse(tidStr ?? '');
    if (tid != null) {
      if (tid == widget.tid) {
        _jumpToTopOfThread(sourcePid: sourcePid);
      } else {
        Navigator.of(context).push(
          SpringOptionPageRoute<void>(
            builder: (_) => TopicDetailPage(tid: tid),
          ),
        );
      }
    }
  }

  Future<void> _showSingleReplyDialogWithData(
    int pid,
    TopicDetailData data,
  ) async {
    if (data.replyList.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未找到该楼层')),
      );
      return;
    }
    final reply = data.replyList.values.first;
    final user = data.userList['${reply.authorId}'];
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(user?.username ?? '楼层 #$pid'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: ReplyCard(
              reply: reply,
              user: user,
              onReply: () {},
              onLike: () => _react(reply, true),
              onDislike: () => _react(reply, false),
              onTapLink: _handleLink,
            ),
          ),
        ),
        actions: [
          if (reply.tid != null && reply.tid != widget.tid)
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).push(
                  SpringOptionPageRoute<void>(
                    builder: (_) => TopicDetailPage(tid: reply.tid!),
                  ),
                );
              },
              child: const Text('打开原帖'),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveOffline() async {
    if (_offline) return;
    final t = _data?.topic;
    final opId = int.tryParse('${t?.authorId ?? ''}');
    final opName = opId != null ? _mergedUsers['$opId']?.username : null;
    final topic = Topic(
      tid: widget.tid,
      fid: t?.fid ?? widget.fid,
      subject: code_utils.unescapeHtml(t?.subject ?? widget.subject ?? ''),
      author: t?.author ?? opName,
      authorId: t?.authorId,
    );
    final messenger = ScaffoldMessenger.of(context);
    final result = await showSaveTopicDialog(
      context: context,
      topic: topic,
      repository: ref.read(topicRepositoryProvider),
      store: ref.read(savedTopicStoreProvider),
      initialPages: _onlyAuthorId == null ? _pagesData : null,
      baseUrl: ref.read(settingsProvider).baseUrlPreset.url,
    );
    if (!mounted || result == null) return;
    if (result.cancelled) {
      messenger.showSnackBar(const SnackBar(content: Text('已取消保存')));
      return;
    }
    if (result.error != null) {
      messenger.showSnackBar(
        SnackBar(content: Text('保存失败：${result.error}')),
      );
      return;
    }
    ref.invalidate(savedTopicIdsProvider);
    final imgText = result.imageCount > 0 ? ' · ${result.imageCount} 张图片' : '';
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          result.capped
              ? '已保存前 ${result.savedPages} 页$imgText（单次上限 ${result.savedPages} 页）'
              : '整帖已保存到离线列表（共 ${result.savedPages} 页$imgText）',
        ),
      ),
    );
  }

  Future<void> _openAllImages() async {
    if (_pagesData.isEmpty) return;
    final jumpPid = await Navigator.of(context).push<int>(
      SpringOptionPageRoute<int>(
        builder: (_) => TopicImagesPage(
          tid: widget.tid,
          subject: code_utils.unescapeHtml(
            _data?.topic.subject ?? widget.subject ?? '',
          ),
          initialPages: _pagesData,
          maxPage: _maxPage,
          onlyAuthorId: _onlyAuthorId,
          opAuthorId: int.tryParse('${_data?.topic.authorId ?? ''}'),
          offline: _offline,
        ),
      ),
    );
    if (jumpPid != null && mounted) {
      await _jumpToPid(jumpPid);
    }
  }

  Future<void> _autoLoadTreePages(int gen) async {
    if (_offline || !_treeMode || _treeAutoLoading) return;
    await waitForRouteTransition(
      _routeAnimation,
      maxWait: const Duration(milliseconds: 520),
    );
    if (!mounted || _offline || !_treeMode || _treeAutoLoading || gen != _loadGeneration) {
      return;
    }
    final targetEnd = math.min(_maxPage, _treeAutoLoadMaxPages);
    final pending = <int>[
      for (var p = 1; p <= targetEnd; p++)
        if (!_pagesData.containsKey(p)) p,
    ];
    if (pending.isEmpty) return;

    if (mounted) {
      setState(() => _treeAutoLoading = true);
    }
    final repo = ref.read(topicRepositoryProvider);
    try {
      for (var i = 0; i < pending.length; i += 3) {
        while (mounted &&
            _treeMode &&
            gen == _loadGeneration &&
            _scrollCtrl.hasClients &&
            _scrollCtrl.position.isScrollingNotifier.value) {
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
        if (!mounted || !_treeMode || gen != _loadGeneration) return;
        final batch = pending.sublist(i, math.min(i + 3, pending.length));
        final results = await Future.wait(
          batch.map((p) async {
            try {
              final d = await repo.getTopicDetail(
                widget.tid,
                p,
                authorId: _onlyAuthorId,
              );
              return (page: p, data: d);
            } catch (_) {
              return (page: p, data: null);
            }
          }),
        );
        if (!mounted || !_treeMode || gen != _loadGeneration) return;
        var changed = false;
        for (final item in results) {
          final d = item.data;
          if (d == null) continue;
          _pagesData[item.page] = d;
          if (item.page < _loadedStartPage) _loadedStartPage = item.page;
          if (d.maxPage > _maxPage) _maxPage = d.maxPage;
          changed = true;
        }
        while (_pagesData.containsKey(_loadedEndPage + 1)) {
          _loadedEndPage++;
        }
        if (changed) {
          _rebuildMergedCaches();
          setState(() {});
        }
      }
    } finally {
      if (mounted && gen == _loadGeneration) {
        setState(() => _treeAutoLoading = false);
      }
    }
  }

  void _toggleTreeMode() {
    _scrollVis.showAll();
    final next = !_treeMode;
    setState(() {
      _treeMode = next;
    });
    ref
        .read(settingsProvider.notifier)
        .setThreadReadMode(next ? ThreadReadMode.tree : ThreadReadMode.list);
    if (next && !_offline && _data != null && _maxPage > 1) {
      unawaited(_autoLoadTreePages(_loadGeneration));
    }
  }

  List<_InlineTreeEntry> _buildInlineTreeEntries(List<Reply> replies) {
    final tree = buildThreadedTree(
      replies,
      widget.tid,
      onlyAuthorId: _onlyAuthorId,
    );
    final entries = <_InlineTreeEntry>[];
    final main = tree.mainFloor;
    if (main != null) {
      entries.add(_InlineTreeEntry(kind: _InlineTreeKind.main, reply: main));
    }
    for (final node in tree.nodes) {
      entries.add(_InlineTreeEntry(kind: _InlineTreeKind.node, treeNode: node));
    }
    return entries;
  }

  Widget _buildFullReplyCard(
    Reply reply,
    Map<int, String> quoteCache, {
    bool compactTreeChild = false,
    bool treeGutterAttached = false,
    bool showDivider = true,
    String? contentOverride,
  }) {
    final user = _mergedUsers['${reply.authorId}'];
    final group = user?.groupId != null
        ? _mergedGroups['${user!.groupId}']?.name
        : null;
    final isHot = reply.pid != null && _mergedHotReplies.contains(reply.pid);
    final isHighlighted = reply.pid != null && reply.pid == _highlightedPid;
    final displayName = getShowName(
      user?.username ?? '${reply.authorId ?? ''}',
    );
    final uidStr = reply.authorId != null ? '${reply.authorId}' : '';

    return KeyedSubtree(
                      key: reply.pid != null ? _keyForPid(reply.pid!) : null,
                      child: ReplyCard(
                        reply: reply,
                        user: user,
                        groupName: group,
                        compactTreeChild: compactTreeChild,
                        treeGutterAttached: treeGutterAttached,
                        showDivider: showDivider,
                        contentOverride: contentOverride,
                        topicAuthorId: _data?.topic.authorId,
                        quoteBodyByPid: quoteCache,
                        users: _mergedUsers,
                        onTapCommentUser: (uid, username) {
                          Navigator.of(context).push(
                            SpringOptionPageRoute<void>(
                              builder: (_) => UserProfilePage(
                                uid: '$uid',
                                username: username,
                              ),
                            ),
                          );
                        },
                        isHot: isHot,
                        isHighlighted: isHighlighted,
                        isFilteringAuthor:
                            _onlyAuthorId != null &&
                            _onlyAuthorId == reply.authorId,
                        onReply: () => _openReplyComposer(quoteReply: reply),
                        onGenerateCard: () => _openShareCard(reply),
                        onLike: () => _react(reply, true),
                        onDislike: () => _react(reply, false),
                        onTapLink: (url) => _handleLink(url, sourcePid: reply.pid),
                        onTapQuote: (pidStr, tidStr) => _handleQuoteTap(
                          pidStr,
                          tidStr,
                          sourcePid: reply.pid,
                        ),
                        onViewProfile: reply.authorId != null
                            ? () {
                                Navigator.of(context).push(
                                  SpringOptionPageRoute<void>(
                                    builder: (_) => UserProfilePage(
                                      uid: uidStr,
                                      username: user?.username,
                                    ),
                                  ),
                                );
                              }
                            : null,
                        onOnlyThisAuthor: reply.authorId != null
                            ? () => _toggleOnlyAuthor(reply.authorId)
                            : null,
                        onSendMessage: reply.authorId != null
                            ? () {
                                final account =
                                    ref.read(accountProvider).value?.activeUser;
                                if (account == null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('请先登录后再发送私信'),
                                    ),
                                  );
                                  return;
                                }
                                showDialog<bool>(
                                  context: context,
                                  builder: (_) => SendMessageDialog(
                                    recipientUid: uidStr,
                                    recipientName: displayName,
                                  ),
                                );
                              }
                            : null,
                        onToggleFollow: reply.authorId != null
                            ? () async {
                                final messenger = ScaffoldMessenger.of(context);
                                final wasFollowed = ref
                                    .read(settingsProvider)
                                    .followedUsers
                                    .containsKey(uidStr);
                                await ref
                                    .read(settingsProvider.notifier)
                                    .toggleFollowUser(uidStr, displayName);
                                if (mounted) {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        wasFollowed
                                            ? '已取消关注 $displayName'
                                            : '已关注 $displayName',
                                      ),
                                    ),
                                  );
                                }
                              }
                            : null,
                        onEditNote: reply.authorId != null
                            ? () => _editUserNote(uidStr, displayName)
                            : null,
                        onBlockUser: user?.username != null
                            ? () async {
                                final messenger = ScaffoldMessenger.of(context);
                                await ref
                                    .read(settingsProvider.notifier)
                                    .addBlockUser(user!.username!);
                                if (mounted) {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text('已屏蔽 ${user.username}'),
                                    ),
                                  );
                                }
                              }
                            : null,
                      ),
    );
  }

  void _handleMenuAction(String action) {
    final opId = int.tryParse('${_data?.topic.authorId ?? ''}');
    switch (action) {
      case 'only_op':
        _toggleOnlyAuthor(opId);
      case 'tree':
        _toggleTreeMode();
      case 'all_images':
        _openAllImages();
      case 'save_offline':
        _saveOffline();
      case 'fav':
        _toggleFavourite();
      case 'card':
        final replies = _filteredReplies();
        if (replies.isNotEmpty) _openShareCard(replies.first);
      case 'top':
        _jumpToTopOfThread();
      case 'jump_page':
        _showPagePicker();
      case 'browser':
        final url =
            '${ref.read(settingsProvider).baseUrlPreset.url}read.php?tid=${widget.tid}&page=$_currentPage';
        launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ThreadReadMode>(
      settingsProvider.select((s) => s.threadReadMode),
      (_, nextMode) {
        final next = nextMode == ThreadReadMode.tree;
        if (mounted && _treeMode != next) {
          setState(() => _treeMode = next);
        }
      },
    );
    final blockMatcher = ref.watch(blockMatcherProvider);
    final isSavedOffline = ref.watch(
      savedTopicIdsProvider.select((v) => v.value?.contains(widget.tid) ?? false),
    );
    final rawSubject = _data?.topic.subject?.trim();
    final fallbackSubject = widget.subject?.trim();
    final subject = code_utils.unescapeHtml(
      (rawSubject != null && rawSubject.isNotEmpty)
          ? rawSubject
          : (fallbackSubject != null && fallbackSubject.isNotEmpty)
          ? fallbackSubject
          : '帖子详情',
    );
    final forumName = _data?.topic.parent?.name;
    final forumFid = _data?.topic.fid ?? widget.fid;

    final derivedKey = (
      _mergedRepliesVersion,
      _onlyAuthorId,
      _treeMode,
      blockMatcher,
    );
    if (_derivedViewKey != derivedKey) {
      _cachedFilteredReplies = _mergedReplies.where((r) {
        final user = _mergedUsers['${r.authorId}'];
        return !blockMatcher.matchesReply(r, username: user?.username);
      }).toList(growable: false);
      _cachedTreeEntries = _treeMode
          ? _buildInlineTreeEntries(_cachedFilteredReplies)
          : const <_InlineTreeEntry>[];
      _derivedViewKey = derivedKey;
    }

    final replies = _cachedFilteredReplies;
    final quoteCache = _cachedQuoteCache;
    final treeEntries = _cachedTreeEntries;
    final bodyItemCount = _treeMode ? treeEntries.length : replies.length;

    final lastJump = _jumpStack.lastOrNull;
    final scheme = Theme.of(context).colorScheme;
    final opId = int.tryParse('${_data?.topic.authorId ?? ''}');

    final statusBarHeight = MediaQuery.paddingOf(context).top;
    final topBarHeight = statusBarHeight + kToolbarHeight;
    final appBarWidget = AppBar(
      scrolledUnderElevation: 0,
        leading: widget.embedded
            ? (widget.onClose != null
                  ? IconButton(
                      tooltip: '关闭详情',
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close),
                    )
                  : null)
            : null,
        titleSpacing: 0,
        title: GestureDetector(
          key: const Key('topic_detail_appbar_top_tap'),
          behavior: HitTestBehavior.opaque,
          onTap: _jumpToTopOfThread,
          child: const SizedBox(
            width: double.infinity,
            height: kToolbarHeight,
          ),
        ),
        actions: [
          IconButton(
            tooltip: _treeMode ? '切换为常规列表阅读' : '切换为递进树阅读',
            onPressed: _toggleTreeMode,
            icon: Icon(
              _treeMode
                  ? Icons.list_alt_outlined
                  : Icons.account_tree_outlined,
            ),
          ),
          SpringPopupMenuButton<String>(
            tooltip: '帖子选项',
            onSelected: _handleMenuAction,
            itemBuilder: (_) => [
              SpringPopupMenuItem(
                value: 'only_op',
                icon: Icons.person_outline,
                label: _onlyAuthorId == null ? '只看楼主' : '查看全部楼层',
              ),
              const SpringPopupMenuItem(
                value: 'all_images',
                icon: Icons.photo_library_outlined,
                label: '查看全部图片',
              ),
              if (!_offline)
                SpringPopupMenuItem(
                  value: 'save_offline',
                  icon: isSavedOffline
                      ? Icons.offline_pin_outlined
                      : Icons.download_outlined,
                  label: isSavedOffline ? '更新离线副本' : '保存整帖',
                ),
              SpringPopupMenuItem(
                value: 'fav',
                icon: _isFavourited ? Icons.bookmark : Icons.bookmark_border,
                label: _isFavourited ? '取消收藏' : '收藏帖子',
              ),
              const SpringPopupMenuItem(
                value: 'card',
                icon: Icons.share_outlined,
                label: '生成主楼卡片',
              ),
              const SpringPopupMenuItem(
                value: 'top',
                icon: Icons.vertical_align_top,
                label: '回到第 1 页主楼',
              ),
              if (_maxPage > 1)
                const SpringPopupMenuItem(
                  value: 'jump_page',
                  icon: Icons.find_in_page_outlined,
                  label: '跳转页码',
                ),
              const SpringPopupMenuItem(
                value: 'browser',
                icon: Icons.open_in_browser,
                label: '在浏览器打开',
              ),
            ],
          ),
        ],
      );

    return Scaffold(
      body: Stack(
        children: [
          if (_loading && _data == null)
            Padding(
              padding: EdgeInsets.only(top: topBarHeight),
              child: _TopicLoadingSkeleton(
                subject: widget.subject,
              ),
            )
          else if (_error != null && _data == null)
            Padding(
              padding: EdgeInsets.only(top: topBarHeight),
              child: ErrorRetryView(
                error: _error!,
                contextLabel: '帖子 tid=${widget.tid} page=$_currentPage',
                onRetry: () => _loadPage(_currentPage, forceRefresh: true),
              ),
            )
          else
            NotificationListener<ScrollNotification>(
              onNotification: _scrollVis.handleNotification,
              child: RefreshIndicator(
                edgeOffset: topBarHeight,
                onRefresh: () => _loadPage(_currentPage, forceRefresh: true),
                child: ListView.builder(
                  controller: _scrollCtrl,
                  physics: kAppBouncingScrollPhysics,
                  scrollCacheExtent: ScrollCacheExtent.pixels(
                    _expandedCacheExtent ? 1200 : 250,
                  ),
                  padding: EdgeInsets.only(top: topBarHeight, bottom: 100),
                itemCount: bodyItemCount + 2,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (forumName != null && forumName.isNotEmpty)
                                ActionChip(
                                  label: Text(forumName),
                                  visualDensity: VisualDensity.compact,
                                  side: BorderSide.none,
                                  backgroundColor: scheme.surfaceContainerHigh,
                                  onPressed: forumFid != null
                                      ? () {
                                          Navigator.of(context).push(
                                            SpringOptionPageRoute<void>(
                                              builder: (_) => ForumDetailPage(
                                                fid: forumFid,
                                                title: forumName,
                                              ),
                                            ),
                                          );
                                        }
                                      : null,
                                ),
                              if (_offline)
                                Chip(
                                  avatar: const Icon(
                                    Icons.offline_pin_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('离线副本'),
                                  visualDensity: VisualDensity.compact,
                                  side: BorderSide.none,
                                  backgroundColor: scheme.secondaryContainer,
                                ),
                              if (_onlyAuthorId != null)
                                InputChip(
                                  label: const Text('只看此人中'),
                                  visualDensity: VisualDensity.compact,
                                  onDeleted: () =>
                                      _toggleOnlyAuthor(_onlyAuthorId),
                                ),
                            ],
                          ),
                          if (subject.trim().isNotEmpty) ...[
                            const SizedBox(height: 8),
                            SelectableText(
                              subject,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 18,
                                    height: 1.35,
                                  ),
                            ),
                          ],
                          if (_anyPartialTruncated)
                            Container(
                              margin: const EdgeInsets.only(top: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.tertiaryContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    size: 18,
                                    color: scheme.onTertiaryContainer,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'NGA 服务端仅返回部分数据（可能受账号威望/风控截断），已自动恢复已收到楼层。',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: scheme.onTertiaryContainer,
                                          ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        _handleMenuAction('browser'),
                                    child: const Text('浏览器打开'),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    );
                  }

                  if (index == bodyItemCount + 1) {
                    if (_loadingMore) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              SizedBox(width: 10),
                              Text('正在加载下一页...'),
                            ],
                          ),
                        ),
                      );
                    }
                    if (_loadMoreError != null) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 16,
                        ),
                        child: Center(
                          child: OutlinedButton.icon(
                            onPressed: _loadNextPage,
                            icon: const Icon(Icons.refresh, size: 18),
                            label: Text('第 ${_loadedEndPage + 1} 页加载失败，点击重试'),
                          ),
                        ),
                      );
                    }
                    if (_loadedEndPage < _maxPage) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: TextButton(
                            onPressed: _loadNextPage,
                            child: Text(
                              '继续加载第 ${_loadedEndPage + 1} / $_maxPage 页',
                            ),
                          ),
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: Text(
                          '— 已加载全部 $_maxPage 页 —',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    );
                  }

                  if (_treeMode) {
                    final entry = treeEntries[index - 1];
                    switch (entry.kind) {
                      case _InlineTreeKind.main:
                        return RepaintBoundary(
                          child: _buildFullReplyCard(entry.reply!, quoteCache),
                        );
                      case _InlineTreeKind.node:
                        final node = entry.treeNode!;
                        final isChild = node.depth > 0;
                        final trimmedContent = stripLeadingParentQuote(
                          node.reply.content,
                          node.parentPid,
                          stripMainFloor: true,
                          currentTid: widget.tid,
                        );
                        return RepaintBoundary(
                          child: ThreadedTreeTile(
                            node: node,
                            child: _buildFullReplyCard(
                              node.reply,
                              quoteCache,
                              compactTreeChild: isChild,
                              treeGutterAttached: true,
                              showDivider: false,
                              contentOverride: trimmedContent,
                            ),
                          ),
                        );
                    }
                  }

                  final reply = replies[index - 1];
                  return RepaintBoundary(
                    child: _buildFullReplyCard(reply, quoteCache),
                  );
                },
              ),
            ),
          ),
          // 状态栏底层遮罩：顶部标题栏滑出隐藏时，避免正文内容与系统状态栏图标重叠
          if (statusBarHeight > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: statusBarHeight,
              child: IgnorePointer(
                child: ColoredBox(
                  color: scheme.surface.withValues(alpha: 0.92),
                ),
              ),
            ),
          // 顶部标题栏：下滑平滑收起，上滑或回顶立即滑出
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ValueListenableBuilder<bool>(
              valueListenable: _scrollVis.appBarVisible,
              builder: (context, visible, child) => IgnorePointer(
                ignoring: !visible,
                child: AnimatedSlide(
                  offset: visible ? Offset.zero : const Offset(0, -1),
                  duration: const Duration(milliseconds: 240),
                  curve: visible ? Curves.easeOutCubic : Curves.easeInCubic,
                  child: AnimatedOpacity(
                    opacity: visible ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    child: child,
                  ),
                ),
              ),
              child: RepaintBoundary(child: appBarWidget),
            ),
          ),
          if (_data != null)
            Positioned(
              left: 0,
              right: 84,
              bottom: 14,
              child: ValueListenableBuilder<bool>(
                valueListenable: _scrollVis.controlsVisible,
                builder: (context, visible, child) => IgnorePointer(
                  ignoring: !visible,
                  child: AnimatedSlide(
                    offset: visible ? Offset.zero : const Offset(0, 1.8),
                    duration: const Duration(milliseconds: 240),
                    curve: visible ? Curves.easeOutCubic : Curves.easeInCubic,
                    child: AnimatedOpacity(
                      opacity: visible ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                      child: child,
                    ),
                  ),
                ),
                child: RepaintBoundary(
                  child: SafeArea(
                  top: false,
                  child: Center(
                    child: Material(
                    elevation: 3,
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(28),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ValueListenableBuilder<int>(
                            valueListenable: _currentPageNotifier,
                            builder: (context, currentPage, _) {
                              return Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: '上一页',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: currentPage > 1 && !_loading
                                        ? () => _goToPage(currentPage - 1)
                                        : null,
                                    icon: const Icon(
                                      Icons.chevron_left,
                                      size: 20,
                                    ),
                                  ),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: _maxPage > 1
                                        ? _showPagePicker
                                        : null,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 6,
                                      ),
                                      child: Text(
                                        '$currentPage / $_maxPage',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '下一页',
                                    visualDensity: VisualDensity.compact,
                                    onPressed:
                                        currentPage < _maxPage && !_loading
                                        ? () => _goToPage(currentPage + 1)
                                        : null,
                                    icon: const Icon(
                                      Icons.chevron_right,
                                      size: 20,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '刷新当前页',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _loading
                                        ? null
                                        : () => _loadPage(
                                            currentPage,
                                            scrollToOffset:
                                                _currentScrollOffset,
                                            forceRefresh: true,
                                          ),
                                    icon: _loading
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.refresh, size: 19),
                                  ),
                                ],
                              );
                            },
                          ),
                          SpringPopupMenuButton<String>(
                            tooltip: '快捷操作',
                            padding: EdgeInsets.zero,
                            icon: const Icon(Icons.more_vert, size: 19),
                            onSelected: _handleMenuAction,
                            itemBuilder: (_) => [
                              if (opId != null)
                                SpringPopupMenuItem(
                                  value: 'only_op',
                                  icon: Icons.person_outline,
                                  label: _onlyAuthorId == null
                                      ? '只看楼主'
                                      : '查看全部楼层',
                                ),
                              const SpringPopupMenuItem(
                                value: 'all_images',
                                icon: Icons.photo_library_outlined,
                                label: '查看全部图片',
                              ),
                              if (!_offline)
                                SpringPopupMenuItem(
                                  value: 'save_offline',
                                  icon: isSavedOffline
                                      ? Icons.offline_pin_outlined
                                      : Icons.download_outlined,
                                  label: isSavedOffline ? '更新离线副本' : '保存整帖',
                                ),
                              SpringPopupMenuItem(
                                value: 'fav',
                                icon: _isFavourited
                                    ? Icons.bookmark
                                    : Icons.bookmark_border,
                                label: _isFavourited ? '取消收藏' : '收藏帖子',
                              ),
                              const SpringPopupMenuItem(
                                value: 'top',
                                icon: Icons.vertical_align_top,
                                label: '回到第 1 页主楼',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              ),
            ),
          ),
          if (_data != null)
            Positioned(
              right: 16,
              bottom: 14,
              child: ValueListenableBuilder<bool>(
                valueListenable: _scrollVis.controlsVisible,
                builder: (context, visible, child) => IgnorePointer(
                  ignoring: !visible,
                  child: AnimatedSlide(
                    offset: visible ? Offset.zero : const Offset(0, 1.8),
                    duration: const Duration(milliseconds: 240),
                    curve: visible ? Curves.easeOutCubic : Curves.easeInCubic,
                    child: AnimatedOpacity(
                      opacity: visible ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                      child: child,
                    ),
                  ),
                ),
                child: RepaintBoundary(
                  child: SafeArea(
                  top: false,
                  child: PressScale(
                    style: AppPress.action,
                    child: FloatingActionButton(
                    heroTag: 'reply-fab-${widget.tid}',
                    tooltip: lastJump != null
                        ? '返回跳转前（${lastJump.label}）'
                        : '发表回复',
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    onPressed: lastJump != null
                        ? _returnToPreviousLocation
                        : () => _openReplyComposer(),
                    child: Icon(lastJump != null ? Icons.undo : Icons.add),
                  ),
                  ),
                ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 为「主楼 + 热评」分享卡片挑选热评楼层：
/// 优先使用 NGA 官方热评（支持合并按 pid 拉取的跨页楼层），无官方热评时回退为已加载的高赞回复（赞数 > 0）。
/// 排除主楼，按点赞数降序、楼层号升序排列，最多返回 [maxCount] 条。
List<Reply> selectShareCardHotReplies({
  required List<Reply> loadedReplies,
  required Set<int> officialHotPids,
  int? mainPostPid,
  Map<int, Reply> fetchedOfficialReplies = const {},
  int maxCount = 5,
}) {
  if (maxCount <= 0) return const [];
  bool isMainPost(Reply r) =>
      r.lou == 0 || (mainPostPid != null && r.pid == mainPostPid);

  int compareHot(Reply a, Reply b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    return (a.lou ?? 0).compareTo(b.lou ?? 0);
  }

  final loadedByPid = <int, Reply>{
    for (final r in loadedReplies)
      if (r.pid != null) r.pid!: r,
  };

  final official = <Reply>[];
  final seenPids = <int>{};
  for (final pid in officialHotPids) {
    if (mainPostPid != null && pid == mainPostPid) continue;
    final reply = loadedByPid[pid] ?? fetchedOfficialReplies[pid];
    if (reply == null || isMainPost(reply)) continue;
    if (reply.pid != null && !seenPids.add(reply.pid!)) continue;
    official.add(reply);
  }
  if (official.isNotEmpty) {
    official.sort(compareHot);
    return official.take(maxCount).toList();
  }

  final fallback = <Reply>[
    for (final r in loadedReplies)
      if (!isMainPost(r) && r.score > 0) r,
  ]..sort(compareHot);
  return fallback.take(maxCount).toList();
}

/// 首屏加载骨架屏：进场瞬间先展示列表已传入的完整标题与柔和楼层占位，消除白屏转圈体感。
class _TopicLoadingSkeleton extends StatelessWidget {
  const _TopicLoadingSkeleton({this.subject});

  final String? subject;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final cleanSubject = code_utils.unescapeHtml(subject ?? '').trim();
    final blockColor = scheme.surfaceContainerHighest.withValues(alpha: 0.72);

    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
      children: [
        const LinearProgressIndicator(minHeight: 2.5),
        const SizedBox(height: 14),
        if (cleanSubject.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              cleanSubject,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
        for (var i = 0; i < 3; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            color: scheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(radius: 16, backgroundColor: blockColor),
                      const SizedBox(width: 10),
                      Container(
                        width: 96,
                        height: 12,
                        decoration: BoxDecoration(
                          color: blockColor,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    height: 13,
                    decoration: BoxDecoration(
                      color: blockColor,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: i == 0 ? 220 : 170,
                    height: 13,
                    decoration: BoxDecoration(
                      color: blockColor,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
