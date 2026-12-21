import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/nga_domains.dart';
import '../../core/page_transitions.dart';
import '../../core/scroll_behavior.dart';
import '../../data/models/topic.dart';
import '../../data/models/user.dart';
import '../../providers/app_providers.dart';
import '../widgets/error_retry_view.dart';
import '../widgets/nga_html_view.dart';
import '../widgets/topic_list_tile.dart';
import 'photo_preview_page.dart';
import 'topic_route_helper.dart';

class UserProfilePage extends ConsumerStatefulWidget {
  const UserProfilePage({super.key, this.uid, this.username});

  final String? uid;
  final String? username;

  @override
  ConsumerState<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends ConsumerState<UserProfilePage> {
  late Future<UserInfo> _userFuture;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final repo = ref.read(userRepositoryProvider);
    final future = widget.uid != null && widget.uid!.isNotEmpty
        ? repo.getUserInfoByUid(widget.uid!)
        : repo.getUserInfoByName(widget.username ?? '');
    _userFuture = future.then((info) {
      if (mounted && info.uid != null && info.ipLoc != null) {
        ref
            .read(userIpLocationCacheProvider.notifier)
            .remember('${info.uid}', info.ipLoc);
      }
      return info;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('用户主页')),
      body: FutureBuilder<UserInfo>(
        future: _userFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('加载用户信息失败：${snapshot.error}'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => setState(_load),
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            );
          }
          final info = snapshot.data!;
          final activeUid = ref.watch(accountProvider).value?.activeUser?.uid;
          final isSelf =
              activeUid != null &&
              info.uid != null &&
              activeUid == '${info.uid}';
          return _ProfileScaffold(
            info: info,
            tabs: _buildTabs(info, isSelf),
          );
        },
      ),
    );
  }

  List<_ProfileTab> _buildTabs(UserInfo info, bool isSelf) {
    final uid = info.uid;
    final repo = ref.read(topicRepositoryProvider);
    if (uid == null) {
      return [_ProfileTab(label: '签名', child: _ProfileSignature(sign: info.sign))];
    }
    return [
      _ProfileTab(
        label: '主题',
        child: _ProfileTopicList(
          loader: (page) => repo.getTopicList(authorId: uid, page: page),
          emptyHint: 'TA 还没有发布过主题',
        ),
      ),
      _ProfileTab(
        label: '回复',
        child: _ProfileTopicList(
          loader: (page) => repo.getUserReplies(uid, page),
          emptyHint: 'TA 还没有回复过主题',
        ),
      ),
      if (isSelf)
        _ProfileTab(
          label: '收藏',
          child: _ProfileTopicList(
            loader: repo.getFavouriteTopicList,
            emptyHint: '还没有收藏任何主题',
          ),
        ),
      _ProfileTab(
        label: '签名',
        child: _ProfileSignature(sign: info.sign),
      ),
    ];
  }
}

class _ProfileTab {
  const _ProfileTab({required this.label, required this.child});

  final String label;
  final Widget child;
}

class _ProfileScaffold extends StatefulWidget {
  const _ProfileScaffold({required this.info, required this.tabs});

  final UserInfo info;
  final List<_ProfileTab> tabs;

  @override
  State<_ProfileScaffold> createState() => _ProfileScaffoldState();
}

class _ProfileScaffoldState extends State<_ProfileScaffold>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: widget.tabs.length, vsync: this);
  }

  @override
  void didUpdateWidget(covariant _ProfileScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabs.length != widget.tabs.length) {
      _tabCtrl.dispose();
      _tabCtrl = TabController(length: widget.tabs.length, vsync: this);
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: _ProfileHeader(info: widget.info),
        ),
        TabBar(
          controller: _tabCtrl,
          labelColor: scheme.primary,
          unselectedLabelColor: scheme.onSurfaceVariant,
          tabs: [for (final tab in widget.tabs) Tab(text: tab.label)],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [for (final tab in widget.tabs) tab.child],
          ),
        ),
      ],
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.info});

  final UserInfo info;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final avatarUrl = info.avatar != null && info.avatar!.isNotEmpty
        ? normalizeNgaImageUrl(info.avatar!)
        : null;
    final canPreview = avatarUrl != null && avatarUrl.startsWith('http');

    Widget avatar = CircleAvatar(
      radius: 30,
      backgroundColor: scheme.primaryContainer,
      backgroundImage: canPreview
          ? ResizeImage(CachedNetworkImageProvider(avatarUrl), width: 120)
          : null,
      child: canPreview
          ? null
          : Text(
              (info.username ?? '?').characters.first,
              style: const TextStyle(fontSize: 24),
            ),
    );
    if (canPreview) {
      avatar = GestureDetector(
        onTap: () => Navigator.of(context).push(
          SpringOptionPageRoute<void>(
            builder: (_) => PhotoPreviewPage(imageUrl: avatarUrl),
          ),
        ),
        child: avatar,
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            avatar,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    info.username ?? 'UID ${info.uid}',
                    style: Theme.of(
                      context,
                    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'UID: ${info.uid ?? '-'} · ${info.group ?? '普通用户'}',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    children: [
                      Text('发帖 ${info.posts ?? 0}'),
                      Text(
                        '威望 ${((info.fame ?? 0) / 10.0).toStringAsFixed(1)}',
                      ),
                      if (info.registerDate != null)
                        Text(
                          '注册 ${code_utils.formatPostDate(info.registerDate! * 1000)}',
                        ),
                      if (info.ipLoc != null && info.ipLoc!.isNotEmpty)
                        Text('IP 属地 ${info.ipLoc}'),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 主题 / 回复 / 收藏通用列表：下拉刷新 + 触底翻页 + 切 Tab 不重复请求。
class _ProfileTopicList extends ConsumerStatefulWidget {
  const _ProfileTopicList({required this.loader, required this.emptyHint});

  final Future<TopicListData> Function(int page) loader;
  final String emptyHint;

  @override
  ConsumerState<_ProfileTopicList> createState() => _ProfileTopicListState();
}

class _ProfileTopicListState extends ConsumerState<_ProfileTopicList>
    with AutomaticKeepAliveClientMixin {
  final List<Topic> _topics = [];
  final ScrollController _ctrl = ScrollController();
  int _page = 1;
  int _maxPage = 1;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onScroll);
    _load(refresh: true);
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onScroll);
    _ctrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loading || _loadingMore || _page >= _maxPage) return;
    if (_ctrl.position.pixels >= _ctrl.position.maxScrollExtent - 240) {
      _load(refresh: false);
    }
  }

  Future<void> _load({required bool refresh}) async {
    if (refresh) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    final targetPage = refresh ? 1 : _page + 1;
    try {
      final data = await widget.loader(targetPage);
      if (!mounted) return;
      setState(() {
        if (refresh) {
          _topics
            ..clear()
            ..addAll(data.topics);
        } else {
          _topics.addAll(data.topics);
        }
        _page = targetPage;
        _maxPage = data.maxPage;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final blockMatcher = ref.watch(blockMatcherProvider);
    final visitedIds = ref.watch(historyTopicIdsProvider).value ?? const <int>{};
    final visible = _topics.where((t) => !blockMatcher.matchesTopic(t)).toList();

    if (_loading && visible.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && visible.isEmpty) {
      return ErrorRetryView(
        error: _error!,
        contextLabel: widget.emptyHint,
        onRetry: () => _load(refresh: true),
      );
    }
    if (visible.isEmpty) {
      return Center(
        child: Text(
          widget.emptyHint,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: ListView.builder(
        controller: _ctrl,
        physics: kAppBouncingScrollPhysics,
        scrollCacheExtent: ScrollCacheExtent.pixels(800),
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        itemCount: visible.length + (_loadingMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= visible.length) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final topic = visible[index];
          return TopicListTile(
            topic: topic,
            isVisited: topic.tid != null && visitedIds.contains(topic.tid),
            onTap: () {
              if (topic.tid == null) return;
              Navigator.of(context).push(
                buildTopicRoute<void>(
                  mode: ref.read(settingsProvider).threadReadMode,
                  tid: topic.tid!,
                  fid: topic.fid,
                  subject: topic.subject,
                ),
              );
            },
            onTapWithRect: (rect) {
              if (topic.tid == null) return;
              Navigator.of(context).push(
                buildTopicRoute<void>(
                  mode: ref.read(settingsProvider).threadReadMode,
                  tid: topic.tid!,
                  fid: topic.fid,
                  subject: topic.subject,
                  sourceRect: rect,
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _ProfileSignature extends StatelessWidget {
  const _ProfileSignature({this.sign});

  final String? sign;

  @override
  Widget build(BuildContext context) {
    final text = sign?.trim() ?? '';
    if (text.isEmpty) {
      return Center(
        child: Text(
          '该用户暂未设置签名',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: NgaHtmlContentView(content: text),
        ),
      ),
    );
  }
}
