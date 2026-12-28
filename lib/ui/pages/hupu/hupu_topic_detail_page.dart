import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/page_transitions.dart';
import '../../../core/scroll_behavior.dart';
import '../../../core/scroll_visibility_controller.dart';
import '../../../core/ui_motion.dart';
import '../../../data/hupu/hupu_models.dart';
import '../../../data/hupu/hupu_parser.dart';
import '../../../data/hupu/hupu_tree_builder.dart';
import '../../../providers/app_providers.dart';
import '../../widgets/error_retry_view.dart';
import '../../widgets/nga_html_view.dart';
import '../../widgets/spring_popup_menu.dart';
import '../share_card_page.dart';
import 'hupu_board_page.dart';
import 'hupu_login_page.dart';
import 'hupu_tree_tile.dart';
import 'hupu_video_player_page.dart';

/// 虎扑帖子详情页（全面对标 NGA TopicDetailPage 体验：
/// 0ms 缓存秒开 + 标题骨架 + 沉浸式滚动隐藏顶/底栏 + 悬浮翻页胶囊 + 递进脉络树 +
/// 只看楼主/只看任意作者 + 屏蔽过滤 + 主楼/单楼分享卡片 + 全贴图集含定位与批量保存 +
/// 引用跳楼与跳回 FAB + 长按选字与复制）。
class HupuTopicDetailPage extends ConsumerStatefulWidget {
  const HupuTopicDetailPage({
    super.key,
    required this.tid,
    this.initialTitle,
    this.boardName,
    this.embedded = false,
    this.onClose,
    this.initialTreeMode,
    this.initialPage,
    this.offlineRecord,
  });

  final String tid;
  final String? initialTitle;
  final String? boardName;
  final bool embedded;
  final VoidCallback? onClose;
  final bool? initialTreeMode;
  final int? initialPage;
  final HupuOfflineTopic? offlineRecord;

  @override
  ConsumerState<HupuTopicDetailPage> createState() =>
      _HupuTopicDetailPageState();
}

class _HupuTopicDetailPageState extends ConsumerState<HupuTopicDetailPage> {
  final ScrollController _scrollCtrl = ScrollController();
  final ScrollVisibilityController _scrollVis = ScrollVisibilityController();
  final Map<String, GlobalKey> _replyKeys = {};

  HupuTopicDetail? _detail;
  List<HupuReply> _replies = const [];
  int _repliesVersion = 0;
  Animation<double>? _routeAnimation;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  Object? _loadMoreError;
  int _page = 1;
  int _loadedStartPage = 1;
  int _maxPage = 1;
  int _loadGeneration = 0;

  // 派生视图缓存，避免 build() 每次重建都重复执行过滤、建树与全贴图片统计
  Object? _derivedCacheKey;
  List<HupuReply> _cachedUnblockedLights = const [];
  List<HupuReply> _cachedFilteredReplies = const [];
  List<HupuThreadedNode> _cachedLightTreeNodes = const [];
  List<HupuThreadedNode> _cachedTreeNodes = const [];
  int _cachedImagesCount = 0;

  bool _treeMode = false;
  bool _onlyOp = false;
  String? _onlyAuthorName;
  String? _highlightedPid;
  Timer? _highlightTimer;
  double? _jumpBackOffset;
  final Set<String> _lightedPids = <String>{};
  final Set<String> _lightingPids = <String>{};
  bool _historyRecorded = false;
  bool _isOfflineMode = false;
  bool _savingOffline = false;
  List<HupuTopicDetail> _offlinePages = const [];
  final Map<int, HupuTopicDetail> _loadedPagesCache = <int, HupuTopicDetail>{};

  bool get _hasAuthorFilter =>
      _onlyOp || (_onlyAuthorName != null && _onlyAuthorName!.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _treeMode = widget.initialTreeMode ?? ref.read(hupuTreeModeProvider);
    _scrollCtrl.addListener(_onScroll);

    // 延迟到首帧构建后记录已读，避免 initState 中同步修改 Riverpod Provider
    Future<void>.microtask(() {
      if (!mounted) return;
      unawaited(
        ref.read(hupuVisitedTopicIdsProvider.notifier).markVisited(widget.tid),
      );
    });

    final offline = widget.offlineRecord;
    if (offline != null && offline.pages.isNotEmpty) {
      _isOfflineMode = true;
      _offlinePages = List<HupuTopicDetail>.of(offline.pages);
      for (final pg in _offlinePages) {
        _loadedPagesCache[pg.page] = pg;
      }
      final first = _offlinePages.first;
      _detail = first;
      _replies = mergeHupuReplies(const <HupuReply>[], <HupuReply>[
        for (final pg in _offlinePages) ...pg.replies,
      ]).replies;
      _repliesVersion++;
      _loadedStartPage = _offlinePages.first.page;
      _page = _offlinePages.last.page;
      _maxPage = _offlinePages.last.maxPage < _offlinePages.length
          ? _offlinePages.length
          : _offlinePages.last.maxPage;
      _loading = false;
      return;
    }

    final startPage = (widget.initialPage ??
            ref.read(hupuHistoryProvider.notifier).lastPageFor(widget.tid))
        .clamp(1, 9999);

    // 命中内存热缓存时同步秒开
    final cached = ref
        .read(hupuRepositoryProvider)
        .getCachedTopicDetail(widget.tid, page: startPage);
    if (cached != null) {
      _detail = cached;
      _loadedPagesCache[startPage] = cached;
      _replies = List<HupuReply>.of(cached.replies);
      _repliesVersion++;
      _loadedStartPage = startPage;
      _page = startPage;
      _maxPage = cached.maxPage < startPage ? startPage : cached.maxPage;
      _loading = false;
      Future<void>.microtask(
        () => _recordHistoryIfNeeded(cached, page: startPage),
      );
    } else {
      _load(page: startPage, reset: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeAnimation = ModalRoute.of(context)?.animation;
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _scrollVis.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loading || _loadingMore || _loadMoreError != null) return;
    if (_page >= _maxPage) return;
    if (!_scrollCtrl.hasClients) return;
    if (_isOfflineMode) return;
    if (_scrollCtrl.position.extentAfter < 360) {
      _load(page: _page + 1, reset: false);
    }
  }

  Future<void> _load({
    required int page,
    required bool reset,
    bool forceRefresh = false,
    bool allowLeaveOffline = false,
  }) async {
    if (_isOfflineMode && !allowLeaveOffline) return;
    final gen = reset ? ++_loadGeneration : _loadGeneration;
    if (reset) {
      setState(() {
        _loading = true;
        _loadingMore = false;
        _error = null;
        _loadMoreError = null;
        _jumpBackOffset = null;
      });
    } else {
      setState(() {
        _loadingMore = true;
        _loadMoreError = null;
      });
    }

    try {
      final data = await ref
          .read(hupuRepositoryProvider)
          .fetchTopicDetail(
            widget.tid,
            page: page,
            forceRefresh: forceRefresh,
          );
      if (reset) {
        await waitForRouteTransition(
          _routeAnimation,
          maxWait: const Duration(milliseconds: 220),
        );
      }
      if (!mounted || gen != _loadGeneration) return;
      // 递进树翻页追加前，记录当前屏幕内锚点楼层的位置，防止跨页引用插到视口上方把已看楼层顶回眼前
      final viewportAnchor =
          (!reset && _detail != null && _treeMode && _scrollCtrl.hasClients && _scrollCtrl.offset > 0)
          ? _captureTreeViewportAnchor()
          : null;
      var addedCount = data.replies.length;
      setState(() {
        _isOfflineMode = false;
        _loadedPagesCache[page] = data;
        if (reset && forceRefresh) {
          _lightedPids.clear();
        }
        if (reset || _detail == null) {
          _detail = data;
          _replies = mergeHupuReplies(const <HupuReply>[], data.replies).replies;
          _loadedStartPage = page;
          _page = page;
          _maxPage = data.maxPage < page ? page : data.maxPage;
        } else {
          final merged = mergeHupuReplies(_replies, data.replies);
          _replies = merged.replies;
          addedCount = merged.addedCount;
          if (addedCount > 0) {
            _page = page;
            _maxPage = data.maxPage < page ? page : data.maxPage;
          } else {
            // 服务端返回全重复页或空页时立即截停，避免重复刷出相同楼层
            _maxPage = _page;
          }
        }
        _repliesVersion++;
        _loading = false;
        _loadingMore = false;
      });
      if (viewportAnchor != null && addedCount > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _restoreTreeViewportAnchor(viewportAnchor);
        });
      }
      _recordHistoryIfNeeded(_detail ?? data, page: _page);
    } catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        if (reset) {
          _error = e;
          _loading = false;
        } else {
          _loadMoreError = e;
          _loadingMore = false;
        }
      });
    }
  }

  Future<void> _toggleTreeMode() async {
    final next = !_treeMode;
    setState(() {
      _treeMode = next;
      _jumpBackOffset = null;
    });
    await ref.read(hupuTreeModeProvider.notifier).setEnabled(next);
  }

  void _toggleOnlyOp() {
    setState(() {
      _onlyAuthorName = null;
      _onlyOp = !_onlyOp;
      _jumpBackOffset = null;
    });
  }

  void _toggleOnlyAuthor(String author) {
    final trimmed = author.trim();
    if (trimmed.isEmpty) return;
    if (_detail != null && trimmed == _detail!.author.trim()) {
      _toggleOnlyOp();
      return;
    }
    setState(() {
      _onlyOp = false;
      _onlyAuthorName = _onlyAuthorName == trimmed ? null : trimmed;
      _jumpBackOffset = null;
    });
  }

  void _clearAuthorFilter() {
    setState(() {
      _onlyOp = false;
      _onlyAuthorName = null;
      _jumpBackOffset = null;
    });
  }

  Future<void> _blockAuthor(String author) async {
    final trimmed = author.trim();
    if (trimmed.isEmpty || trimmed == '虎扑JRs') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('匿名或默认昵称不支持按用户名屏蔽')),
      );
      return;
    }
    await ref.read(settingsProvider.notifier).addBlockUser(trimmed);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已屏蔽「$trimmed」')),
    );
  }

  GlobalKey _keyForReply(String pid) =>
      _replyKeys.putIfAbsent(pid, () => GlobalKey());

  ({String pid, double dy, int oldIndex})? _captureTreeViewportAnchor() {
    if (!_scrollCtrl.hasClients || _cachedTreeNodes.isEmpty) return null;
    final media = MediaQuery.maybeOf(context);
    final topEdge = (media?.padding.top ?? 0) + kToolbarHeight;
    final bottomEdge = media?.size.height ?? 900.0;
    ({String pid, double dy, int oldIndex})? fallback;
    for (var i = 0; i < _cachedTreeNodes.length; i++) {
      final pid = _cachedTreeNodes[i].reply.pid;
      final ctx = _replyKeys[pid]?.currentContext;
      if (ctx == null) continue;
      final ro = ctx.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
      final dy = ro.localToGlobal(Offset.zero).dy;
      fallback ??= (pid: pid, dy: dy, oldIndex: i);
      if (dy >= topEdge - 24 && dy < bottomEdge) {
        return (pid: pid, dy: dy, oldIndex: i);
      }
    }
    return fallback;
  }

  void _restoreTreeViewportAnchor(
    ({String pid, double dy, int oldIndex}) anchor, {
    bool allowEstimateFallback = true,
  }) {
    if (!mounted || !_treeMode || !_scrollCtrl.hasClients) return;
    final ctx = _replyKeys[anchor.pid]?.currentContext;
    final ro = ctx?.findRenderObject();
    if (ro is RenderBox && ro.attached && ro.hasSize) {
      final newDy = ro.localToGlobal(Offset.zero).dy;
      final delta = newDy - anchor.dy;
      // 翻页追加只会在锚点上方插入新回复（delta > 0），只做正向补偿，绝不反向回滚
      if (delta > 1.0) {
        final target = (_scrollCtrl.offset + delta).clamp(
          0.0,
          _scrollCtrl.position.maxScrollExtent,
        );
        if ((target - _scrollCtrl.offset).abs() > 0.5) {
          _scrollCtrl.jumpTo(target);
        }
      }
      return;
    }
    if (!allowEstimateFallback) return;
    // 若上方插入过多导致原锚点暂离渲染缓存区，先按新增节点数估算补偿，再在下一帧精调
    final newIndex = _cachedTreeNodes.indexWhere(
      (n) => n.reply.pid == anchor.pid,
    );
    if (newIndex > anchor.oldIndex) {
      final insertedAbove = newIndex - anchor.oldIndex;
      final estimated = (_scrollCtrl.offset + insertedAbove * 140.0).clamp(
        0.0,
        _scrollCtrl.position.maxScrollExtent,
      );
      _scrollCtrl.jumpTo(estimated);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _restoreTreeViewportAnchor(anchor, allowEstimateFallback: false);
      });
    }
  }

  Future<void> _jumpToReplyPid(String pid) async {
    final key = _replyKeys[pid];
    final targetCtx = key?.currentContext;
    if (targetCtx == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 1),
          content: Text('被引用楼层尚未加载到当前视图'),
        ),
      );
      return;
    }
    if (_scrollCtrl.hasClients) {
      setState(() {
        _jumpBackOffset = _scrollCtrl.offset;
        _highlightedPid = pid;
      });
    }
    await Scrollable.ensureVisible(
      targetCtx,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      alignment: 0.1,
    );
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() => _highlightedPid = null);
    });
  }

  Future<void> _jumpBack() async {
    final offset = _jumpBackOffset;
    setState(() => _jumpBackOffset = null);
    if (offset == null || !_scrollCtrl.hasClients) return;
    final clamped = offset.clamp(
      _scrollCtrl.position.minScrollExtent,
      _scrollCtrl.position.maxScrollExtent,
    );
    await _scrollCtrl.animateTo(
      clamped,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void _jumpToTop() {
    if (!_isOfflineMode && _loadedStartPage > 1) {
      _load(page: 1, reset: true);
      return;
    }
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  List<HupuImageItem> _collectAllImages() {
    final detail = _detail;
    if (detail == null) return const [];
    final items = <HupuImageItem>[];
    final seen = <String>{};

    void addFrom(
      String html,
      List<String>? precomputedUrls,
      String author,
      String floorLabel,
      String? pid,
    ) {
      final urls = precomputedUrls ?? HupuParser.extractImageUrls(html);
      for (final url in urls) {
        if (seen.add(url)) {
          items.add(
            HupuImageItem(
              url: url,
              author: author,
              floorLabel: floorLabel,
              pid: pid,
            ),
          );
        }
      }
    }

    addFrom(detail.contentHtml, detail.imageUrls, detail.author, '主贴', null);
    for (final r in detail.lights) {
      addFrom(
        r.contentHtml,
        r.imageUrls,
        r.author,
        r.floor != null ? '#${r.floor} 亮评' : '亮评',
        r.pid,
      );
    }
    for (final r in _replies) {
      addFrom(
        r.contentHtml,
        r.imageUrls,
        r.author,
        r.floor != null ? '#${r.floor}' : '回复',
        r.pid,
      );
    }
    return items;
  }

  Future<void> _openGallery() async {
    final images = _collectAllImages();
    final jumpPid = await Navigator.of(context).push<String>(
      SpringOptionPageRoute<String>(
        builder: (_) => HupuImageGalleryPage(
          title: _detail?.title ?? widget.initialTitle ?? '虎扑帖子',
          images: images,
          tid: widget.tid,
          opAuthor: _detail?.author,
          loadedPage: _page,
          maxPage: _maxPage,
        ),
      ),
    );
    if (jumpPid != null && jumpPid.isNotEmpty && mounted) {
      await _jumpToReplyPid(jumpPid);
    }
  }

  void _openMainShareCard() {
    final detail = _detail;
    if (detail == null) return;
    final entries = <ShareCardEntry>[
      ShareCardEntry(
        author: detail.author,
        lou: 0,
        timeText: detail.timeText ?? '主贴',
        content: detail.contentHtml.isNotEmpty
            ? detail.contentHtml
            : '<p>${detail.title}</p>',
        likeCount: detail.lightsCount,
        isRawHtml: true,
      ),
    ];

    // 优先带入官方亮评，最多 5 条；无亮评时回退为高点亮回复
    final hotList = detail.lights.isNotEmpty
        ? detail.lights.take(5).toList()
        : (_replies.where((r) => r.lights > 0).toList()
            ..sort((a, b) => b.lights.compareTo(a.lights)))
            .take(5)
            .toList();

    for (final r in hotList) {
      entries.add(
        ShareCardEntry(
          author: r.author,
          lou: r.floor ?? 0,
          timeText: r.timeText ?? '',
          content: r.contentHtml,
          likeCount: r.lights + (_lightedPids.contains(r.pid) ? 1 : 0),
          isHot: detail.lights.isNotEmpty,
          isRawHtml: true,
        ),
      );
    }

    Navigator.of(context).push(
      SpringOptionPageRoute<void>(
        builder: (_) => ShareCardPage(
          subject: detail.title,
          entries: entries,
        ),
      ),
    );
  }

  ShareCardEntry _replyToShareEntry(HupuReply reply, {bool isHot = false}) {
    final quoteBlock =
        (reply.quoteContentHtml != null && reply.quoteContentHtml!.isNotEmpty)
        ? '<blockquote>'
              '${reply.quoteAuthor != null && reply.quoteAuthor!.isNotEmpty ? '<strong>引用 @${reply.quoteAuthor}</strong><br/>' : ''}'
              '${reply.quoteContentHtml!}'
              '</blockquote>'
        : '';
    return ShareCardEntry(
      author: reply.author,
      lou: reply.floor ?? 0,
      timeText: reply.timeText ?? '',
      content: '$quoteBlock${reply.contentHtml}',
      likeCount: reply.lights + (_lightedPids.contains(reply.pid) ? 1 : 0),
      isHot: isHot,
      isRawHtml: true,
    );
  }

  Future<void> _openReplyShareCard(HupuReply reply, {bool isHot = false}) async {
    final title = _detail?.title ?? widget.initialTitle ?? '虎扑帖子';
    final idx = _replies.indexWhere((r) => r.pid == reply.pid);
    if (isHot || idx < 0 || _detail == null) {
      Navigator.of(context).push(
        SpringOptionPageRoute<void>(
          builder: (_) => ShareCardPage(
            subject: title,
            entries: [_replyToShareEntry(reply, isHot: isHot)],
          ),
        ),
      );
      return;
    }

    final totalFloors = idx + 2;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      sheetAnimationStyle: AppMotion.sheetAnimationStyle,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.crop_portrait_outlined),
              title: const Text('仅生成当前楼层'),
              onTap: () => Navigator.of(ctx).pop('single'),
            ),
            ListTile(
              leading: const Icon(Icons.view_agenda_outlined),
              title: Text('生成前 $totalFloors 层'),
              subtitle: const Text('包含主楼及之前楼层，适合分享完整讨论脉络'),
              onTap: () => Navigator.of(ctx).pop('prefix'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;

    if (choice == 'single') {
      Navigator.of(context).push(
        SpringOptionPageRoute<void>(
          builder: (_) => ShareCardPage(
            subject: title,
            entries: [_replyToShareEntry(reply)],
          ),
        ),
      );
      return;
    }

    final detail = _detail!;
    final entries = <ShareCardEntry>[
      ShareCardEntry(
        author: detail.author,
        lou: 0,
        timeText: detail.timeText ?? '',
        content: detail.contentHtml,
        likeCount: detail.lightsCount,
        isRawHtml: true,
      ),
      for (final r in _replies.take(idx + 1)) _replyToShareEntry(r),
    ];
    Navigator.of(context).push(
      SpringOptionPageRoute<void>(
        builder: (_) => ShareCardPage(
          subject: title,
          entries: entries,
        ),
      ),
    );
  }

  Future<void> _showPageJumpSheet() async {
    var selectedPage = _page.clamp(1, _maxPage);
    final target = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      sheetAnimationStyle: AppMotion.sheetAnimationStyle,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '快速跳转页面',
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '第 $selectedPage / $_maxPage 页',
                      style: Theme.of(ctx).textTheme.labelLarge?.copyWith(
                        color: Theme.of(ctx).colorScheme.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_maxPage > 1)
                  Slider(
                    value: selectedPage.toDouble(),
                    min: 1,
                    max: _maxPage.toDouble(),
                    divisions: (_maxPage - 1).clamp(1, 500),
                    label: '第 $selectedPage 页',
                    onChanged: (v) =>
                        setSheetState(() => selectedPage = v.round()),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      '当前共 1 页',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _jumpToTop();
                      },
                      icon: const Icon(Icons.vertical_align_top, size: 18),
                      label: const Text('回顶'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        if (_scrollCtrl.hasClients) {
                          _scrollCtrl.animateTo(
                            _scrollCtrl.position.maxScrollExtent,
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                          );
                        }
                      },
                      icon: const Icon(Icons.vertical_align_bottom, size: 18),
                      label: const Text('到底'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(selectedPage),
                      child: const Text('前往'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (target != null && target != _page && mounted) {
      await _load(page: target, reset: true);
    }
  }

  Future<void> _copyText(String text, {String label = '已复制内容'}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('没有可复制的文本内容')),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: trimmed));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(label)),
    );
  }

  Future<void> _openExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _recordHistoryIfNeeded(HupuTopicDetail detail, {int? page}) {
    if (!mounted) return;
    final currentPage = (page ?? _page).clamp(1, 9999);
    if (!_historyRecorded) {
      _historyRecorded = true;
      unawaited(
        ref
            .read(hupuHistoryProvider.notifier)
            .record(HupuSavedTopic.fromDetail(detail, lastPage: currentPage)),
      );
    } else {
      unawaited(
        ref
            .read(hupuHistoryProvider.notifier)
            .updatePage(detail.tid, currentPage),
      );
    }
  }

  /// 离线保存整帖（最多抓取前 50 页，对齐 NGA 离线副本机制）。
  Future<void> _saveOfflineTopic() async {
    if (_savingOffline) return;
    final detail = _detail;
    if (detail == null) return;
    setState(() => _savingOffline = true);
    try {
      final repo = ref.read(hupuRepositoryProvider);
      final targetMax = _maxPage.clamp(1, 50);
      final pages = <HupuTopicDetail>[];
      for (var pIdx = 1; pIdx <= targetMax; pIdx++) {
        final cached = _loadedPagesCache[pIdx];
        if (cached != null) {
          pages.add(cached);
        } else {
          try {
            final fetched = await repo.fetchTopicDetail(widget.tid, page: pIdx);
            _loadedPagesCache[pIdx] = fetched;
            pages.add(fetched);
          } catch (_) {
            // 单页抓取失败不阻断其余页离线保存
          }
        }
      }
      if (pages.isEmpty) {
        pages.add(detail);
      }
      final seenPids = <String>{};
      var totalReplies = 0;
      final seenImgs = <String>{};
      for (final pg in pages) {
        for (final url in HupuParser.extractImageUrls(pg.contentHtml)) {
          seenImgs.add(url);
        }
        for (final r in pg.replies) {
          if (seenPids.add(r.pid)) {
            totalReplies++;
            for (final url in HupuParser.extractImageUrls(r.contentHtml)) {
              seenImgs.add(url);
            }
          }
        }
      }
      final record = HupuOfflineTopic(
        tid: detail.tid,
        title: detail.title,
        author: detail.author,
        boardSlug: detail.boardSlug,
        boardName: detail.boardName ?? widget.boardName,
        savedAtMs: DateTime.now().millisecondsSinceEpoch,
        pages: pages,
        replyCount: totalReplies,
        imageCount: seenImgs.length,
      );
      await ref.read(hupuOfflineTopicsProvider.notifier).save(record);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已保存离线副本（${pages.length} 页 · $totalReplies 条回复 · ${seenImgs.length} 张图）',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('保存离线副本失败: $e')),
      );
    } finally {
      if (mounted) setState(() => _savingOffline = false);
    }
  }

  Future<void> _toggleFavourite() async {
    final detail = _detail;
    final topic = detail != null
        ? HupuSavedTopic.fromDetail(detail)
        : HupuSavedTopic(
            tid: widget.tid,
            title: widget.initialTitle ?? '虎扑帖子 #${widget.tid}',
            boardName: widget.boardName,
            savedAtMs: DateTime.now().millisecondsSinceEpoch,
          );
    final added = await ref
        .read(hupuFavouriteTopicsProvider.notifier)
        .toggle(topic);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 1),
        content: Text(added ? '已收藏到虎扑本地收藏' : '已取消收藏'),
      ),
    );
  }

  Future<void> _lightReply(HupuReply reply) async {
    if (_lightingPids.contains(reply.pid) || _lightedPids.contains(reply.pid)) {
      return;
    }
    final account = ref.read(hupuAccountProvider);
    if (account == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('点亮需要先登录虎扑账号'),
          action: SnackBarAction(
            label: '去登录',
            onPressed: () {
              Navigator.of(context).push(
                SpringOptionPageRoute<bool>(
                  builder: (_) => const HupuLoginPage(),
                ),
              );
            },
          ),
        ),
      );
      return;
    }

    setState(() => _lightingPids.add(reply.pid));
    final res = await ref
        .read(hupuRepositoryProvider)
        .lightReply(tid: widget.tid, pid: reply.pid);
    if (!mounted) return;
    setState(() {
      _lightingPids.remove(reply.pid);
      if (res.success) {
        _lightedPids.add(reply.pid);
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        action: res.needsWebFallback
            ? SnackBarAction(
                label: '前往网页',
                onPressed: () => _openExternalUrl(
                  _detail?.resolvedWebUrl ??
                      'https://bbs.hupu.com/${widget.tid}.html',
                ),
              )
            : null,
      ),
    );
  }

  Future<void> _showReplySheet({HupuReply? quote}) async {
    final account = ref.read(hupuAccountProvider);
    if (account == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('回复需要先登录虎扑账号'),
          action: SnackBarAction(
            label: '去登录',
            onPressed: () {
              Navigator.of(context).push(
                SpringOptionPageRoute<bool>(
                  builder: (_) => const HupuLoginPage(),
                ),
              );
            },
          ),
        ),
      );
      return;
    }

    final ctrl = TextEditingController();
    var submitting = false;

    final result = await showModalBottomSheet<HupuActionResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: AppMotion.sheetAnimationStyle,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    quote != null
                        ? '引用回复 @${quote.author}${quote.floor != null ? ' #${quote.floor}' : ''}'
                        : '回复虎扑帖子',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (quote != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      HupuParser.extractPlainText(quote.contentHtml),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    maxLines: 5,
                    minLines: 3,
                    decoration: const InputDecoration(
                      hintText: '输入回复内容…',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _openExternalUrl(
                            _detail?.resolvedWebUrl ??
                                'https://bbs.hupu.com/${widget.tid}.html',
                          );
                        },
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text('网页版回复'),
                      ),
                      const Spacer(),
                      FilledButton.icon(
                        onPressed: submitting
                            ? null
                            : () async {
                                final content = ctrl.text.trim();
                                if (content.isEmpty) return;
                                setSheetState(() => submitting = true);
                                final r = await ref
                                    .read(hupuRepositoryProvider)
                                    .postReply(
                                      tid: widget.tid,
                                      content: content,
                                      quotePid: quote?.pid,
                                    );
                                if (!r.success && r.needsWebFallback) {
                                  await Clipboard.setData(
                                    ClipboardData(text: content),
                                  );
                                }
                                if (ctx.mounted) {
                                  Navigator.of(ctx).pop(r);
                                }
                              },
                        icon: submitting
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.send_rounded, size: 16),
                        label: Text(submitting ? '发送中…' : '发送'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    ctrl.dispose();

    if (result == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.needsWebFallback
              ? '${result.message}（草稿已复制到剪贴板）'
              : result.message,
        ),
        action: result.needsWebFallback
            ? SnackBarAction(
                label: '前往网页',
                onPressed: () => _openExternalUrl(
                  _detail?.resolvedWebUrl ??
                      'https://bbs.hupu.com/${widget.tid}.html',
                ),
              )
            : null,
      ),
    );
    if (result.success) {
      await _load(page: _page, reset: true, forceRefresh: true);
    }
  }

  String _hupuUserKey(String author) => 'hupu:${author.trim()}';

  Future<void> _showEditUserNoteDialog(String author) async {
    final key = _hupuUserKey(author);
    final existing = ref.read(settingsProvider).userNotes[key] ?? '';
    final ctrl = TextEditingController(text: existing);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('为 $author 添加备注'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '备注名称（留空则清除备注）',
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null || !mounted) return;
    await ref.read(settingsProvider.notifier).setUserNote(key, saved);
  }

  Future<void> _showAuthorMenu(BuildContext anchorContext, String author) async {
    final trimmed = author.trim();
    if (trimmed.isEmpty) return;
    final isFilteringThis =
        (_onlyOp && _detail?.author.trim() == trimmed) ||
        _onlyAuthorName == trimmed;
    final canIdentify = trimmed != '虎扑JRs';
    final userKey = _hupuUserKey(trimmed);
    final settings = ref.read(settingsProvider);
    final isFollowed = settings.followedUsers.containsKey(userKey);
    final hasNote = (settings.userNotes[userKey] ?? '').trim().isNotEmpty;

    final action = await showSpringMenu<String>(
      context: anchorContext,
      anchorRect: captureWidgetRect(anchorContext),
      items: [
        SpringPopupMenuItem(
          value: 'only_author',
          label: isFilteringThis ? '查看全部楼层' : '只看此人',
          icon: isFilteringThis
              ? Icons.filter_alt_off
              : Icons.manage_search,
        ),
        if (canIdentify) ...[
          SpringPopupMenuItem(
            value: 'follow',
            label: isFollowed ? '取消关注' : '关注此人',
            icon: isFollowed
                ? Icons.person_remove_outlined
                : Icons.person_add_alt_1_outlined,
          ),
          SpringPopupMenuItem(
            value: 'note',
            label: hasNote ? '修改备注' : '添加备注',
            icon: Icons.sell_outlined,
          ),
          const SpringPopupMenuItem(
            value: 'block',
            label: '屏蔽此人',
            icon: Icons.block,
            destructive: true,
          ),
        ],
      ],
    );

    if (!mounted) return;
    if (action == 'only_author') {
      _toggleOnlyAuthor(trimmed);
    } else if (action == 'follow') {
      await ref
          .read(settingsProvider.notifier)
          .toggleFollowUser(userKey, trimmed);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 1),
          content: Text(isFollowed ? '已取消关注 $trimmed' : '已关注 $trimmed'),
        ),
      );
    } else if (action == 'note') {
      await _showEditUserNoteDialog(trimmed);
    } else if (action == 'block') {
      await _blockAuthor(trimmed);
    }
  }

  void _handleMenuAction(String value) {
    switch (value) {
      case 'only_op':
        _toggleOnlyOp();
      case 'all_images':
        _openGallery();
      case 'fav':
        _toggleFavourite();
      case 'card':
        _openMainShareCard();
      case 'save_offline':
        _saveOfflineTopic();
      case 'open_online':
        _load(page: 1, reset: true, forceRefresh: true, allowLeaveOffline: true);
      case 'copy_op':
        if (_detail != null) {
          final plain = HupuParser.extractPlainText(_detail!.contentHtml);
          final full = plain.isEmpty
              ? _detail!.title
              : '${_detail!.title}\n\n$plain';
          _copyText(full, label: '已复制主贴正文');
        }
      case 'top':
        _jumpToTop();
      case 'jump_page':
        _showPageJumpSheet();
      case 'refresh':
        _load(page: 1, reset: true, forceRefresh: true);
      case 'browser':
        _openExternalUrl(
          _detail?.resolvedWebUrl ?? 'https://bbs.hupu.com/${widget.tid}.html',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final readPrefs = ref.watch(
      settingsProvider.select(
        (s) => (s.fontScale, s.lineHeight, s.showFloorIpLocation),
      ),
    );
    final fontScale = readPrefs.$1;
    final lineHeight = readPrefs.$2;
    final showIp = readPrefs.$3;
    final blockMatcher = ref.watch(blockMatcherProvider);

    final title = _detail?.title ?? widget.initialTitle ?? '虎扑帖子';
    final boardName = _detail?.boardName ?? widget.boardName;

    final derivedKey = (
      _detail,
      _repliesVersion,
      _onlyOp,
      _onlyAuthorName,
      _treeMode,
      blockMatcher,
    );
    if (_derivedCacheKey != derivedKey) {
      bool isReplyAllowed(HupuReply r) {
        if (!blockMatcher.isEmpty) {
          if (blockMatcher.matchesUser(username: r.author)) {
            return false;
          }
          if (blockMatcher.matchesText(
            r.plainText ?? HupuParser.extractPlainText(r.contentHtml),
          )) {
            return false;
          }
        }
        return true;
      }

      _cachedUnblockedLights = _detail == null
          ? const <HupuReply>[]
          : _detail!.lights.where(isReplyAllowed).toList(growable: false);
      final unblockedReplies = _replies
          .where(isReplyAllowed)
          .toList(growable: false);

      _cachedFilteredReplies = _onlyOp
          ? unblockedReplies.where((r) => r.isOp).toList(growable: false)
          : (_onlyAuthorName != null && _onlyAuthorName!.isNotEmpty)
          ? unblockedReplies
                .where((r) => r.author.trim() == _onlyAuthorName)
                .toList(growable: false)
          : unblockedReplies;

      _cachedLightTreeNodes = _treeMode && !_hasAuthorFilter
          ? buildHupuThreadedTree(_cachedUnblockedLights)
          : const <HupuThreadedNode>[];
      _cachedTreeNodes = _treeMode
          ? buildHupuThreadedTree(_cachedFilteredReplies)
          : const <HupuThreadedNode>[];
      _cachedImagesCount = _detail == null ? 0 : _collectAllImages().length;
      _derivedCacheKey = derivedKey;
    }

    final unblockedLights = _cachedUnblockedLights;
    final filteredReplies = _cachedFilteredReplies;
    final lightTreeNodes = _cachedLightTreeNodes;
    final treeNodes = _cachedTreeNodes;
    final imagesCount = _cachedImagesCount;
    final isFavourited = ref.watch(
      hupuFavouriteTopicsProvider.select(
        (list) => list.any((t) => t.tid == widget.tid),
      ),
    );

    final statusBarHeight = MediaQuery.paddingOf(context).top;
    final topBarHeight = statusBarHeight + kToolbarHeight;

    final appBarWidget = AppBar(
      scrolledUnderElevation: 0,
      leading: widget.embedded && widget.onClose != null
          ? IconButton(
              tooltip: '关闭详情',
              onPressed: widget.onClose,
              icon: const Icon(Icons.close),
            )
          : null,
      titleSpacing: 0,
      title: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _jumpToTop,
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
              label: _onlyOp ? '查看全部楼层' : '只看楼主',
            ),
            SpringPopupMenuItem(
              value: 'all_images',
              icon: Icons.photo_library_outlined,
              label: '查看全部图片',
              trailingText: imagesCount > 0 ? '$imagesCount' : null,
            ),
            SpringPopupMenuItem(
              value: 'fav',
              icon: isFavourited ? Icons.bookmark : Icons.bookmark_border,
              label: isFavourited ? '取消收藏' : '收藏帖子',
            ),
            if (_detail != null)
              const SpringPopupMenuItem(
                value: 'card',
                icon: Icons.share_outlined,
                label: '生成主楼卡片',
              ),
            if (_detail != null)
              SpringPopupMenuItem(
                value: 'save_offline',
                icon: Icons.download_for_offline_outlined,
                label: ref
                        .read(hupuOfflineTopicsProvider.notifier)
                        .isSaved(widget.tid)
                    ? '更新离线副本'
                    : '保存整帖',
              ),
            if (_isOfflineMode)
              const SpringPopupMenuItem(
                value: 'open_online',
                icon: Icons.cloud_outlined,
                label: '打开原帖',
              ),
            if (_detail != null)
              const SpringPopupMenuItem(
                value: 'copy_op',
                icon: Icons.copy_outlined,
                label: '复制主贴正文',
              ),
            const SpringPopupMenuItem(
              value: 'top',
              icon: Icons.vertical_align_top,
              label: '回到第 1 页主楼',
            ),
            if (_maxPage > 1 && !_isOfflineMode)
              const SpringPopupMenuItem(
                value: 'jump_page',
                icon: Icons.find_in_page_outlined,
                label: '跳转页码',
              ),
            const SpringPopupMenuItem(
              value: 'refresh',
              icon: Icons.refresh,
              label: '刷新本帖',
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
          if (_loading && _detail == null)
            Padding(
              padding: EdgeInsets.only(top: topBarHeight),
              child: _HupuLoadingSkeleton(title: title, boardName: boardName),
            )
          else if (_error != null && _detail == null)
            Padding(
              padding: EdgeInsets.only(top: topBarHeight),
              child: ErrorRetryView(
                error: _error!,
                onRetry: () => _load(page: 1, reset: true, forceRefresh: true),
              ),
            )
          else
            NotificationListener<ScrollNotification>(
              onNotification: _scrollVis.handleNotification,
              child: RefreshIndicator(
                edgeOffset: topBarHeight,
                notificationPredicate: (_) => !_isOfflineMode,
                onRefresh: () =>
                    _load(page: 1, reset: true, forceRefresh: true),
                child: SelectionArea(
                  child: CustomScrollView(
                    controller: _scrollCtrl,
                    physics: kAppBouncingScrollPhysics,
                    scrollCacheExtent: ScrollCacheExtent.pixels(1200),
                    slivers: [
                    SliverToBoxAdapter(
                      child: SizedBox(height: topBarHeight),
                    ),
                    // 顶部版块、状态标签与帖子标题（完全对齐 NGA TopicDetailPage 排版）
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if ((boardName != null && boardName.isNotEmpty) ||
                                _isOfflineMode ||
                                _hasAuthorFilter)
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (boardName != null && boardName.isNotEmpty)
                                    ActionChip(
                                      label: Text(boardName),
                                      visualDensity: VisualDensity.compact,
                                      side: BorderSide.none,
                                      backgroundColor:
                                          scheme.surfaceContainerHigh,
                                      onPressed: (_detail?.boardSlug != null &&
                                              _detail!.boardSlug!.isNotEmpty)
                                          ? () {
                                              Navigator.of(context).push(
                                                SpringOptionPageRoute<void>(
                                                  builder: (_) => HupuBoardPage(
                                                    slug: _detail!.boardSlug!,
                                                    title: boardName,
                                                  ),
                                                ),
                                              );
                                            }
                                          : null,
                                    ),
                                  if (_isOfflineMode)
                                    Chip(
                                      avatar: const Icon(
                                        Icons.offline_pin_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('离线副本'),
                                      visualDensity: VisualDensity.compact,
                                      side: BorderSide.none,
                                      backgroundColor:
                                          scheme.secondaryContainer,
                                    ),
                                  if (_onlyOp)
                                    InputChip(
                                      label: const Text('只看楼主中'),
                                      visualDensity: VisualDensity.compact,
                                      onDeleted: _clearAuthorFilter,
                                    ),
                                  if (_onlyAuthorName != null &&
                                      _onlyAuthorName!.isNotEmpty)
                                    InputChip(
                                      label: Text('只看：$_onlyAuthorName'),
                                      visualDensity: VisualDensity.compact,
                                      onDeleted: _clearAuthorFilter,
                                    ),
                                ],
                              ),
                            if (title.trim().isNotEmpty) ...[
                              const SizedBox(height: 8),
                              SelectableText(
                                title,
                                style: textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 18,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    // 主贴卡片
                    SliverToBoxAdapter(
                      child: _buildOpCard(
                        context,
                        _detail!,
                        title: title,
                        fontScale: fontScale,
                        lineHeight: lineHeight,
                        showIp: showIp,
                      ),
                    ),

                    // 亮评区（未开启作者筛选时展示）
                    if (!_hasAuthorFilter && unblockedLights.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                          child: Row(
                            children: [
                              Icon(
                                Icons.thumb_up_outlined,
                                size: 18,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '亮了 (${unblockedLights.length})',
                                style: textTheme.titleSmall?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_treeMode)
                        SliverList.builder(
                          itemCount: lightTreeNodes.length,
                          itemBuilder: (context, index) {
                            final node = lightTreeNodes[index];
                            return RepaintBoundary(
                              key: ValueKey('hupu_light_tree_${node.reply.pid}'),
                              child: HupuThreadedTreeTile(
                                node: node,
                                child: _buildReplyCard(
                                  context,
                                  node.reply,
                                  isLightSection: true,
                                  fontScale: fontScale,
                                  lineHeight: lineHeight,
                                  showIp: showIp,
                                  hideRedundantQuote: node.depth > 0,
                                  treeGutterAttached: true,
                                  compactTreeChild: node.depth > 0,
                                  showDivider: false,
                                ),
                              ),
                            );
                          },
                        )
                      else
                        SliverList.builder(
                          itemCount: unblockedLights.length,
                          itemBuilder: (context, index) => RepaintBoundary(
                            child: _buildReplyCard(
                              context,
                              unblockedLights[index],
                              isLightSection: true,
                              fontScale: fontScale,
                              lineHeight: lineHeight,
                              showIp: showIp,
                            ),
                          ),
                        ),
                    ],

                    // 全部回复 / 脉络视图头部
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                        child: Row(
                          children: [
                            Icon(
                              _treeMode
                                  ? Icons.account_tree_outlined
                                  : Icons.forum_outlined,
                              size: 18,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _treeMode
                                  ? '脉络回复 (${treeNodes.length})'
                                  : '全部回复 (${filteredReplies.length})',
                              style: textTheme.titleSmall?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    if (_treeMode)
                      if (treeNodes.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 28),
                            child: Center(
                              child: Text(
                                _hasAuthorFilter
                                    ? '当前已加载页中该作者暂无更多回复'
                                    : '暂无回复',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        SliverList.builder(
                          itemCount: treeNodes.length,
                          itemBuilder: (context, index) {
                            final node = treeNodes[index];
                            return RepaintBoundary(
                              key: ValueKey('hupu_tree_${node.reply.pid}'),
                              child: HupuThreadedTreeTile(
                                node: node,
                                child: _buildReplyCard(
                                  context,
                                  node.reply,
                                  isLightSection: false,
                                  fontScale: fontScale,
                                  lineHeight: lineHeight,
                                  showIp: showIp,
                                  hideRedundantQuote: node.depth > 0,
                                  treeGutterAttached: true,
                                  compactTreeChild: node.depth > 0,
                                  showDivider: false,
                                ),
                              ),
                            );
                          },
                        )
                    else if (filteredReplies.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Center(
                            child: Text(
                              _hasAuthorFilter
                                  ? '当前已加载页中该作者暂无更多回复'
                                  : '暂无回复',
                              style: textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      SliverList.builder(
                        itemCount: filteredReplies.length,
                        itemBuilder: (context, index) => RepaintBoundary(
                          child: _buildReplyCard(
                            context,
                            filteredReplies[index],
                            isLightSection: false,
                            fontScale: fontScale,
                            lineHeight: lineHeight,
                            showIp: showIp,
                          ),
                        ),
                      ),

                    // 底部翻页状态（为悬浮胶囊底栏留出安全间距）
                    SliverToBoxAdapter(child: _buildFooter(scheme)),
                    const SliverPadding(padding: EdgeInsets.only(bottom: 100)),
                  ],
                ),
                ),
              ),
            ),

          // 状态栏底层遮罩：顶部标题栏滑出隐藏时，避免正文与状态栏图标重叠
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

          // 顶部标题栏：下滑平滑收起，上滑或回顶立即滑出（对标 NGA TopicDetailPage）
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

          // 底部悬浮翻页胶囊底栏（完全复刻 NGA TopicDetailPage 交互）
          if (_detail != null)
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
                              IconButton(
                                tooltip: '上一页',
                                visualDensity: VisualDensity.compact,
                                onPressed:
                                    !_isOfflineMode && _page > 1 && !_loading
                                    ? () => _load(page: _page - 1, reset: true)
                                    : null,
                                icon: const Icon(Icons.chevron_left, size: 20),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: !_isOfflineMode && _maxPage > 1
                                    ? _showPageJumpSheet
                                    : null,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 6,
                                  ),
                                  child: Text(
                                    '$_page / $_maxPage',
                                    style: textTheme.labelMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: '下一页',
                                visualDensity: VisualDensity.compact,
                                onPressed:
                                    !_isOfflineMode &&
                                        _page < _maxPage &&
                                        !_loading
                                    ? () => _load(page: _page + 1, reset: true)
                                    : null,
                                icon: const Icon(Icons.chevron_right, size: 20),
                              ),
                              IconButton(
                                tooltip: '刷新当前页',
                                visualDensity: VisualDensity.compact,
                                onPressed: _isOfflineMode || _loading
                                    ? null
                                    : () => _load(
                                        page: _page,
                                        reset: true,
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
                              SpringPopupMenuButton<String>(
                                tooltip: '快捷操作',
                                padding: EdgeInsets.zero,
                                icon: const Icon(Icons.more_vert, size: 19),
                                onSelected: _handleMenuAction,
                                itemBuilder: (_) => [
                                  SpringPopupMenuItem(
                                    value: 'only_op',
                                    icon: Icons.person_outline,
                                    label: _onlyOp ? '查看全部楼层' : '只看楼主',
                                  ),
                                  SpringPopupMenuItem(
                                    value: 'all_images',
                                    icon: Icons.photo_library_outlined,
                                    label: '查看全部图片',
                                    trailingText: imagesCount > 0
                                        ? '$imagesCount'
                                        : null,
                                  ),
                                  const SpringPopupMenuItem(
                                    value: 'card',
                                    icon: Icons.share_outlined,
                                    label: '生成主楼卡片',
                                  ),
                                  SpringPopupMenuItem(
                                    value: 'fav',
                                    icon: isFavourited
                                        ? Icons.bookmark
                                        : Icons.bookmark_border,
                                    label: isFavourited ? '取消收藏' : '收藏帖子',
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

          // 右下角 FAB：跳回原位 / 回复帖子（与 NGA 一致随滚动平滑隐藏）
          if (_detail != null)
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
                        heroTag: 'hupu-reply-fab-${widget.tid}',
                        tooltip: _jumpBackOffset != null ? '跳回原位' : '回复帖子',
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        onPressed: _jumpBackOffset != null
                            ? _jumpBack
                            : () => _showReplySheet(),
                        child: Icon(
                          _jumpBackOffset != null
                              ? Icons.undo_rounded
                              : Icons.add,
                        ),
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

  List<Widget> _buildUserNoteAndFollowBadges(
    String author,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    final trimmed = author.trim();
    if (trimmed.isEmpty || trimmed == '虎扑JRs') return const [];
    final key = _hupuUserKey(trimmed);
    final userMeta = ref.watch(
      settingsProvider.select(
        (s) => ((s.userNotes[key] ?? '').trim(), s.followedUsers.containsKey(key)),
      ),
    );
    final note = userMeta.$1;
    final isFollowed = userMeta.$2;
    return [
      if (isFollowed)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            '已关注',
            style: textTheme.labelSmall?.copyWith(
              color: scheme.onPrimaryContainer,
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      if (note.isNotEmpty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            note,
            style: textTheme.labelSmall?.copyWith(
              color: scheme.onSecondaryContainer,
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
    ];
  }

  Widget _buildOpBadge(ColorScheme scheme, TextTheme textTheme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        '楼主',
        style: textTheme.labelSmall?.copyWith(
          color: scheme.onSurfaceVariant,
          fontSize: 10,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  /// 对标 NGA `ReplyCard._VotePill`：正文左下角圆角灰色赞同/亮了胶囊。
  Widget _buildVotePill(
    BuildContext context, {
    required int count,
    required bool lighted,
    VoidCallback? onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bgColor =
        lighted ? scheme.primaryContainer : scheme.surfaceContainerHighest;
    final fgColor =
        lighted ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;

    return Tooltip(
      message: lighted ? '已赞同' : '赞同',
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  lighted ? Icons.thumb_up : Icons.thumb_up_outlined,
                  size: 14,
                  color: fgColor,
                ),
                const SizedBox(width: 4),
                Text(
                  count > 0 ? '$count' : '赞同',
                  style: textTheme.labelSmall?.copyWith(
                    color: fgColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOpCard(
    BuildContext context,
    HupuTopicDetail detail, {
    required String title,
    required double fontScale,
    required double lineHeight,
    required bool showIp,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final ipMeta = showIp &&
            detail.ipLocation != null &&
            detail.ipLocation!.isNotEmpty
        ? 'IP ${detail.ipLocation!}'
        : '';

    return Material(
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Builder(
                      builder: (anchorCtx) => InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _showAuthorMenu(anchorCtx, detail.author),
                        child: _buildAvatar(
                          detail.author,
                          detail.authorAvatar,
                          scheme,
                          size: 38,
                          radius: 10,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Builder(
                                builder: (anchorCtx) => InkWell(
                                  borderRadius: BorderRadius.circular(4),
                                  onTap: () => _showAuthorMenu(
                                    anchorCtx,
                                    detail.author,
                                  ),
                                  child: Text(
                                    detail.author,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              _buildOpBadge(scheme, textTheme),
                              ..._buildUserNoteAndFollowBadges(
                                detail.author,
                                scheme,
                                textTheme,
                              ),
                            ],
                          ),
                          if (ipMeta.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              ipMeta,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (detail.timeText != null &&
                            detail.timeText!.isNotEmpty) ...[
                          Text(
                            detail.timeText!,
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          '#0',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        IconButton(
                          tooltip: '回复主贴',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          onPressed: () => _showReplySheet(),
                          icon: Icon(
                            Icons.reply_outlined,
                            size: 18,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        SpringPopupMenuButton<String>(
                          tooltip: '更多操作',
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            Icons.more_vert,
                            size: 18,
                            color: scheme.onSurfaceVariant,
                          ),
                          onSelected: (v) async {
                            switch (v) {
                              case 'copy':
                                final plain = HupuParser.extractPlainText(
                                  detail.contentHtml,
                                );
                                await _copyText(plain, label: '已复制主贴内容');
                              case 'card':
                                _openMainShareCard();
                              case 'only_op':
                                _toggleOnlyOp();
                            }
                          },
                          itemBuilder: (_) => [
                            const SpringPopupMenuItem(
                              value: 'copy',
                              icon: Icons.copy_outlined,
                              label: '复制内容',
                            ),
                            const SpringPopupMenuItem(
                              value: 'card',
                              icon: Icons.share_outlined,
                              label: '生成卡片',
                            ),
                            SpringPopupMenuItem(
                              value: 'only_op',
                              icon: _onlyOp
                                  ? Icons.filter_alt_off
                                  : Icons.person_outline,
                              label: _onlyOp ? '查看全部楼层' : '只看楼主',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (detail.videos.isNotEmpty) ...[
                  for (final video in detail.videos)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _buildVideoCard(
                        context,
                        video,
                        detail.resolvedWebUrl,
                      ),
                    ),
                ],
                if (detail.contentHtml.isNotEmpty)
                  NgaHtml(
                    detail.contentHtml,
                    wrapSelectionArea: false,
                    textStyle: textTheme.bodyMedium?.copyWith(
                      fontSize:
                          (textTheme.bodyMedium?.fontSize ?? 14.5) * fontScale,
                      height: lineHeight,
                    ),
                    onTapLink: _openExternalUrl,
                  )
                else if (detail.videos.isEmpty)
                  Text(
                    '（主贴正文为空）',
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (detail.lightsCount > 0) ...[
                  const SizedBox(height: 10),
                  _buildVotePill(
                    context,
                    count: detail.lightsCount,
                    lighted: false,
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          duration: Duration(seconds: 2),
                          content: Text('主楼推荐暂需在网页版操作'),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 0.6,
            color: scheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ],
      ),
    );
  }

  Widget _buildReplyCard(
    BuildContext context,
    HupuReply reply, {
    required bool isLightSection,
    required double fontScale,
    required double lineHeight,
    required bool showIp,
    bool hideRedundantQuote = false,
    bool treeGutterAttached = false,
    bool compactTreeChild = false,
    bool showDivider = true,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isHighlighted = _highlightedPid == reply.pid;
    final isLighted = _lightedPids.contains(reply.pid);
    final hasQuote =
        !hideRedundantQuote &&
        ((reply.quoteAuthor != null && reply.quoteAuthor!.isNotEmpty) ||
            (reply.quoteContentHtml != null &&
                reply.quoteContentHtml!.isNotEmpty));
    final totalLights = reply.lights + (isLighted ? 1 : 0);
    final isFilteringThis =
        (_onlyOp && reply.isOp) || _onlyAuthorName == reply.author.trim();
    final canBlock =
        reply.author.trim().isNotEmpty && reply.author.trim() != '虎扑JRs';
    final ipMeta = showIp &&
            reply.ipLocation != null &&
            reply.ipLocation!.isNotEmpty
        ? 'IP ${reply.ipLocation!}'
        : '';

    final EdgeInsets contentPadding;
    if (compactTreeChild) {
      contentPadding = const EdgeInsets.fromLTRB(4, 6, 10, 10);
    } else if (treeGutterAttached) {
      contentPadding = const EdgeInsets.fromLTRB(4, 14, 10, 10);
    } else {
      contentPadding = const EdgeInsets.fromLTRB(16, 14, 10, 12);
    }

    return Material(
      key: isLightSection ? null : _keyForReply(reply.pid),
      color: isHighlighted
          ? scheme.primaryContainer.withValues(alpha: 0.25)
          : isLightSection
          ? scheme.tertiaryContainer.withValues(alpha: 0.14)
          : Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: contentPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Builder(
                      builder: (anchorCtx) => InkWell(
                        borderRadius: BorderRadius.circular(
                          compactTreeChild ? 6 : 10,
                        ),
                        onTap: () => _showAuthorMenu(anchorCtx, reply.author),
                        child: _buildAvatar(
                          reply.author,
                          reply.authorAvatar,
                          scheme,
                          size: compactTreeChild ? 24 : 38,
                          radius: compactTreeChild ? 6 : 10,
                        ),
                      ),
                    ),
                    SizedBox(width: compactTreeChild ? 8 : 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Builder(
                                builder: (anchorCtx) => InkWell(
                                  borderRadius: BorderRadius.circular(4),
                                  onTap: () => _showAuthorMenu(
                                    anchorCtx,
                                    reply.author,
                                  ),
                                  child: Text(
                                    reply.author,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      fontSize: compactTreeChild ? 13 : null,
                                    ),
                                  ),
                                ),
                              ),
                              if (reply.isOp) _buildOpBadge(scheme, textTheme),
                              if (isLightSection)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.errorContainer,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    '热评',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: scheme.onErrorContainer,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ..._buildUserNoteAndFollowBadges(
                                reply.author,
                                scheme,
                                textTheme,
                              ),
                            ],
                          ),
                          if (ipMeta.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              ipMeta,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (reply.timeText != null &&
                            reply.timeText!.isNotEmpty) ...[
                          Text(
                            reply.timeText!,
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (reply.floor != null)
                          Text(
                            '#${reply.floor}',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        IconButton(
                          tooltip: '引用回复',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          onPressed: () => _showReplySheet(quote: reply),
                          icon: Icon(
                            Icons.reply_outlined,
                            size: 18,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        SpringPopupMenuButton<String>(
                          tooltip: '更多操作',
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            Icons.more_vert,
                            size: 18,
                            color: scheme.onSurfaceVariant,
                          ),
                          onSelected: (v) async {
                            switch (v) {
                              case 'like':
                                await _lightReply(reply);
                              case 'copy':
                                final plain = HupuParser.extractPlainText(
                                  reply.contentHtml,
                                );
                                await _copyText(plain, label: '已复制楼层内容');
                              case 'card':
                                _openReplyShareCard(reply, isHot: isLightSection);
                              case 'only_author':
                                _toggleOnlyAuthor(reply.author);
                              case 'block':
                                await _blockAuthor(reply.author);
                            }
                          },
                          itemBuilder: (_) => [
                            SpringPopupMenuItem(
                              value: 'like',
                              icon: isLighted
                                  ? Icons.thumb_up
                                  : Icons.thumb_up_outlined,
                              label: totalLights > 0
                                  ? '赞同 ($totalLights)'
                                  : '赞同',
                            ),
                            const SpringPopupMenuItem(
                              value: 'copy',
                              icon: Icons.copy_outlined,
                              label: '复制内容',
                            ),
                            const SpringPopupMenuItem(
                              value: 'card',
                              icon: Icons.share_outlined,
                              label: '生成卡片',
                            ),
                            SpringPopupMenuItem(
                              value: 'only_author',
                              icon: isFilteringThis
                                  ? Icons.filter_alt_off
                                  : Icons.manage_search,
                              label: isFilteringThis ? '查看全部楼层' : '只看此人',
                            ),
                            if (canBlock)
                              const SpringPopupMenuItem(
                                value: 'block',
                                icon: Icons.block,
                                label: '屏蔽此人',
                                destructive: true,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
                if (hasQuote) ...[
                  const SizedBox(height: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: reply.quotePid != null && reply.quotePid!.isNotEmpty
                        ? () => _jumpToReplyPid(reply.quotePid!)
                        : null,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest.withValues(
                          alpha: 0.65,
                        ),
                        borderRadius: BorderRadius.circular(10),
                        border: Border(
                          left: BorderSide(
                            color: scheme.primary.withValues(alpha: 0.65),
                            width: 3,
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (reply.quoteAuthor != null &&
                              reply.quoteAuthor!.isNotEmpty)
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '引用 @${reply.quoteAuthor}'
                                    '${reply.quoteFloor != null ? ' #${reply.quoteFloor}' : ''}',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: scheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (reply.quotePid != null &&
                                    reply.quotePid!.isNotEmpty)
                                  Icon(
                                    Icons.north_west_rounded,
                                    size: 13,
                                    color: scheme.primary,
                                  ),
                              ],
                            ),
                          if (reply.quoteContentHtml != null &&
                              reply.quoteContentHtml!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              HupuParser.extractPlainText(
                                reply.quoteContentHtml!,
                              ),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
                SizedBox(height: compactTreeChild ? 6 : 10),
                NgaHtml(
                  reply.contentHtml,
                  wrapSelectionArea: false,
                  textStyle: textTheme.bodyMedium?.copyWith(
                    fontSize:
                        (textTheme.bodyMedium?.fontSize ?? 14.5) * fontScale,
                    height: lineHeight,
                  ),
                  onTapLink: _openExternalUrl,
                ),
                const SizedBox(height: 10),
                _buildVotePill(
                  context,
                  count: totalLights,
                  lighted: isLighted,
                  onTap: () => _lightReply(reply),
                ),
              ],
            ),
          ),
          if (showDivider)
            Divider(
              height: 1,
              thickness: 0.6,
              color: scheme.outlineVariant.withValues(alpha: 0.45),
            ),
        ],
      ),
    );
  }

  Widget _buildVideoCard(
    BuildContext context,
    HupuVideoInfo video,
    String topicWebUrl,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final duration = video.formattedDuration;
    final title = video.title?.trim();

    void openPlayer() {
      Navigator.of(context).push(
        SpringOptionPageRoute<void>(
          builder: (_) => HupuVideoPlayerPage(
            video: video,
            topicWebUrl: topicWebUrl,
          ),
        ),
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: scheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: openPlayer,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (video.coverUrl != null && video.coverUrl!.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: video.coverUrl!,
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF1F2937), Color(0xFF111827)],
                          ),
                        ),
                      ),
                    )
                  else
                    Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF1F2937), Color(0xFF111827)],
                        ),
                      ),
                    ),
                  Container(color: Colors.black.withValues(alpha: 0.25)),
                  Center(
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.62),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.85),
                          width: 1.5,
                        ),
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        size: 34,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  if (duration != null)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          duration,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              children: [
                Icon(
                  Icons.play_circle_outline,
                  size: 18,
                  color: scheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    (title != null && title.isNotEmpty) ? title : '视频附件',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: openPlayer,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('应用内播放'),
                ),
                TextButton(
                  onPressed: () => _openExternalUrl(video.url),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('浏览器打开'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 对标 NGA `ReplyCard._Avatar`：圆角方形头像（38x38，树子节点 24x24），
  /// 使用 `characters.first` 防止 Emoji 代理对截断崩溃，并提供 6 色哈希回退。
  Widget _buildAvatar(
    String name,
    String? avatarUrl,
    ColorScheme scheme, {
    double size = 38,
    double radius = 10,
  }) {
    const palette = <Color>[
      Color(0xFF90CAF9),
      Color(0xFFA5D6A7),
      Color(0xFFCE93D8),
      Color(0xFFFFCC80),
      Color(0xFF80CBC4),
      Color(0xFFF48FB1),
    ];
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final trimmed = name.trim();
    final initial = trimmed.isEmpty ? '?' : trimmed.characters.first;
    final bgColor = palette[trimmed.hashCode.abs() % palette.length];
    final fgColor = isDark
        ? Color.lerp(bgColor, Colors.white, 0.55)!
        : Colors.black87;
    final fallback = Container(
      width: size,
      height: size,
      color: bgColor.withValues(alpha: isDark ? 0.28 : 0.45),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * 0.42,
          color: fgColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: avatarUrl != null && avatarUrl.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: avatarUrl,
                fit: BoxFit.cover,
                memCacheWidth: 120,
                memCacheHeight: 120,
                placeholder: (_, _) => fallback,
                errorWidget: (_, _, _) => fallback,
              )
            : fallback,
      ),
    );
  }

  Widget _buildFooter(ColorScheme scheme) {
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
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: OutlinedButton.icon(
            onPressed: () => _load(page: _page + 1, reset: false),
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('加载下一页失败，点击重试'),
          ),
        ),
      );
    }
    if (_page < _maxPage && !_isOfflineMode) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: OutlinedButton(
            onPressed: () => _load(page: _page + 1, reset: false),
            child: Text('加载第 ${_page + 1} 页'),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Center(
        child: Text(
          '已加载全部楼层',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// 虎扑进场标题骨架屏（未命中缓存时即刻展示已知标题 + 进度条 + 占位卡片）。
class _HupuLoadingSkeleton extends StatelessWidget {
  const _HupuLoadingSkeleton({required this.title, this.boardName});

  final String title;
  final String? boardName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        const LinearProgressIndicator(minHeight: 2.5),
        const SizedBox(height: 12),
        if (boardName != null && boardName!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              boardName!,
              style: textTheme.labelSmall?.copyWith(color: scheme.primary),
            ),
          ),
        Text(
          title,
          style: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            height: 1.32,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _skeletonBar(scheme, widthFactor: 0.38, height: 12),
                  const SizedBox(height: 6),
                  _skeletonBar(scheme, widthFactor: 0.24, height: 10),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _skeletonBar(scheme, widthFactor: 0.92, height: 13),
        const SizedBox(height: 8),
        _skeletonBar(scheme, widthFactor: 0.76, height: 13),
        const SizedBox(height: 8),
        _skeletonBar(scheme, widthFactor: 0.54, height: 13),
        for (var i = 0; i < 3; i++) ...[
          const SizedBox(height: 20),
          Divider(
            height: 1,
            thickness: 0.6,
            color: scheme.outlineVariant.withValues(alpha: 0.45),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _skeletonBar(scheme, widthFactor: 0.36, height: 12),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _skeletonBar(scheme, widthFactor: 0.88, height: 12),
          const SizedBox(height: 6),
          _skeletonBar(scheme, widthFactor: 0.65, height: 12),
        ],
      ],
    );
  }

  Widget _skeletonBar(
    ColorScheme scheme, {
    required double widthFactor,
    required double height,
  }) {
    return FractionallySizedBox(
      widthFactor: widthFactor,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}
