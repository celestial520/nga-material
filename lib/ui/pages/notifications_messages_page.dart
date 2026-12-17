import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/page_transitions.dart';
import '../../core/scroll_behavior.dart';
import '../../data/models/message.dart';
import '../../data/models/notification.dart';
import '../../providers/app_providers.dart';
import '../widgets/send_message_dialog.dart';
import 'topic_detail_page.dart';
import 'user_profile_page.dart';

/// 通知与私信中心（2 个 Tab：提醒通知 / 私信）。
class NotificationsMessagesPage extends ConsumerWidget {
  const NotificationsMessagesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('通知与私信'),
          bottom: const TabBar(
            tabs: [
              Tab(text: '提醒通知'),
              Tab(text: '私信'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _NotificationsTab(),
            _MessagesTab(),
          ],
        ),
      ),
    );
  }
}

class _NotificationsTab extends ConsumerStatefulWidget {
  const _NotificationsTab();

  @override
  ConsumerState<_NotificationsTab> createState() => _NotificationsTabState();
}

class _NotificationsTabState extends ConsumerState<_NotificationsTab> {
  NotificationData? _data;
  bool _loading = true;
  Object? _error;
  bool _showAll = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref.read(messageRepositoryProvider).getNotifications();
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
        ref.read(notificationUnreadProvider.notifier).set(data.unread);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    }
  }

  void _openNotification(NotificationItem item) {
    if (item.isMessageNotification) {
      final mid = item.aboutId;
      if (mid != null) {
        Navigator.of(context).push(
          SpringOptionPageRoute<void>(
            builder: (_) => MessageDetailPage(did: mid),
          ),
        );
      }
      return;
    }
    final tid = item.topicId;
    if (tid == null) return;
    final pid = item.aboutId2 ?? item.aboutId3;
    final page = item.aboutId4;
    Navigator.of(context).push(
      SpringOptionPageRoute<void>(
        builder: (_) => TopicDetailPage(
          tid: tid,
          initialPid: pid,
          initialPage: page != null && page > 0 ? page : null,
        ),
      ),
    );
  }

  void _openUser(NotificationItem item) {
    final uid = item.fromUid;
    if (uid == null) return;
    Navigator.of(context).push(
      SpringOptionPageRoute<void>(
        builder: (_) => UserProfilePage(
          uid: '$uid',
          username: item.fromUname,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _data == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _data == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('加载通知失败：$_error', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    final data = _data ?? const NotificationData();
    final items = _showAll ? data.all : _priorityItems(data);
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: kAppBouncingScrollPhysics,
          children: const [
            SizedBox(height: 120),
            Center(child: Text('暂无通知')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: kAppBouncingScrollPhysics,
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: items.length + 1,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  Text(
                    data.unread > 0 ? '${data.unread} 条未读' : '通知列表',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () =>
                        setState(() => _showAll = !_showAll),
                    child: Text(_showAll ? '仅看互动' : '查看全部'),
                  ),
                ],
              ),
            );
          }
          return _NotificationTile(
            item: items[index - 1],
            onTap: () => _openNotification(items[index - 1]),
            onUserTap: () => _openUser(items[index - 1]),
          );
        },
      ),
    );
  }

  /// 默认优先展示帖子互动通知（回复 / 贴条 / @ / 赞踩）。
  List<NotificationItem> _priorityItems(NotificationData data) {
    return [...data.replies, ...data.msgs];
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.item,
    required this.onTap,
    required this.onUserTap,
  });

  final NotificationItem item;
  final VoidCallback onTap;
  final VoidCallback onUserTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final time = code_utils.formatCommentDate(item.time);
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: scheme.primaryContainer,
        child: Icon(
          _iconForType(item.type),
          size: 18,
          color: scheme.onPrimaryContainer,
        ),
      ),
      title: Text.rich(
        TextSpan(
          children: [
            if (item.fromUname.isNotEmpty)
              WidgetSpan(
                child: GestureDetector(
                  onTap: onUserTap,
                  child: Text(
                    item.fromUname,
                    style: TextStyle(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            TextSpan(
              text: item.fromUname.isNotEmpty ? '：${item.text}' : item.text,
            ),
          ],
        ),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          _typeLabel(item.type),
          if (time.isNotEmpty) time,
        ].join(' · '),
        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
      ),
      onTap: onTap,
    );
  }

  static IconData _iconForType(String type) {
    switch (type) {
      case 'reply':
        return Icons.reply;
      case 'quote':
        return Icons.format_quote;
      case 'at':
        return Icons.alternate_email;
      case 'pm':
      case 'message':
        return Icons.mail_outline;
      default:
        return Icons.notifications_none;
    }
  }

  static String _typeLabel(String type) {
    switch (type) {
      case 'reply':
        return '回复';
      case 'quote':
        return '贴条';
      case 'at':
        return '@提及';
      case 'pm':
      case 'message':
        return '私信';
      default:
        return type.isEmpty ? '通知' : type;
    }
  }
}

class _MessagesTab extends ConsumerStatefulWidget {
  const _MessagesTab();

  @override
  ConsumerState<_MessagesTab> createState() => _MessagesTabState();
}

class _MessagesTabState extends ConsumerState<_MessagesTab>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scrollCtrl = ScrollController();
  List<MessageConversation> _items = const [];
  int _page = 1;
  bool _loading = false;
  bool _hasMore = false;
  Object? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _load(1);
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loading || !_hasMore || !_scrollCtrl.hasClients) return;
    if (_scrollCtrl.position.extentAfter < 300) {
      _load(_page + 1);
    }
  }

  Future<void> _load(int page) async {
    if (_loading) return;
    if (page > 1 && !_hasMore) return;
    setState(() {
      _loading = true;
      if (page == 1) _error = null;
    });
    try {
      final data = await ref
          .read(messageRepositoryProvider)
          .getMessageList(page);
      if (!mounted) return;
      final existing = {for (final c in _items) c.mid};
      final merged = page == 1
          ? data.conversations
          : <MessageConversation>[
              ..._items,
              ...data.conversations.where((c) => !existing.contains(c.mid)),
            ];
      setState(() {
        _items = merged;
        _page = page;
        _hasMore = data.hasMore && data.conversations.isNotEmpty;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (page == 1) _error = e;
      });
    }
  }

  void _openNewMessage() {
    showDialog<String>(
      context: context,
      builder: (_) => const _UidPromptDialog(),
    ).then((uid) {
      if (uid == null || !mounted) return;
      showDialog<bool>(
        context: context,
        builder: (_) => SendMessageDialog(
          recipientUid: uid,
          recipientName: 'UID $uid',
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('加载私信失败：$_error'),
            const SizedBox(height: 12),
            FilledButton(onPressed: () => _load(1), child: const Text('重试')),
          ],
        ),
      );
    }
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => _load(1),
        child: ListView.separated(
          controller: _scrollCtrl,
          physics: kAppBouncingScrollPhysics,
          padding: const EdgeInsets.only(bottom: 80),
          itemCount: _items.length + 1,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            if (index == _items.length) {
              if (_loading) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: Text(
                    _hasMore ? '上拉加载更多' : '没有更多私信了',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
              );
            }
            final c = _items[index];
            return ListTile(
              leading: CircleAvatar(
                child: Text(
                  (c.subject.isNotEmpty
                          ? c.subject
                          : c.lastFromUsername.isNotEmpty
                              ? c.lastFromUsername
                              : '${c.mid}')
                      .substring(0, 1),
                ),
              ),
              title: Text(
                c.subject.isEmpty ? '会话 ${c.mid}' : c.subject,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                c.lastFromUsername.isNotEmpty
                    ? '来自 ${c.lastFromUsername} · ${c.postsNum ?? 0} 条'
                    : '${c.postsNum ?? 0} 条消息',
                style: const TextStyle(fontSize: 12),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                SpringOptionPageRoute<void>(
                  builder: (_) => MessageDetailPage(did: c.mid),
                ),
              ),
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openNewMessage,
        tooltip: '写私信',
        child: const Icon(Icons.edit_outlined),
      ),
    );
  }
}

/// 私信会话详情：查看聊天记录并在底部直接回复。
class MessageDetailPage extends ConsumerStatefulWidget {
  const MessageDetailPage({super.key, required this.did, this.subject});

  final int did;
  final String? subject;

  @override
  ConsumerState<MessageDetailPage> createState() => _MessageDetailPageState();
}

class _MessageDetailPageState extends ConsumerState<MessageDetailPage> {
  final _replyCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  List<MessageDetailEntry> _entries = const [];
  int _page = 1;
  bool _hasMore = false;
  bool _loading = false;
  bool _sending = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _load(1);
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _replyCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loading || !_hasMore || !_scrollCtrl.hasClients) return;
    if (_scrollCtrl.position.extentAfter < 200) _load(_page + 1);
  }

  Future<void> _load(int page) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (page == 1) _error = null;
    });
    try {
      final data = await ref
          .read(messageRepositoryProvider)
          .getMessageDetail(widget.did, page);
      if (!mounted) return;
      setState(() {
        _entries = page == 1
            ? data.entries
            : [...data.entries, ..._entries];
        _page = page;
        _hasMore = data.hasMore && data.entries.isNotEmpty;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    }
  }

  Future<void> _sendReply() async {
    final content = _replyCtrl.text.trim();
    if (content.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final active = ref.read(accountProvider).value?.activeUser;
      final me = active?.uid ?? '';
      final from = _entries.isNotEmpty ? _entries.first.username : '';
      // 会话内回复：use mid=did，收件人取最后一条对方消息的 uid。
      final peerUid = _entries.isEmpty
          ? ''
          : _entries
                  .where((e) => e.uid != null && e.uid.toString() != me)
                  .isEmpty
              ? '${_entries.first.uid ?? ''}'
              : '${_entries.lastWhere((e) => e.uid != null && e.uid.toString() != me).uid}';
      await ref.read(messageRepositoryProvider).sendMessage(
            recipients: peerUid.isEmpty ? [from] : [peerUid],
            subject: widget.subject ?? _entries.firstOrNull?.subject ?? '回复',
            content: content,
            mid: widget.did,
          );
      if (!mounted) return;
      _replyCtrl.clear();
      setState(() => _sending = false);
      await _load(1);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('发送失败：$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.subject ?? '私信会话 ${widget.did}'),
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading && _entries.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _entries.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('加载失败：$_error'),
                            FilledButton(
                              onPressed: () => _load(1),
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _load(1),
                        child: ListView.separated(
                          controller: _scrollCtrl,
                          physics: kAppBouncingScrollPhysics,
                          padding: const EdgeInsets.all(12),
                          itemCount: _entries.length + 1,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            if (index == _entries.length) {
                              return Padding(
                                padding: const EdgeInsets.all(8),
                                child: Center(
                                  child: Text(
                                    _loading
                                        ? '加载中...'
                                        : _hasMore
                                            ? '上拉加载更早消息'
                                            : '',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ),
                              );
                            }
                            final e = _entries[index];
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.of(context).size.width * 0.8,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      e.username.isNotEmpty ? e.username : '对方',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(e.content),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _replyCtrl,
                      minLines: 1,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        hintText: '回复私信...',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _sendReply,
                    icon: _sending
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 输入收信人 UID 的对话框：控制器随对话框生命周期正确释放。
class _UidPromptDialog extends StatefulWidget {
  const _UidPromptDialog();

  @override
  State<_UidPromptDialog> createState() => _UidPromptDialogState();
}

class _UidPromptDialogState extends State<_UidPromptDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('写私信 · 输入收信人 UID'),
      content: TextField(
        controller: _ctrl,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(
          labelText: '对方 UID',
          isDense: true,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final uid = _ctrl.text.trim();
            if (uid.isEmpty) return;
            Navigator.of(context).pop(uid);
          },
          child: const Text('下一步'),
        ),
      ],
    );
  }
}
