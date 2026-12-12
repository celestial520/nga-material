import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/nga_domains.dart';
import '../../data/models/topic.dart';
import '../../data/models/user.dart';
import '../../providers/app_providers.dart';
import '../widgets/nga_html_view.dart';
import '../widgets/topic_list_tile.dart';
import 'topic_detail_page.dart';

class UserProfilePage extends ConsumerStatefulWidget {
  const UserProfilePage({super.key, this.uid, this.username});

  final String? uid;
  final String? username;

  @override
  ConsumerState<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends ConsumerState<UserProfilePage> {
  late Future<UserInfo> _userFuture;
  Future<TopicListData>? _topicsFuture;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final repo = ref.read(userRepositoryProvider);
    _userFuture = widget.uid != null && widget.uid!.isNotEmpty
        ? repo.getUserInfoByUid(widget.uid!)
        : repo.getUserInfoByName(widget.username ?? '');
  }

  void _ensureTopics(int uid) {
    _topicsFuture ??= ref.read(topicRepositoryProvider).getTopicList(
          authorId: uid,
          page: 1,
        );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
          if (info.uid != null) _ensureTopics(info.uid!);
          final avatarUrl = info.avatar != null && info.avatar!.isNotEmpty
              ? normalizeNgaImageUrl(info.avatar!)
              : null;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 30,
                        backgroundColor: scheme.primaryContainer,
                        backgroundImage: avatarUrl != null &&
                                avatarUrl.startsWith('http')
                            ? CachedNetworkImageProvider(avatarUrl)
                            : null,
                        child: avatarUrl == null || !avatarUrl.startsWith('http')
                            ? Text(
                                (info.username ?? '?').characters.first,
                                style: const TextStyle(fontSize: 24),
                              )
                            : null,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              info.username ?? 'UID ${info.uid}',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'UID: ${info.uid ?? '-'} · ${info.group ?? '普通用户'}',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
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
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (info.sign != null && info.sign!.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '个人签名',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 8),
                        NgaHtmlContentView(content: info.sign!),
                      ],
                    ),
                  ),
                ),
              ],
              if (_topicsFuture != null) ...[
                const SizedBox(height: 16),
                Text(
                  'TA 发布的主题',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                FutureBuilder<TopicListData>(
                  future: _topicsFuture,
                  builder: (context, tSnap) {
                    if (tSnap.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    final topics = tSnap.data?.topics ?? const [];
                    if (topics.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('暂无主题或未登录无法查看'),
                      );
                    }
                    return Column(
                      children: [
                        for (final t in topics)
                          TopicListTile(
                            topic: t,
                            onTap: () {
                              if (t.tid == null) return;
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => TopicDetailPage(
                                    tid: t.tid!,
                                    fid: t.fid,
                                    subject: t.subject,
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    );
                  },
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
