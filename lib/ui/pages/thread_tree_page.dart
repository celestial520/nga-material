import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/page_transitions.dart';
import '../../core/scroll_behavior.dart';
import '../../core/name_utils.dart';
import '../../parser/content_parser.dart';
import '../../parser/thread_tree_builder.dart';
import '../../data/models/topic.dart';
import '../../data/models/topic_detail.dart';
import '../../data/models/user.dart';
import '../../providers/app_providers.dart';
import '../widgets/error_retry_view.dart';
import '../widgets/nga_html_view.dart';
import '../widgets/reply_card.dart';
import '../widgets/save_topic_dialog.dart';
import 'share_card_page.dart';
import 'topic_detail_page.dart';
import 'topic_images_page.dart';
import 'user_profile_page.dart';

/// 楼中楼递进树阅读页：全帖抓取后按引用关系构建两层树展示。
class ThreadTreePage extends ConsumerStatefulWidget {
  const ThreadTreePage({
    super.key,
    required this.tid,
    this.fid,
    this.subject,
    this.authorId,
    this.offlinePages,
  });

  final int tid;
  final int? fid;
  final String? subject;
  final int? authorId;
  final List<TopicDetailData>? offlinePages;

  @override
  ConsumerState<ThreadTreePage> createState() => _ThreadTreePageState();
}

class _ThreadTreePageState extends ConsumerState<ThreadTreePage> {
  final ScrollController _scrollCtrl = ScrollController();
  final Map<int, GlobalKey> _pidKeys = {};
  final Set<int> _expandedRoots = <int>{};
  List<_TreeEntry> _entries = const [];

  bool _loading = true;
  bool _canceled = false;
  Object? _error;
  int _loaded = 0;
  int _total = 1;
  bool _built = false;

  List<TopicDetailData> _loadedPages = const [];
  List<Reply> _replies = const [];
  Map<String, User> _users = const {};
  Map<String, Group> _groups = const {};
  int? _mainAuthorId;
  bool _onlyAuthor = false;
  int? _highlightPid;
  Timer? _highlightTimer;
  Map<int, String> _quoteCache = const {};
  Animation<double>? _routeAnimation;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeAnimation = ModalRoute.of(context)?.animation;
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  GlobalKey _keyForPid(int pid) => _pidKeys.putIfAbsent(pid, () => GlobalKey());

  Future<void> _loadAll() async {
    final offline = widget.offlinePages;
    if (offline != null && offline.isNotEmpty) {
      _loadedPages = List.unmodifiable(offline);
      _total = offline.length;
      _applyPages(offline);
      return;
    }
    _canceled = false;
    setState(() {
      _loading = true;
      _error = null;
      _loaded = 0;
      _total = 1;
    });
    final repo = ref.read(topicRepositoryProvider);
    try {
      final first = await repo.getTopicDetail(widget.tid, 1);
      if (_canceled || !mounted) return;
      await waitForRouteTransition(_routeAnimation);
      if (_canceled || !mounted) return;
      final pages = <TopicDetailData>[first];
      final total = first.maxPage.clamp(1, 200);
      final loadedPages = <TopicDetailData>[first];
      if (!mounted) return;
      setState(() {
        _loaded = 1;
        _total = total;
        _loadedPages = List.unmodifiable(loadedPages);
      });
      for (var page = 2; page <= total; page++) {
        if (_canceled || !mounted) return;
        try {
          final data = await repo.getTopicDetail(widget.tid, page);
          if (_canceled || !mounted) return;
          pages.add(data);
          loadedPages.add(data);
        } catch (_) {
          // 单页失败不影响其余楼层，继续抓取。
        }
        if (!mounted) return;
        setState(() {
          _loaded = page;
          _loadedPages = List.unmodifiable(loadedPages);
        });
      }
      if (!mounted || _canceled) return;
      _applyPages(pages);
    } catch (e) {
      if (!mounted || _canceled) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _applyPages(List<TopicDetailData> pages) {
    final blockMatcher = ref.read(blockMatcherProvider);
    final users = <String, User>{};
    final groups = <String, Group>{};
    final replies = <Reply>[];
    final seenPids = <int>{};
    for (final data in pages) {
      users.addAll(data.userList);
      groups.addAll(data.groupList);
      for (final reply in data.replyList.values) {
        final pid = reply.pid;
        if (pid != null && !seenPids.add(pid)) continue;
        final username = reply.authorId != null
            ? users['${reply.authorId}']?.username
            : null;
        if (blockMatcher.matchesReply(reply, username: username)) continue;
        replies.add(reply);
      }
    }
    replies.sort((a, b) => (a.lou ?? 0).compareTo(b.lou ?? 0));
    int? mainAuthor;
    for (final reply in replies) {
      if (reply.lou == 0) {
        mainAuthor = reply.authorId;
        break;
      }
    }
    if (!mounted) return;
    setState(() {
      _users = users;
      _groups = groups;
      _replies = List.unmodifiable(replies);
      _mainAuthorId = mainAuthor;
      _quoteCache = NgaContentParser.buildQuoteBodyCache([
        for (final r in replies) (pid: r.pid, content: r.content),
      ]);
      _loading = false;
      _built = true;
      _rebuildEntries();
    });
  }

  void _viewLoaded() {
    _canceled = true;
    if (_loadedPages.isEmpty) return;
    _applyPages(_loadedPages);
  }

  ThreadTreeData get _tree => ThreadTreeBuilder.buildThreadTree(
        _replies,
        widget.tid,
        onlyAuthorId: _onlyAuthor ? _mainAuthorId : null,
      );

  void _flashHighlight(int pid) {
    _highlightTimer?.cancel();
    setState(() => _highlightPid = pid);
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _highlightPid == pid) {
        setState(() => _highlightPid = null);
      }
    });
  }

  void _jumpToParent(int? pid) {
    if (pid == null) return;
    final ctx = _pidKeys[pid]?.currentContext;
    if (ctx == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('目标楼层尚未加载')),
      );
      return;
    }
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.1,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
    _flashHighlight(pid);
  }

  void _toggleExpand(int rootKey) {
    setState(() {
      if (!_expandedRoots.remove(rootKey)) {
        _expandedRoots.add(rootKey);
      }
      _rebuildEntries();
    });
  }

  bool _isExpanded(int rootKey) => _expandedRoots.contains(rootKey);

  void _switchToList() {
    Navigator.of(context).pushReplacement(
      SpringOptionPageRoute<void>(
        builder: (_) => TopicDetailPage(
          tid: widget.tid,
          fid: widget.fid,
          subject: widget.subject,
          authorId: widget.authorId,
          offlinePages: widget.offlinePages,
        ),
      ),
    );
  }

  void _openProfile(int? uid, String? username) {
    if (uid == null) return;
    Navigator.of(context).push(
      SpringOptionPageRoute<void>(
        builder: (_) => UserProfilePage(uid: '$uid', username: username),
      ),
    );
  }

  String _nameOf(int? uid) {
    if (uid == null) return '';
    final user = _users['$uid'];
    return getShowName(user?.username ?? '$uid');
  }

  Future<void> _openAllImages() async {
    if (_loadedPages.isEmpty) return;
    final pageMap = <int, TopicDetailData>{
      for (var i = 0; i < _loadedPages.length; i++) i + 1: _loadedPages[i],
    };
    final jumpPid = await Navigator.of(context).push<int>(
      SpringOptionPageRoute<int>(
        builder: (_) => TopicImagesPage(
          tid: widget.tid,
          subject: code_utils.unescapeHtml(widget.subject ?? ''),
          initialPages: pageMap,
          maxPage: _total,
          onlyAuthorId: widget.authorId,
          opAuthorId: _mainAuthorId,
          offline: widget.offlinePages != null,
        ),
      ),
    );
    if (jumpPid != null && mounted) {
      _jumpToParent(jumpPid);
    }
  }

  Future<void> _saveOffline() async {
    if (widget.offlinePages != null) return;
    final pageMap = <int, TopicDetailData>{
      for (var i = 0; i < _loadedPages.length; i++) i + 1: _loadedPages[i],
    };
    final firstTopic = _loadedPages.firstOrNull?.topic;
    final topic = Topic(
      tid: widget.tid,
      fid: widget.fid ?? firstTopic?.fid,
      subject: code_utils.unescapeHtml(
        widget.subject ?? firstTopic?.subject ?? '',
      ),
      author: _mainAuthorId != null ? _users['$_mainAuthorId']?.username : null,
      authorId: _mainAuthorId,
    );
    final messenger = ScaffoldMessenger.of(context);
    final result = await showSaveTopicDialog(
      context: context,
      topic: topic,
      repository: ref.read(topicRepositoryProvider),
      store: ref.read(savedTopicStoreProvider),
      initialPages: pageMap,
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

  void _openShareCard(Reply reply) {
    final user = _users['${reply.authorId}'];
    final name = getShowName(user?.username ?? '${reply.authorId ?? ''}');
    final ts = reply.postDateTimestamp;
    final timeText = ts != null && ts > 0
        ? code_utils.formatPostDate(ts * 1000)
        : (reply.postDate ?? '');
    Navigator.of(context).push(
      SpringOptionPageRoute<void>(
        builder: (_) => ShareCardPage(
          subject: code_utils.unescapeHtml(widget.subject ?? ''),
          entries: [
            ShareCardEntry(
              author: name,
              lou: reply.lou ?? 0,
              timeText: timeText,
              content: reply.content,
              authorId: reply.authorId,
              tid: reply.tid ?? widget.tid,
              pid: reply.pid,
              postDateTimestamp: ts,
              quoteBodyByPid: _quoteCache,
              likeCount: reply.score,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subject = code_utils.unescapeHtml(
      widget.subject ?? '帖子递进树',
    );

    return Scaffold(
      appBar: AppBar(
        title: Text('递进树 · $subject', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: '查看全部图片',
            onPressed: _built ? _openAllImages : null,
            icon: const Icon(Icons.photo_library_outlined),
          ),
          if (widget.offlinePages == null)
            IconButton(
              tooltip: '保存整帖',
              onPressed: _built ? _saveOffline : null,
              icon: const Icon(Icons.download_outlined),
            ),
          IconButton(
            tooltip: _onlyAuthor ? '查看全部楼层' : '只看楼主',
            onPressed: _built
                ? () => setState(() {
                      _onlyAuthor = !_onlyAuthor;
                      _rebuildEntries();
                    })
                : null,
            icon: Icon(
              _onlyAuthor ? Icons.people_outline : Icons.person_outline,
            ),
          ),
          IconButton(
            tooltip: '切换常规列表阅读',
            onPressed: _switchToList,
            icon: const Icon(Icons.list_alt_outlined),
          ),
        ],
      ),
      body: Stack(
        children: [
          if (_loading && !_built)
            _buildProgress(scheme)
          else if (_error != null && !_built)
            ErrorRetryView(
              error: _error!,
              contextLabel: '递进树 tid=${widget.tid}',
              onRetry: _loadAll,
            )
          else
            RefreshIndicator(
              onRefresh: () async => _loadAll(),
              child: ListView.builder(
                controller: _scrollCtrl,
                physics: kAppBouncingScrollPhysics,
                scrollCacheExtent: ScrollCacheExtent.pixels(1200),
                padding: const EdgeInsets.only(bottom: 80),
                itemCount: _entries.length,
                itemBuilder: (context, index) => RepaintBoundary(
                  child: _buildEntry(context, _entries[index], scheme),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildProgress(ColorScheme scheme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(
              value: _total > 0 ? _loaded / _total : null,
            ),
            const SizedBox(height: 16),
            Text(
              '正在加载全部楼层 $_loaded/$_total 页',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _loaded > 0 ? _viewLoaded : null,
              child: const Text('查看已加载'),
            ),
          ],
        ),
      ),
    );
  }

  void _rebuildEntries() {
    _entries = _buildEntries();
  }

  List<_TreeEntry> _buildEntries() {
    if (!_built) return const [];
    final tree = _tree;
    final entries = <_TreeEntry>[];
    final main = tree.mainFloor;
    if (main != null) entries.add(_TreeEntry(kind: _EntryKind.main, reply: main));
    final treeRoots = tree.roots;
    for (var ri = 0; ri < treeRoots.length; ri++) {
      final root = treeRoots[ri];
      final rootKey = root.reply.pid ?? root.reply.lou ?? ri;
      entries.add(_TreeEntry(kind: _EntryKind.root, reply: root.reply));
      final expanded = _isExpanded(rootKey);
      final children = expanded ? root.children : root.visibleChildren;
      for (final child in children) {
        entries.add(
          _TreeEntry(
            kind: _EntryKind.child,
            reply: child.reply,
            parentPid: child.parentPid,
            parentAuthor: child.parentAuthor,
          ),
        );
      }
      if (root.collapsedByDefault && !expanded) {
        entries.add(
          _TreeEntry(
            kind: _EntryKind.more,
            reply: root.reply,
            hiddenCount: root.hiddenCount,
            rootKey: rootKey,
          ),
        );
      }
    }
    return entries;
  }

  Widget _buildEntry(BuildContext context, _TreeEntry entry, ColorScheme scheme) {
    switch (entry.kind) {
      case _EntryKind.main:
      case _EntryKind.root:
        return _buildFullCard(entry.reply!, scheme);
      case _EntryKind.child:
        return _buildChildCard(
          entry.reply!,
          entry.parentPid,
          entry.parentAuthor,
          scheme,
        );
      case _EntryKind.more:
        final key = entry.rootKey;
        return Padding(
          padding: const EdgeInsets.fromLTRB(28, 4, 16, 12),
          child: OutlinedButton.icon(
            onPressed: key != null ? () => _toggleExpand(key) : null,
            icon: const Icon(Icons.expand_more, size: 18),
            label: Text('共 ${entry.hiddenCount} 条回复，点击展开'),
          ),
        );
    }
  }

  Widget _buildFullCard(Reply reply, ColorScheme scheme) {
    final pid = reply.pid ?? reply.lou ?? 0;
    final user = reply.authorId != null ? _users['${reply.authorId}'] : null;
    final highlighted = _highlightPid != null && _highlightPid == pid;
    return Container(
      key: _keyForPid(pid),
      color: highlighted ? scheme.primaryContainer.withValues(alpha: 0.3) : null,
      child: ReplyCard(
        reply: reply,
        user: user,
        groupName: reply.authorId != null
            ? _groups['${user?.groupId}']?.name
            : null,
        topicAuthorId: _mainAuthorId,
        quoteBodyByPid: _quoteCache,
        users: _users,
        onReply: () => _toast('切回常规列表后可回复楼层'),
        onGenerateCard: () => _openShareCard(reply),
        onLike: () => _toast('切回常规列表后可点赞'),
        onDislike: () => _toast('切回常规列表后可点踩'),
        onTapLink: (url) => _toast('请在常规列表打开链接'),
        onTapQuote: (pidStr, tidStr) {
          final target = int.tryParse(pidStr ?? '');
          if (target != null) _jumpToParent(target);
        },
        onViewProfile: reply.authorId != null
            ? () => _openProfile(reply.authorId, user?.username)
            : null,
        onTapCommentUser: (uid, username) => _openProfile(uid, username),
      ),
    );
  }

  Widget _buildChildCard(
    Reply reply,
    int? parentPid,
    int? parentAuthor,
    ColorScheme scheme,
  ) {
    final key = reply.pid ?? reply.lou ?? reply.hashCode;
    final highlighted = _highlightPid != null && _highlightPid == key;
    final authorName = _nameOf(reply.authorId);
    final parentName = _nameOf(parentAuthor);
    final time = code_utils.formatCommentDate(
      reply.postDateTimestamp,
      reply.postDate,
    );
    return Container(
      key: _keyForPid(key),
      color: highlighted ? scheme.primaryContainer.withValues(alpha: 0.3) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 左侧缩进竖线。
          Container(
            width: 22,
            margin: const EdgeInsets.only(left: 18),
            decoration: BoxDecoration(
              border: Border(
                right: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.7),
                  width: 2,
                ),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 12,
                        child: Text(
                          authorName.isEmpty
                              ? '?'
                              : authorName.substring(0, 1).toUpperCase(),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          authorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      if (parentPid != null) ...[
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () => _jumpToParent(parentPid),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Text(
                              '回复 @${parentName.isEmpty ? parentPid : parentName} →',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(color: scheme.primary),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  NgaHtmlContentView(
                    content: reply.content,
                    authorId: reply.authorId,
                    tid: reply.tid,
                    pid: reply.pid,
                    postDateTimestamp: reply.postDateTimestamp,
                    quoteBodyByPid: _quoteCache,
                    isComment: true,
                    onTapLink: (_) => _toast('请在常规列表打开链接'),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    time,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }
}

enum _EntryKind { main, root, child, more }

class _TreeEntry {
  const _TreeEntry({
    required this.kind,
    this.reply,
    this.parentPid,
    this.parentAuthor,
    this.hiddenCount = 0,
    this.rootKey,
  });

  final _EntryKind kind;
  final Reply? reply;
  final int? parentPid;
  final int? parentAuthor;
  final int hiddenCount;
  final int? rootKey;
}
