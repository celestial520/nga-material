import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/forum.dart';
import '../../providers/app_providers.dart';
import 'forum_detail_page.dart';

class ForumsPage extends ConsumerWidget {
  const ForumsPage({super.key});

  void _openForum(BuildContext context, Forum forum) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ForumDetailPage(
          fid: forum.fid,
          title: forum.name,
          type: forum.type,
        ),
      ),
    );
  }

  void _showJumpFidDialog(BuildContext context) {
    final ctrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('按 FID 直达版块'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(signed: true),
          decoration: const InputDecoration(
            labelText: '版块 FID（例如 7 或 -7）',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final fid = int.tryParse(ctrl.text.trim());
              if (fid == null) return;
              Navigator.of(ctx).pop();
              _openForum(context, Forum(fid, '版块 $fid'));
            },
            child: const Text('前往'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favAsync = ref.watch(favouriteForumsProvider);
    final catAsync = ref.watch(forumCategoriesProvider);
    final user = ref.watch(accountProvider).value?.activeUser;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('NGA 玩家社区'),
          actions: [
            IconButton(
              tooltip: 'FID 直达版块',
              onPressed: () => _showJumpFidDialog(context),
              icon: const Icon(Icons.tag),
            ),
            if (user != null)
              IconButton(
                tooltip: '同步账号收藏版块',
                onPressed: () =>
                    ref.read(favouriteForumsProvider.notifier).syncRemote(),
                icon: const Icon(Icons.sync),
              ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: '我的收藏'),
              Tab(text: '全部版块'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            favAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('加载收藏版块失败: $e')),
              data: (forums) {
                if (forums.isEmpty) {
                  return const Center(child: Text('暂无收藏版块，去全部版块挑几个吧'));
                }
                return GridView.builder(
                  padding: const EdgeInsets.all(14),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 190,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 2.35,
                  ),
                  itemCount: forums.length,
                  itemBuilder: (context, index) => _ForumGridCard(
                    forum: forums[index],
                    onTap: () => _openForum(context, forums[index]),
                  ),
                );
              },
            ),
            catAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('拉取版块目录失败：$e', textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () => ref.invalidate(forumCategoriesProvider),
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (categories) => ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: categories.length,
                itemBuilder: (context, idx) {
                  final cat = categories[idx];
                  return ExpansionTile(
                    initiallyExpanded: idx == 0,
                    title: Text(
                      cat.name,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    children: [
                      for (final group in cat.groups) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              group.name,
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    color: Theme.of(context).colorScheme.primary,
                                  ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 190,
                                  mainAxisSpacing: 8,
                                  crossAxisSpacing: 8,
                                  childAspectRatio: 2.4,
                                ),
                            itemCount: group.forumList.length,
                            itemBuilder: (context, i) => _ForumGridCard(
                              forum: group.forumList[i],
                              onTap: () =>
                                  _openForum(context, group.forumList[i]),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ForumGridCard extends StatelessWidget {
  const _ForumGridCard({required this.forum, required this.onTap});

  final Forum forum;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: CachedNetworkImage(
                  imageUrl: forum.iconUrl,
                  width: 34,
                  height: 34,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) => Image.asset(
                    'assets/images/default_forum_icon.png',
                    width: 34,
                    height: 34,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  forum.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
