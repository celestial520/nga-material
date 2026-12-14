import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/forum.dart';
import '../../providers/app_providers.dart';

/// 添加版块大尺寸底部弹窗。
///
/// 顶部搜索框：本地分类实时过滤 + 远程 `searchForumByName`；输入纯数字或
/// `-7` 这类带负号数字时，展示一条「按 FID 直达 / 添加」快捷条目。
/// 下方复用 [forumCategoriesProvider] 的全部版块分类，每个版块可一键收藏 / 移出。
class AddForumSheet extends ConsumerStatefulWidget {
  const AddForumSheet({super.key, required this.onOpenForum});

  /// 打开版块页的回调，由调用方提供，避免弹窗直接依赖页面。
  final ValueChanged<Forum> onOpenForum;

  @override
  ConsumerState<AddForumSheet> createState() => _AddForumSheetState();
}

class _AddForumSheetState extends ConsumerState<AddForumSheet> {
  final _searchCtrl = TextEditingController();
  String _keyword = '';
  bool _searching = false;
  List<Forum> _remoteResults = const [];
  String? _searchError;
  final Set<String> _busy = <String>{};

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _searchCtrl.removeListener(_onTextChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final value = _searchCtrl.text.trim();
    if (value == _keyword) return;
    setState(() => _keyword = value);
    _runRemoteSearch(value);
  }

  /// 纯数字或带负号数字（如 `7`、`-7`）视为 FID 直达。
  int? get _directFid => int.tryParse(_keyword);

  Future<void> _runRemoteSearch(String keyword) async {
    if (keyword.isEmpty || _directFid != null) {
      if (mounted) setState(() => _remoteResults = const []);
      return;
    }
    final seq = keyword;
    if (mounted) {
      setState(() {
        _searching = true;
        _searchError = null;
      });
    }
    try {
      final results = await ref
          .read(forumRepositoryProvider)
          .searchForumByName(keyword);
      if (!mounted || seq != _keyword) return;
      setState(() {
        _remoteResults = results;
        _searching = false;
      });
    } catch (e) {
      if (!mounted || seq != _keyword) return;
      setState(() {
        _searching = false;
        _searchError = '远程搜索失败：$e';
      });
    }
  }

  Future<void> _toggleFavourite(Forum forum) async {
    final key = forum.identity.storageKey;
    if (!_busy.add(key)) return;
    try {
      await ref.read(favouriteForumsProvider.notifier).toggle(forum);
    } finally {
      _busy.remove(key);
    }
  }

  List<ForumGroup> _filteredGroups(List<ForumCategory> categories) {
    if (_keyword.isEmpty || _directFid != null) {
      return [
        for (final c in categories) ...c.groups,
      ];
    }
    final kw = _keyword.toLowerCase();
    final groups = <ForumGroup>[];
    for (final c in categories) {
      for (final g in c.groups) {
        final matched = g.forumList
            .where((f) => f.name.toLowerCase().contains(kw))
            .toList();
        if (matched.isNotEmpty) groups.add(ForumGroup(g.name, matched));
      }
    }
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final favAsync = ref.watch(favouriteForumsProvider);
    final catAsync = ref.watch(forumCategoriesProvider);
    final scheme = Theme.of(context).colorScheme;
    final favouriteKeys = {
      for (final f in favAsync.value ?? const <Forum>[]) f.identity.storageKey,
    };

    final groups = catAsync.maybeWhen(
      data: _filteredGroups,
      orElse: () => <ForumGroup>[],
    );
    final directFid = _directFid;

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.86,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Icon(Icons.add_circle_outline, color: scheme.primary),
                const SizedBox(width: 8),
                Text('添加版块', style: Theme.of(context).textTheme.titleLarge),
                const Spacer(),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: '搜索版块名称，或输入 FID（如 -7）直达',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                suffixIcon: _searching
                    ? const Padding(
                        padding: EdgeInsets.all(10),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : (_keyword.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () => _searchCtrl.clear(),
                            icon: const Icon(Icons.clear),
                          )),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
              children: [
                if (directFid != null)
                  _buildDirectFidTile(directFid, favouriteKeys),
                if (_searchError != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      _searchError!,
                      style: TextStyle(color: scheme.error, fontSize: 13),
                    ),
                  ),
                if (_remoteResults.isNotEmpty) ...[
                  _sectionLabel('远程搜索结果'),
                  for (final f in _remoteResults.take(20))
                    _buildForumTile(f, favouriteKeys),
                ],
                if (catAsync.isLoading)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (catAsync.hasError)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Text('版块目录加载失败：${catAsync.error}'),
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: () =>
                              ref.invalidate(forumCategoriesProvider),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  )
                else
                  for (final group in groups) ...[
                    _sectionLabel(group.name),
                    for (final f in group.forumList)
                      _buildForumTile(f, favouriteKeys),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String label) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 12, 6, 4),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
        ),
      );

  Widget _buildDirectFidTile(int fid, Set<String> favouriteKeys) {
    final forum = Forum(fid, '版块 $fid');
    final added = favouriteKeys.contains(forum.identity.storageKey);
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          child: Text(fid.abs().toString().substring(0, 1)),
        ),
        title: Text('按 FID 直达 / 添加版块 (FID: $fid)'),
        subtitle: const Text('点击右侧按钮加入我的收藏；打开版块可在收藏页长按移除'),
        trailing: _buildToggleButton(forum, added),
        onTap: () {
          Navigator.of(context).pop();
          widget.onOpenForum(forum);
        },
      ),
    );
  }

  Widget _buildForumTile(Forum forum, Set<String> favouriteKeys) {
    final added = favouriteKeys.contains(forum.identity.storageKey);
    return ListTile(
      dense: true,
      leading: const Icon(Icons.forum_outlined, size: 20),
      title: Text(forum.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('FID: ${forum.fid}', style: const TextStyle(fontSize: 11)),
      trailing: _buildToggleButton(forum, added),
    );
  }

  Widget _buildToggleButton(Forum forum, bool added) {
    final key = forum.identity.storageKey;
    final busy = _busy.contains(key);
    if (added) {
      return IconButton(
        tooltip: '移出收藏',
        onPressed: busy ? null : () => _toggleFavourite(forum),
        icon: const Icon(Icons.check_circle, color: Colors.green),
      );
    }
    return FilledButton.tonal(
      onPressed: busy ? null : () => _toggleFavourite(forum),
      child: const Text('添加'),
    );
  }
}
