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
import 'hupu_login_page.dart';
import 'hupu_tree_tile.dart';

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
  });

  final String tid;
  final String? initialTitle;
  final String? boardName;
  final bool embedded;
  final VoidCallback? onClose;
  final bool? initialTreeMode;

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
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  Object? _loadMoreError;
  int _page = 1;
  int _maxPage = 1;

  bool _treeMode = false;
  bool _onlyOp = false;
  String? _onlyAuthorName;
  String? _highlightedPid;
  Timer? _highlightTimer;
  double? _jumpBackOffset;
  final Set<String> _lightedPids = <String>{};
  final Set<String> _lightingPids = <String>{};
  bool _historyRecorded = false;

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

    // 命中第 1 页内存热缓存时同步秒开
    final cached = ref
        .read(hupuRepositoryProvider)
        .getCachedTopicDetail(widget.tid, page: 1);
    if (cached != null) {
      _detail = cached;
      _replies = List<HupuReply>.of(cached.replies);
      _page = 1;
      _maxPage = cached.maxPage < 1 ? 1 : cached.maxPage;
      _loading = false;
      Future<void>.microtask(() => _recordHistoryIfNeeded(cached));
    } else {
      _load(page: 1, reset: true);
    }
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
    if (_scrollCtrl.position.extentAfter < 360) {
      _load(page: _page + 1, reset: false);
    }
  }

  Future<void> _load({
    required int page,
    required bool reset,
    bool forceRefresh = false,
  }) async {
    if (reset) {
      setState(() {
        _loading = true;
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
      if (!mounted) return;
      setState(() {
        if (reset || _detail == null) {
          _detail = data;
          _replies = List<HupuReply>.of(data.replies);
        } else {
          final seen = {for (final r in _replies) r.pid};
          _replies = [
            ..._replies,
            for (final r in data.replies)
              if (seen.add(r.pid)) r,
          ];
        }
        _page = page;
        _maxPage = data.maxPage < page ? page : data.maxPage;
        _loading = false;
        _loadingMore = false;
      });
      _recordHistoryIfNeeded(_detail ?? data);
    } catch (e) {
      if (!mounted) return;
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
    if (_page != 1) {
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

    void addFrom(String html, String author, String floorLabel, String? pid) {
      for (final url in HupuParser.extractImageUrls(html)) {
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

    addFrom(detail.contentHtml, detail.author, '主贴', null);
    for (final r in detail.lights) {
      addFrom(
        r.contentHtml,
        r.author,
        r.floor != null ? '#${r.floor} 亮评' : '亮评',
        r.pid,
      );
    }
    for (final r in _replies) {
      addFrom(
        r.contentHtml,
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

  void _openReplyShareCard(HupuReply reply, {bool isHot = false}) {
    final title = _detail?.title ?? widget.initialTitle ?? '虎扑帖子';
    final quoteBlock =
        (reply.quoteContentHtml != null && reply.quoteContentHtml!.isNotEmpty)
        ? '<blockquote>'
              '${reply.quoteAuthor != null && reply.quoteAuthor!.isNotEmpty ? '<strong>引用 @${reply.quoteAuthor}</strong><br/>' : ''}'
              '${reply.quoteContentHtml!}'
              '</blockquote>'
        : '';
    Navigator.of(context).push(
      SpringOptionPageRoute<void>(
        builder: (_) => ShareCardPage(
          subject: title,
          entries: [
            ShareCardEntry(
              author: reply.author,
              lou: reply.floor ?? 0,
              timeText: reply.timeText ?? '',
              content: '$quoteBlock${reply.contentHtml}',
              likeCount:
                  reply.lights + (_lightedPids.contains(reply.pid) ? 1 : 0),
              isHot: isHot,
              isRawHtml: true,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPageJumpSheet() async {
    var selectedPage = _page.clamp(1, _maxPage);
    final target = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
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

  void _recordHistoryIfNeeded(HupuTopicDetail detail) {
    if (_historyRecorded || !mounted) return;
    _historyRecorded = true;
    unawaited(
      ref
          .read(hupuHistoryProvider.notifier)
          .record(HupuSavedTopic.fromDetail(detail)),
    );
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
                MaterialPageRoute<bool>(builder: (_) => const HupuLoginPage()),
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
                MaterialPageRoute<bool>(builder: (_) => const HupuLoginPage()),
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
      showDragHandle: true,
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
                      border: OutlineInputBorder(),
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

  Future<void> _showAuthorMenu(BuildContext anchorContext, String author) async {
    final trimmed = author.trim();
    if (trimmed.isEmpty) return;
    final isFilteringThis =
        (_onlyOp && _detail?.author.trim() == trimmed) ||
        _onlyAuthorName == trimmed;
    final canBlock = trimmed != '虎扑JRs';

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
        if (canBlock)
          const SpringPopupMenuItem(
            value: 'block',
            label: '屏蔽此人',
            icon: Icons.block,
            destructive: true,
          ),
      ],
    );

    if (!mounted) return;
    if (action == 'only_author') {
      _toggleOnlyAuthor(trimmed);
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

    bool isReplyAllowed(HupuReply r) {
      if (!blockMatcher.isEmpty) {
        if (blockMatcher.matchesUser(username: r.author)) {
          return false;
        }
        if (blockMatcher.matchesText(
          HupuParser.extractPlainText(r.contentHtml),
        )) {
          return false;
        }
      }
      return true;
    }

    final unblockedLights = _detail == null
        ? const <HupuReply>[]
        : _detail!.lights.where(isReplyAllowed).toList(growable: false);
    final unblockedReplies = _replies
        .where(isReplyAllowed)
        .toList(growable: false);

    final filteredReplies = _onlyOp
        ? unblockedReplies.where((r) => r.isOp).toList(growable: false)
        : (_onlyAuthorName != null && _onlyAuthorName!.isNotEmpty)
        ? unblockedReplies
              .where((r) => r.author.trim() == _onlyAuthorName)
              .toList(growable: false)
        : unblockedReplies;

    final lightTreeNodes = _treeMode && !_hasAuthorFilter
        ? buildHupuThreadedTree(unblockedLights)
        : const <HupuThreadedNode>[];
    final treeNodes = _treeMode
        ? buildHupuThreadedTree(filteredReplies)
        : const <HupuThreadedNode>[];
    final imagesCount = _detail == null ? 0 : _collectAllImages().length;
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
            if (_maxPage > 1)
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
                onRefresh: () =>
                    _load(page: 1, reset: true, forceRefresh: true),
                child: CustomScrollView(
                  controller: _scrollCtrl,
                  physics: kAppBouncingScrollPhysics,
                  slivers: [
                    SliverToBoxAdapter(
                      child: SizedBox(height: topBarHeight),
                    ),
                    // 版块标签与作者筛选状态条（对齐 NGA 帖子页顶部排版）
                    if ((boardName != null && boardName.isNotEmpty) ||
                        _hasAuthorFilter)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (boardName != null && boardName.isNotEmpty)
                                Chip(
                                  label: Text(boardName),
                                  visualDensity: VisualDensity.compact,
                                  side: BorderSide.none,
                                  backgroundColor: scheme.surfaceContainerHigh,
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
                                Icons.lightbulb_outline,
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
                            return HupuThreadedTreeTile(
                              node: node,
                              child: _buildReplyCard(
                                context,
                                node.reply,
                                isLightSection: true,
                                fontScale: fontScale,
                                lineHeight: lineHeight,
                                showIp: showIp,
                                hideRedundantQuote: node.depth > 0,
                                compactTreeCard: true,
                              ),
                            );
                          },
                        )
                      else
                        SliverList.builder(
                          itemCount: unblockedLights.length,
                          itemBuilder: (context, index) => _buildReplyCard(
                            context,
                            unblockedLights[index],
                            isLightSection: true,
                            fontScale: fontScale,
                            lineHeight: lineHeight,
                            showIp: showIp,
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
                            const Spacer(),
                            if (_maxPage > 1)
                              TextButton.icon(
                                onPressed: _showPageJumpSheet,
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: const Icon(
                                  Icons.layers_outlined,
                                  size: 15,
                                ),
                                label: Text('第 $_page/$_maxPage 页'),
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
                            return HupuThreadedTreeTile(
                              node: node,
                              child: _buildReplyCard(
                                context,
                                node.reply,
                                isLightSection: false,
                                fontScale: fontScale,
                                lineHeight: lineHeight,
                                showIp: showIp,
                                hideRedundantQuote: node.depth > 0,
                                compactTreeCard: true,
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
                        itemBuilder: (context, index) => _buildReplyCard(
                          context,
                          filteredReplies[index],
                          isLightSection: false,
                          fontScale: fontScale,
                          lineHeight: lineHeight,
                          showIp: showIp,
                        ),
                      ),

                    // 底部翻页状态（为悬浮胶囊底栏留出安全间距）
                    SliverToBoxAdapter(child: _buildFooter(scheme)),
                    const SliverPadding(padding: EdgeInsets.only(bottom: 100)),
                  ],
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
                                onPressed: _page > 1 && !_loading
                                    ? () => _load(page: _page - 1, reset: true)
                                    : null,
                                icon: const Icon(Icons.chevron_left, size: 20),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: _maxPage > 1 ? _showPageJumpSheet : null,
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
                                onPressed: _page < _maxPage && !_loading
                                    ? () => _load(page: _page + 1, reset: true)
                                    : null,
                                icon: const Icon(Icons.chevron_right, size: 20),
                              ),
                              IconButton(
                                tooltip: '刷新当前页',
                                visualDensity: VisualDensity.compact,
                                onPressed: _loading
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

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectionArea(
              child: Text(
                title,
                style: textTheme.titleLarge?.copyWith(
                  fontSize: (textTheme.titleLarge?.fontSize ?? 20) *
                      fontScale.clamp(0.9, 1.25),
                  fontWeight: FontWeight.w700,
                  height: 1.32,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Builder(
                  builder: (anchorCtx) => InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => _showAuthorMenu(anchorCtx, detail.author),
                    child: _buildAvatar(
                      detail.author,
                      detail.authorAvatar,
                      scheme,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Builder(
                              builder: (anchorCtx) => InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () =>
                                    _showAuthorMenu(anchorCtx, detail.author),
                                child: Text(
                                  detail.author,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '楼主',
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (detail.timeText != null &&
                              detail.timeText!.isNotEmpty)
                            detail.timeText!,
                          if (showIp &&
                              detail.ipLocation != null &&
                              detail.ipLocation!.isNotEmpty)
                            'IP ${detail.ipLocation!}',
                          if (detail.lightsCount > 0)
                            '推荐 ${detail.lightsCount}',
                        ].join(' · '),
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '生成主楼卡片',
                  visualDensity: VisualDensity.compact,
                  onPressed: _openMainShareCard,
                  icon: Icon(
                    Icons.share_outlined,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.45),
            ),
            const SizedBox(height: 12),
            if (detail.contentHtml.isNotEmpty)
              NgaHtml(
                detail.contentHtml,
                textStyle: textTheme.bodyMedium?.copyWith(
                  fontSize: (textTheme.bodyMedium?.fontSize ?? 14.5) * fontScale,
                  height: lineHeight,
                ),
                onTapLink: _openExternalUrl,
              )
            else
              Text(
                '（主贴正文为空）',
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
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
    bool compactTreeCard = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isHighlighted = _highlightedPid == reply.pid;
    final hasQuote =
        !hideRedundantQuote &&
        ((reply.quoteAuthor != null && reply.quoteAuthor!.isNotEmpty) ||
            (reply.quoteContentHtml != null &&
                reply.quoteContentHtml!.isNotEmpty));
    final totalLights =
        reply.lights + (_lightedPids.contains(reply.pid) ? 1 : 0);
    final isFilteringThis =
        (_onlyOp && reply.isOp) || _onlyAuthorName == reply.author.trim();
    final canBlock =
        reply.author.trim().isNotEmpty && reply.author.trim() != '虎扑JRs';

    return Card(
      key: isLightSection ? null : _keyForReply(reply.pid),
      margin: compactTreeCard
          ? const EdgeInsets.fromLTRB(0, 4, 12, 4)
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      color: isHighlighted
          ? scheme.primaryContainer.withValues(alpha: 0.48)
          : scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Builder(
                  builder: (anchorCtx) => InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _showAuthorMenu(anchorCtx, reply.author),
                    child: _buildAvatar(
                      reply.author,
                      reply.authorAvatar,
                      scheme,
                      radius: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Builder(
                        builder: (anchorCtx) => InkWell(
                          borderRadius: BorderRadius.circular(4),
                          onTap: () => _showAuthorMenu(anchorCtx, reply.author),
                          child: Text(
                            reply.author,
                            style: textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      if (reply.isOp)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            '楼主',
                            style: textTheme.labelSmall?.copyWith(
                              color: scheme.onPrimaryContainer,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      if (reply.floor != null)
                        Text(
                          '#${reply.floor}',
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      if (reply.timeText != null && reply.timeText!.isNotEmpty)
                        Text(
                          reply.timeText!,
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      if (showIp &&
                          reply.ipLocation != null &&
                          reply.ipLocation!.isNotEmpty)
                        Text(
                          reply.ipLocation!,
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _lightReply(reply),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _lightedPids.contains(reply.pid)
                              ? Icons.lightbulb
                              : Icons.lightbulb_outline,
                          size: 15,
                          color: _lightedPids.contains(reply.pid)
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                        if (totalLights > 0) ...[
                          const SizedBox(width: 2),
                          Text(
                            '$totalLights',
                            style: textTheme.labelSmall?.copyWith(
                              color: _lightedPids.contains(reply.pid)
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '引用回复',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _showReplySheet(quote: reply),
                  icon: Icon(
                    Icons.reply_outlined,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                SpringPopupMenuButton<String>(
                  tooltip: '更多操作',
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.more_vert,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                  onSelected: (v) async {
                    switch (v) {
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
                          HupuParser.extractPlainText(reply.quoteContentHtml!),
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
            const SizedBox(height: 8),
            NgaHtml(
              reply.contentHtml,
              textStyle: textTheme.bodyMedium?.copyWith(
                fontSize: (textTheme.bodyMedium?.fontSize ?? 14.5) * fontScale,
                height: lineHeight,
              ),
              onTapLink: _openExternalUrl,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAvatar(
    String name,
    String? avatarUrl,
    ColorScheme scheme, {
    double radius = 16,
  }) {
    final initial = name.isNotEmpty ? name.substring(0, 1) : 'J';
    if (avatarUrl != null && avatarUrl.isNotEmpty) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: scheme.surfaceContainerHighest,
        backgroundImage: CachedNetworkImageProvider(avatarUrl),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.errorContainer.withValues(alpha: 0.75),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: radius * 0.78,
          color: scheme.onErrorContainer,
          fontWeight: FontWeight.w700,
        ),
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
      return InkWell(
        onTap: () => _load(page: _page + 1, reset: false),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Center(
            child: Text(
              '加载下一页失败，点击重试',
              style: TextStyle(color: scheme.error, fontSize: 12.5),
            ),
          ),
        ),
      );
    }
    if (_page < _maxPage) {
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
          style: TextStyle(color: scheme.outline, fontSize: 12),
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
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        const LinearProgressIndicator(minHeight: 2.5),
        const SizedBox(height: 10),
        Card(
          color: scheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (boardName != null && boardName!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      boardName!,
                      style: textTheme.labelSmall?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ),
                Text(
                  title,
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.32,
                  ),
                ),
                const SizedBox(height: 14),
                _skeletonBar(scheme, widthFactor: 0.92, height: 13),
                const SizedBox(height: 8),
                _skeletonBar(scheme, widthFactor: 0.76, height: 13),
                const SizedBox(height: 8),
                _skeletonBar(scheme, widthFactor: 0.54, height: 13),
              ],
            ),
          ),
        ),
        for (var i = 0; i < 3; i++) ...[
          const SizedBox(height: 8),
          Card(
            color: scheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _skeletonBar(scheme, widthFactor: 0.36, height: 12),
                  const SizedBox(height: 10),
                  _skeletonBar(scheme, widthFactor: 0.88, height: 12),
                  const SizedBox(height: 6),
                  _skeletonBar(scheme, widthFactor: 0.65, height: 12),
                ],
              ),
            ),
          ),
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
