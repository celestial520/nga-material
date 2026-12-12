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

  @override
  void initState() {
    super.initState();
    _onlyAuthorId = widget.authorId;
    _loadPage(1);
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPage(int page) async {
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
      setState(() {
        _data = data;
        _maxPage = data.maxPage;
        _loading = false;
      });
      await repo.insertTopicHistory(data.topic.createHistory());
      ref.invalidate(historyTopicIdsProvider);
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(0);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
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
                Navigator.of(ctx).pop();
                _loadPage(target.round());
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
          _showSingleReplyDialog(pid);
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
      _showSingleReplyDialog(pid);
      return;
    }
    final tid = int.tryParse(tidStr ?? '');
    if (tid != null) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => TopicDetailPage(tid: tid)),
      );
    }
  }

  Future<void> _showSingleReplyDialog(int pid) async {
    showDialog<void>(
      context: context,
      builder: (ctx) => FutureBuilder<TopicDetailData>(
        future: ref.read(topicRepositoryProvider).getTopicByPid(pid),
        builder: (ctx, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const AlertDialog(
              content: SizedBox(
                height: 100,
                child: Center(child: CircularProgressIndicator()),
              ),
            );
          }
          if (snap.hasError ||
              snap.data == null ||
              snap.data!.replyList.isEmpty) {
            return AlertDialog(
              title: const Text('楼层详情'),
              content: Text('加载失败: ${snap.error ?? "未找到该楼层"}'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('关闭'),
                ),
              ],
            );
          }
          final data = snap.data!;
          final reply = data.replyList.values.first;
          final user = data.userList['${reply.authorId}'];
          return AlertDialog(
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
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('关闭'),
              ),
            ],
          );
        },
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
        title: Text(
          subject,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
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
      body: _loading && _data == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _data == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 42,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '$_error',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => _loadPage(_currentPage),
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: () => _loadPage(_currentPage),
              child: ListView.builder(
                controller: _scrollCtrl,
                padding: const EdgeInsets.only(top: 6, bottom: 88),
                itemCount: replies.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                      child: Text(
                        subject,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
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

                  return ReplyCard(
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
                                SnackBar(content: Text('已屏蔽 ${user.username}')),
                              );
                            }
                          }
                        : null,
                  );
                },
              ),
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
