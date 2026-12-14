import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/favorite_folder.dart';
import '../../data/repositories/topic_repository.dart';
import '../../providers/app_providers.dart';

/// 选择把帖子放入哪个收藏夹；若只有一个（或没有）收藏夹则直接入夹。
///
/// 返回是否成功加入。
Future<bool> showFavoriteFolderPicker({
  required BuildContext context,
  required WidgetRef ref,
  required int tid,
}) async {
  final uid = ref.read(accountProvider).value?.activeUser?.uid ?? '';
  final repo = ref.read(topicRepositoryProvider);
  List<FavoriteFolder> folders;
  try {
    folders = await repo.getFavoriteFolders(uid);
  } catch (_) {
    folders = const [];
  }
  if (!context.mounted) return false;

  // 无自定义夹：走默认入夹（不传 folderId）。
  if (folders.isEmpty) {
    return _addWithFeedback(context, repo, tid, null);
  }
  // 只有默认夹：一键入夹。
  if (folders.length == 1) {
    return _addWithFeedback(context, repo, tid, folders.first.id);
  }

  if (!context.mounted) return false;
  final picked = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
            child: Text(
              '选择收藏夹',
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
          ),
          for (final folder in folders)
            ListTile(
              leading: Icon(
                folder.isDefault ? Icons.star : Icons.folder_outlined,
                color: folder.isDefault
                    ? Theme.of(ctx).colorScheme.primary
                    : null,
              ),
              title: Text(folder.name.isEmpty ? '默认收藏夹' : folder.name),
              subtitle: Text('${folder.length} 帖'),
              onTap: () => Navigator.of(ctx).pop(folder.id),
            ),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return false;
  return _addWithFeedback(context, repo, tid, picked);
}

Future<bool> _addWithFeedback(
  BuildContext context,
  TopicRepository repo,
  int tid,
  String? folderId,
) async {
  try {
    final message = await repo.addTopicToFolder(tid, folderId: folderId);
    if (!context.mounted) return true;
    final text = message?.trim() ?? '';
    final failed = text.contains('错误') || text.contains('失败');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(failed ? '收藏失败：$text' : '已加入收藏夹')),
    );
    return !failed;
  } catch (e) {
    if (!context.mounted) return false;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('收藏失败：$e')),
    );
    return false;
  }
}

/// 收藏夹管理：新建 / 重命名 / 设为默认 / 删除。
void showManageFavoritesSheet({
  required BuildContext context,
  required WidgetRef ref,
  required VoidCallback onChanged,
}) {
  final uid = ref.read(accountProvider).value?.activeUser?.uid ?? '';
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _ManageFavoritesSheet(
      uid: uid,
      onChanged: onChanged,
    ),
  );
}

class _ManageFavoritesSheet extends ConsumerStatefulWidget {
  const _ManageFavoritesSheet({
    required this.uid,
    required this.onChanged,
  });

  final String uid;
  final VoidCallback onChanged;

  @override
  ConsumerState<_ManageFavoritesSheet> createState() =>
      _ManageFavoritesSheetState();
}

class _ManageFavoritesSheetState extends ConsumerState<_ManageFavoritesSheet> {
  late Future<List<FavoriteFolder>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = ref
        .read(topicRepositoryProvider)
        .getFavoriteFolders(widget.uid);
  }

  Future<void> _refresh() async {
    setState(_reload);
    await _future;
    widget.onChanged();
  }

  Future<String?> _prompt(String title, {String initial = ''}) {
    return showDialog<String>(
      context: context,
      builder: (_) => _FolderNameDialog(title: title, initial: initial),
    );
  }

  /// 统一执行收藏夹写操作：失败时给出提示，成功时刷新列表并通知外部。
  Future<void> _runFolderAction(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('操作失败：$e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.read(topicRepositoryProvider);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '管理收藏夹',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final name = await _prompt('新建收藏夹名称');
                      if (name == null || name.isEmpty) return;
                      await _runFolderAction(() async {
                        await repo.createFavoriteFolder(name);
                      });
                    },
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('新建'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<FavoriteFolder>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final folders = snap.data ?? const <FavoriteFolder>[];
                  if (folders.isEmpty) {
                    return const Center(child: Text('暂无自定义收藏夹'));
                  }
                  return ListView.builder(
                    itemCount: folders.length,
                    itemBuilder: (context, i) {
                      final folder = folders[i];
                      return ListTile(
                        leading: Icon(
                          folder.isDefault
                              ? Icons.star
                              : Icons.folder_outlined,
                        ),
                        title: Text(
                          folder.name.isEmpty ? '默认收藏夹' : folder.name,
                        ),
                        subtitle: Text('${folder.length} 帖'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!folder.isDefault)
                              IconButton(
                                tooltip: '设为默认',
                                onPressed: () => _runFolderAction(() async {
                                  await repo.renameFavoriteFolder(
                                    folder.id,
                                    folder.name,
                                    isDefault: true,
                                  );
                                }),
                                icon: const Icon(Icons.star_border, size: 20),
                              ),
                            IconButton(
                              tooltip: '重命名',
                              onPressed: () async {
                                final name = await _prompt(
                                  '重命名收藏夹',
                                  initial: folder.name,
                                );
                                if (name == null || name.isEmpty) return;
                                await _runFolderAction(() async {
                                  await repo.renameFavoriteFolder(
                                    folder.id,
                                    name,
                                    isDefault: folder.isDefault,
                                  );
                                });
                              },
                              icon: const Icon(Icons.edit_outlined, size: 20),
                            ),
                            if (!folder.isDefault)
                              IconButton(
                                tooltip: '删除',
                                onPressed: () async {
                                  final confirmed = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: const Text('删除收藏夹'),
                                      content: Text(
                                        '确认删除「${folder.name}」吗？',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.of(ctx).pop(false),
                                          child: const Text('取消'),
                                        ),
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.of(ctx).pop(true),
                                          child: const Text('删除'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirmed != true) return;
                                  await _runFolderAction(() async {
                                    await repo.deleteFavoriteFolder(folder.id);
                                  });
                                },
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 20,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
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

/// 收藏夹名称输入对话框：控制器随对话框生命周期释放。
class _FolderNameDialog extends StatefulWidget {
  const _FolderNameDialog({required this.title, this.initial = ''});

  final String title;
  final String initial;

  @override
  State<_FolderNameDialog> createState() => _FolderNameDialogState();
}

class _FolderNameDialogState extends State<_FolderNameDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(controller: _ctrl, autofocus: true),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
