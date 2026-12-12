import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/nga_domains.dart';
import '../../data/models/topic_detail.dart';
import '../../parser/content_parser.dart';
import '../../providers/app_providers.dart';
import '../widgets/reply_card.dart';
import 'forum_detail_page.dart';
import 'publish_page.dart';
import 'user_profile_page.dart';

typedef _JumpSnapshot = ({int page, double offset, String label});

class TopicDetailPage extends ConsumerStatefulWidget {
  const TopicDetailPage({
    super.key,
    required this.tid,
    this.fid,
    this.subject,
    this.authorId,
    this.embedded = false,
    this.onClose,
  });

  final int tid;
  final int? fid;
  final String? subject;
  final int? authorId;
  final bool embedded;
  final VoidCallback? onClose;

  @override
  ConsumerState<TopicDetailPage> createState() => _TopicDetailPageState();
}

class _TopicDetailPageState extends ConsumerState<TopicDetailPage> {
  int _currentPage = 1;
  int _maxPage = 1;
  int? _onlyAuthorId;
  bool _loading = true;
  Object? _error;
  TopicDetailData? _data;
  bool _isFavourited = false;

  final ScrollController _scrollCtrl = ScrollController();
  final List<_JumpSnapshot> _jumpStack = [];
  final Map<int, GlobalKey> _replyKeys = {};
  int? _highlightedPid;
  Timer? _highlightTimer;

  @override
  void initState() {
    super.initState();
    _onlyAuthorId = widget.authorId;
    _loadPage(1);
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  GlobalKey _keyForPid(int pid) =>
      _replyKeys.putIfAbsent(pid, () => GlobalKey());

  double get _currentScrollOffset =>
      _scrollCtrl.hasClients ? _scrollCtrl.offset : 0.0;

  void _pushJumpSnapshot() {
    _jumpStack.add((
      page: _currentPage,
      offset: _currentScrollOffset,
      label: '第 $_currentPage 页',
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

  Future<void> _loadPage(
    int page, {
    double scrollToOffset = 0,
    int? highlightPid,
  }) async {
    setState(() {
      _loading = true;
      _error = null;
      _currentPage = page;
    });
    try {
      final repo = ref.read(topicRepositoryProvider);
      final data = await repo.getTopicDetail(
        widget.tid,
        page,
        authorId: _onlyAuthorId,
      );
      if (!mounted) return;
      _replyKeys.clear();
      setState(() {
        _data = data;
        _maxPage = data.maxPage;
        _loading = false;
      });
      await repo.insertTopicHistory(data.topic.createHistory());
      ref.invalidate(historyTopicIdsProvider);

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (highlightPid != null) {
          _scrollToPidOnCurrentPage(highlightPid);
        } else if (_scrollCtrl.hasClients) {
          final maxExtent = _scrollCtrl.position.maxScrollExtent;
          _scrollCtrl.jumpTo(scrollToOffset.clamp(0.0, maxExtent));
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  List<Reply> _filteredReplies() {
    final blockMatcher = ref.read(blockMatcherProvider);
    return (_data?.replyList.values.toList() ?? const <Reply>[]).where((r) {
      final user = _data?.userList['${r.authorId}'];
      return !blockMatcher.matchesReply(r, username: user?.username);
    }).toList();
  }

  void _scrollToPidOnCurrentPage(int pid) {
    _flashHighlightPid(pid);
    final keyCtx = _replyKeys[pid]?.currentContext;
    if (keyCtx != null) {
      Scrollable.ensureVisible(
        keyCtx,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignment: 0.12,
      );
      return;
    }

    final replies = _filteredReplies();
    final idx = replies.indexWhere((r) => r.pid == pid);
    if (idx >= 0 && _scrollCtrl.hasClients) {
      final maxExt = _scrollCtrl.position.maxScrollExtent;
      final approx = replies.isEmpty
          ? 0.0
          : (idx / replies.length) * maxExt;
      _scrollCtrl.jumpTo(approx.clamp(0.0, maxExt));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _replyKeys[pid]?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: 0.12,
          );
        }
      });
    }
  }

  Future<void> _jumpToTopOfThread() async {
    if (_loading) return;
    if (_currentPage == 1) {
      if (_currentScrollOffset > 80) {
        _pushJumpSnapshot();
        setState(() {});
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
      _pushJumpSnapshot();
      await _loadPage(1, scrollToOffset: 0);
    }
  }

  Future<void> _returnToPreviousLocation() async {
    if (_jumpStack.isEmpty) return;
    final snap = _jumpStack.removeLast();
    setState(() {});
    if (snap.page == _currentPage) {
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
      await _loadPage(snap.page, scrollToOffset: snap.offset);
    }
  }

  Future<void> _jumpToPid(int pid) async {
    final currentReplies = _filteredReplies();
    if (currentReplies.any((r) => r.pid == pid)) {
      _pushJumpSnapshot();
      setState(() {});
      _scrollToPidOnCurrentPage(pid);
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('正在定位楼层...'),
        duration: Duration(milliseconds: 900),
      ),
    );
    try {
      final single = await ref.read(topicRepositoryProvider).getTopicByPid(pid);
      if (!mounted) return;
      final reply = single.replyList.values.firstOrNull;
      if (reply != null &&
          reply.tid == widget.tid &&
          reply.lou != null &&
          _onlyAuthorId == null) {
        final perPage = (_data?.replyPageRows ?? 20).clamp(1, 100);
        final targetPage = (reply.lou! ~/ perPage) + 1;
        _pushJumpSnapshot();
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
      } else {
        await repo.addFavouriteTopic(widget.tid);
      }
      if (mounted) {
        setState(() => _isFavourited = !_isFavourited);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_isFavourited ? '已收藏主题' : '已取消收藏')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('操作失败: $e')));
      }
    }
  }

  Future<void> _toggleOnlyOp() async {
    final opId = int.tryParse('${_data?.topic.authorId ?? ''}');
    if (opId == null) return;
    setState(() {
      _onlyAuthorId = _onlyAuthorId == null ? opId : null;
    });
    await _loadPage(1);
  }

  Future<void> _openReplyComposer({Reply? quoteReply}) async {
    final fid = _data?.topic.fid ?? widget.fid ?? 7;
    var quotePrefix = '';
    if (quoteReply != null && quoteReply.pid != null) {
      final user = _data?.userList['${quoteReply.authorId}'];
      final name = user?.username ?? '${quoteReply.authorId ?? ''}';
      final snippet = NgaContentParser.extractQuoteSnippet(quoteReply.content);
      quotePrefix =
          '[quote][pid=${quoteReply.pid},${widget.tid},1]Reply[/pid] [b]Post by [uid=${quoteReply.authorId}]$name[/uid]:[/b]\n$snippet[/quote]\n';
    }
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PublishPage(
          fid: fid,
          tid: widget.tid,
          initialContent: quotePrefix,
        ),
      ),
    );
    if (sent == true) {
      await _loadPage(_maxPage);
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
                  _pushJumpSnapshot();
                  _loadPage(page);
                }
              },
              child: const Text('跳转'),
            ),
          ],
        ),
      ),
    );
  }

  void _handleLink(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    if (isNgaHost(uri.host) || rawUrl.startsWith('/')) {
      final path = uri.path;
      final q = uri.queryParameters;
      if (path.contains('read.php')) {
        final tid = int.tryParse(q['tid'] ?? '');
        final pid = int.tryParse(q['pid'] ?? '');
        if (pid != null) {
          _jumpToPid(pid);
          return;
        }
        if (tid != null) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => TopicDetailPage(tid: tid)),
          );
          return;
        }
      } else if (path.contains('thread.php')) {
        final stid = int.tryParse(q['stid'] ?? '');
        final fid = stid ?? int.tryParse(q['fid'] ?? '');
        if (fid != null) {
          Navigator.of(context).push(
            MaterialPageRoute(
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
          MaterialPageRoute(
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

  void _handleQuoteTap(String? pidStr, String? tidStr) {
    final pid = int.tryParse(pidStr ?? '');
    if (pid != null) {
      _jumpToPid(pid);
      return;
    }
    final tid = int.tryParse(tidStr ?? '');
    if (tid != null) {
      if (tid == widget.tid) {
        _jumpToTopOfThread();
      } else {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => TopicDetailPage(tid: tid)),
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
                  MaterialPageRoute(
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

  @override
  Widget build(BuildContext context) {
    final blockMatcher = ref.watch(blockMatcherProvider);
    final subject = code_utils.unescapeHtml(
      _data?.topic.subject ?? widget.subject ?? '帖子详情',
    );

    final replies = (_data?.replyList.values.toList() ?? const <Reply>[]).where(
      (r) {
        final user = _data?.userList['${r.authorId}'];
        return !blockMatcher.matchesReply(r, username: user?.username);
      },
    ).toList();

    final quoteCache = NgaContentParser.buildQuoteBodyCache([
      for (final r in replies) (pid: r.pid, content: r.content),
    ]);

    final lastJump = _jumpStack.lastOrNull;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: widget.embedded
            ? (widget.onClose != null
                  ? IconButton(
                      tooltip: '关闭详情',
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close),
                    )
                  : null)
            : null,
        title: Tooltip(
          message: '点击回到第 1 页主楼',
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: _jumpToTopOfThread,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      subject,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.vertical_align_top,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: _onlyAuthorId == null ? '只看楼主' : '查看全部',
            onPressed: _data == null ? null : _toggleOnlyOp,
            icon: Icon(
              _onlyAuthorId == null
                  ? Icons.filter_alt_outlined
                  : Icons.filter_alt,
            ),
          ),
          IconButton(
            tooltip: _isFavourited ? '取消收藏' : '收藏帖子',
            onPressed: _toggleFavourite,
            icon: Icon(
              _isFavourited ? Icons.bookmark : Icons.bookmark_border,
            ),
          ),
          IconButton(
            tooltip: '在浏览器打开',
            onPressed: () {
              final url =
                  '${ref.read(settingsProvider).baseUrlPreset.url}read.php?tid=${widget.tid}&page=$_currentPage';
              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
            },
            icon: const Icon(Icons.open_in_browser_outlined),
          ),
        ],
      ),
      body: Stack(
        children: [
          if (_loading && _data == null)
            const Center(child: CircularProgressIndicator())
          else if (_error != null && _data == null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 42,
                      color: scheme.error,
                    ),
                    const SizedBox(height: 12),
                    Text('$_error', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => _loadPage(_currentPage),
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            )
          else
            RefreshIndicator(
              onRefresh: () => _loadPage(_currentPage),
              child: ListView.builder(
                controller: _scrollCtrl,
                padding: const EdgeInsets.only(top: 6, bottom: 96),
                itemCount: replies.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return InkWell(
                      onTap: _jumpToTopOfThread,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                        child: Text(
                          subject,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    );
                  }
                  final reply = replies[index - 1];
                  final user = _data?.userList['${reply.authorId}'];
                  final group = user?.groupId != null
                      ? _data?.groupList['${user!.groupId}']?.name
                      : null;
                  final isHot =
                      reply.pid != null &&
                      (_data?.hotReplies.contains(reply.pid) ?? false);
                  final isHighlighted =
                      reply.pid != null && reply.pid == _highlightedPid;

                  return RepaintBoundary(
                    child: Container(
                      key: reply.pid != null ? _keyForPid(reply.pid!) : null,
                      decoration: isHighlighted
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: scheme.primary,
                                width: 2,
                              ),
                            )
                          : null,
                      child: ReplyCard(
                        reply: reply,
                        user: user,
                        groupName: group,
                        topicAuthorId: _data?.topic.authorId,
                        quoteBodyByPid: quoteCache,
                        isHot: isHot,
                        onReply: () => _openReplyComposer(quoteReply: reply),
                        onLike: () => _react(reply, true),
                        onDislike: () => _react(reply, false),
                        onTapLink: _handleLink,
                        onTapQuote: _handleQuoteTap,
                        onTapUser: reply.authorId != null
                            ? () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => UserProfilePage(
                                      uid: '${reply.authorId}',
                                      username: user?.username,
                                    ),
                                  ),
                                );
                              }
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
                    ),
                  );
                },
              ),
            ),
          if (lastJump != null)
            Positioned(
              left: 16,
              bottom: 12,
              child: FilledButton.tonalIcon(
                onPressed: _returnToPreviousLocation,
                icon: const Icon(Icons.undo, size: 18),
                label: Text('返回跳转前（${lastJump.label}）'),
              ),
            ),
        ],
      ),
      bottomNavigationBar: _data == null
          ? null
          : BottomAppBar(
              height: 60,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '上一页',
                    onPressed: _currentPage > 1 && !_loading
                        ? () => _loadPage(_currentPage - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  TextButton(
                    onPressed: _maxPage > 1 ? _showPagePicker : null,
                    child: Text('$_currentPage / $_maxPage 页'),
                  ),
                  IconButton(
                    tooltip: '下一页',
                    onPressed: _currentPage < _maxPage && !_loading
                        ? () => _loadPage(_currentPage + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                  const Spacer(),
                  FilledButton.tonalIcon(
                    onPressed: () => _openReplyComposer(),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('回复'),
                  ),
                ],
              ),
            ),
    );
  }
}
