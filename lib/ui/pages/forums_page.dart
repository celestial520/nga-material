import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/forum.dart';
import '../../providers/app_providers.dart';
import 'forum_detail_page.dart';

/// 按版块唯一标识把 [draggedKey] 移动到 [targetKey] 当前所在的格子。
///
/// 关键点是每次都用 [Forum.identity] 的字符串标识**实时查找下标**，
/// 而不是沿用拖动开始时的静态 `index`——重排一次之后旧下标就失效了，
/// 继续按旧下标搬运会把无辜版块反复挪来挪去（抽搐 / 松手错位）。
/// 找不到对应版块、或两者重合时原样返回（返回同一实例，调用方可据此跳过 setState）。
List<Forum> reorderByIdentity(
  List<Forum> list,
  String draggedKey,
  String targetKey,
) {
  final fromIndex = list.indexWhere(
    (f) => f.identity.storageKey == draggedKey,
  );
  final toIndex = list.indexWhere(
    (f) => f.identity.storageKey == targetKey,
  );
  if (fromIndex < 0 || toIndex < 0 || fromIndex == toIndex) return list;
  final next = List<Forum>.of(list);
  next.insert(toIndex, next.removeAt(fromIndex));
  return next;
}

class ForumsPage extends ConsumerStatefulWidget {
  const ForumsPage({super.key, this.enableNetworkIcons = true});

  final bool enableNetworkIcons;

  @override
  ConsumerState<ForumsPage> createState() => _ForumsPageState();
}

class _ForumsPageState extends ConsumerState<ForumsPage> {
  /// 相邻格子让位的最小间隔，避免手指停在边缘时来回抖动。
  static const int _swapCooldownMs = 120;

  bool _editingFavs = false;
  List<Forum>? _draftFavs;

  /// 当前正在被拖动的版块标识（`Forum.identity.storageKey`）。
  String? _draggingIdentity;

  /// 上一次触发让位的时间，用于给 `onMove` 降温。
  DateTime? _lastSwapAt;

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

  void _enterEditMode(List<Forum> forums) {
    HapticFeedback.mediumImpact();
    setState(() {
      _editingFavs = true;
      _draftFavs = List<Forum>.of(forums);
      _draggingIdentity = null;
      _lastSwapAt = null;
    });
  }

  Future<void> _finishEditMode() async {
    final ordered = _draftFavs;
    setState(() {
      _editingFavs = false;
      _draftFavs = null;
      _draggingIdentity = null;
      _lastSwapAt = null;
    });
    if (ordered != null) {
      await ref.read(favouriteForumsProvider.notifier).reorder(ordered);
    }
  }

  void _startDrag(String identity) {
    HapticFeedback.selectionClick();
    setState(() => _draggingIdentity = identity);
  }

  void _endDrag() {
    if (!mounted || (_draggingIdentity == null && _lastSwapAt == null)) return;
    setState(() {
      _draggingIdentity = null;
      _lastSwapAt = null;
    });
  }

  /// 把正在拖动的版块实时移到目标版块所在的格子。
  void _reorderDraft(String draggedKey, String targetKey) {
    final list = _draftFavs;
    if (list == null) return;
    final next = reorderByIdentity(list, draggedKey, targetKey);
    if (identical(next, list)) return;
    setState(() {
      _draftFavs = next;
      _lastSwapAt = DateTime.now();
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _removeDraftItem(int index) async {
    final list = _draftFavs;
    if (list == null || index < 0 || index >= list.length) return;
    final removed = list[index];
    setState(() => list.removeAt(index));
    await ref.read(favouriteForumsProvider.notifier).reorder(list);
    await ref.read(favouriteForumsProvider.notifier).toggle(removed);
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
  Widget build(BuildContext context) {
    final favAsync = ref.watch(favouriteForumsProvider);
    final catAsync = ref.watch(forumCategoriesProvider);
    final user = ref.watch(accountProvider).value?.activeUser;
    final scheme = Theme.of(context).colorScheme;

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
          // 编辑排序时锁死横向滑动，避免拖动版块误切到「全部版块」
          physics: _editingFavs ? const NeverScrollableScrollPhysics() : null,
          children: [
            favAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('加载收藏版块失败: $e')),
              data: (forums) {
                final activeForums = _editingFavs ? (_draftFavs ?? forums) : forums;
                if (activeForums.isEmpty && !_editingFavs) {
                  return const Center(child: Text('暂无收藏版块，去全部版块挑几个吧'));
                }
                return Column(
                  children: [
                    if (_editingFavs)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                        color: scheme.secondaryContainer.withValues(alpha: 0.65),
                        child: Row(
                          children: [
                            Icon(
                              Icons.drag_indicator,
                              size: 18,
                              color: scheme.onSecondaryContainer,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '拖动版块调整排序 · 点 × 移除收藏',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: scheme.onSecondaryContainer,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                            FilledButton.tonal(
                              onPressed: _finishEditMode,
                              child: const Text('完成'),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: activeForums.isEmpty
                          ? const Center(child: Text('暂无收藏版块，点右上角完成'))
                          : GridView.builder(
                              padding: const EdgeInsets.all(14),
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 190,
                                    mainAxisSpacing: 10,
                                    crossAxisSpacing: 10,
                                    childAspectRatio: 2.35,
                                  ),
                              itemCount: activeForums.length,
                              // 按 key 找回元素，重排时拖动中的卡片不会被重建，
                              // 手势也就不会中途断开。
                              findChildIndexCallback: (key) {
                                final value = key is ValueKey<String>
                                    ? key.value
                                    : null;
                                const prefix = 'fav-drag-';
                                if (value == null ||
                                    !value.startsWith(prefix)) {
                                  return null;
                                }
                                final identity = value.substring(prefix.length);
                                final idx = activeForums.indexWhere(
                                  (f) => f.identity.storageKey == identity,
                                );
                                return idx < 0 ? null : idx;
                              },
                              itemBuilder: (context, index) {
                                final forum = activeForums[index];
                                if (!_editingFavs) {
                                  return _ForumGridCard(
                                    forum: forum,
                                    enableNetworkIcons:
                                        widget.enableNetworkIcons,
                                    onTap: () => _openForum(context, forum),
                                    onLongPress: () => _enterEditMode(forums),
                                  );
                                }
                                final dragKey = forum.identity.storageKey;
                                return LayoutBuilder(
                                  key: ValueKey('fav-drag-$dragKey'),
                                  builder: (context, constraints) =>
                                      DragTarget<String>(
                                    onWillAcceptWithDetails: (details) =>
                                        details.data != dragKey,
                                    onMove: (details) {
                                      final moved = details.data;
                                      if (moved == dragKey) return;
                                      final last = _lastSwapAt;
                                      if (last != null &&
                                          DateTime.now()
                                                  .difference(last)
                                                  .inMilliseconds <
                                              _swapCooldownMs) {
                                        return;
                                      }
                                      _reorderDraft(moved, dragKey);
                                    },
                                    builder: (context, _, _) =>
                                        Draggable<String>(
                                      data: dragKey,
                                      onDragStarted: () => _startDrag(dragKey),
                                      onDragEnd: (_) => _endDrag(),
                                      onDragCompleted: _endDrag,
                                      onDraggableCanceled: (_, _) => _endDrag(),
                                      feedback: SizedBox(
                                        width: constraints.maxWidth,
                                        height: constraints.maxHeight,
                                        child: Transform.scale(
                                          scale: 1.04,
                                          child: Material(
                                            elevation: 8,
                                            color: scheme.surface,
                                            borderRadius:
                                                BorderRadius.circular(16),
                                            clipBehavior: Clip.antiAlias,
                                            child: _ForumGridCard(
                                              forum: forum,
                                              enableNetworkIcons:
                                                  widget.enableNetworkIcons,
                                              editing: true,
                                              onTap: () {},
                                            ),
                                          ),
                                        ),
                                      ),
                                      childWhenDragging: Container(
                                        decoration: BoxDecoration(
                                          color: scheme.primaryContainer
                                              .withValues(alpha: 0.25),
                                          borderRadius:
                                              BorderRadius.circular(16),
                                          border: Border.all(
                                            color: scheme.primary.withValues(
                                              alpha: 0.45,
                                            ),
                                            width: 1.2,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Icon(
                                          Icons.drag_indicator,
                                          size: 18,
                                          color: scheme.primary,
                                        ),
                                      ),
                                      child: _ForumGridCard(
                                        forum: forum,
                                        enableNetworkIcons:
                                            widget.enableNetworkIcons,
                                        editing: true,
                                        onTap: () {},
                                        onRemove: () =>
                                            _removeDraftItem(index),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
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
              data: (categories) => _AllCategoriesSliverView(
                categories: categories,
                onOpenForum: (f) => _openForum(context, f),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AllCategoriesSliverView extends StatefulWidget {
  const _AllCategoriesSliverView({
    required this.categories,
    required this.onOpenForum,
  });

  final List<ForumCategory> categories;
  final ValueChanged<Forum> onOpenForum;

  @override
  State<_AllCategoriesSliverView> createState() =>
      _AllCategoriesSliverViewState();
}

class _AllCategoriesSliverViewState extends State<_AllCategoriesSliverView>
    with AutomaticKeepAliveClientMixin {
  int _selectedCategoryIdx = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.categories.isEmpty) {
      return const Center(child: Text('暂无版块分类'));
    }
    final safeIdx = _selectedCategoryIdx.clamp(0, widget.categories.length - 1);
    final activeCategory = widget.categories[safeIdx];
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            scrollDirection: Axis.horizontal,
            itemCount: widget.categories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, idx) {
              final cat = widget.categories[idx];
              final selected = idx == safeIdx;
              return ChoiceChip(
                label: Text(cat.name),
                selected: selected,
                onSelected: (_) => setState(() => _selectedCategoryIdx = idx),
              );
            },
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: CustomScrollView(
            key: ValueKey('cat-${activeCategory.id}'),
            slivers: [
              for (final group in activeCategory.groups) ...[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  sliver: SliverToBoxAdapter(
                    child: Text(
                      group.name,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  sliver: SliverGrid.builder(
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
                      onTap: () => widget.onOpenForum(group.forumList[i]),
                    ),
                  ),
                ),
              ],
              const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
            ],
          ),
        ),
      ],
    );
  }
}

class _ForumGridCard extends StatelessWidget {
  const _ForumGridCard({
    required this.forum,
    required this.onTap,
    this.onLongPress,
    this.onRemove,
    this.editing = false,
    this.enableNetworkIcons = true,
  });

  final Forum forum;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onRemove;
  final bool editing;
  final bool enableNetworkIcons;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: editing ? null : onTap,
                onLongPress: editing ? null : onLongPress,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: enableNetworkIcons
                            ? CachedNetworkImage(
                                imageUrl: forum.iconUrl,
                                width: 34,
                                height: 34,
                                memCacheWidth: 96,
                                memCacheHeight: 96,
                                fadeInDuration: Duration.zero,
                                fadeOutDuration: Duration.zero,
                                fit: BoxFit.cover,
                                placeholder: (_, _) => Image.asset(
                                  'assets/images/default_forum_icon.png',
                                  width: 34,
                                  height: 34,
                                ),
                                errorWidget: (_, _, _) => Image.asset(
                                  'assets/images/default_forum_icon.png',
                                  width: 34,
                                  height: 34,
                                ),
                              )
                            : Image.asset(
                                'assets/images/default_forum_icon.png',
                                width: 34,
                                height: 34,
                              ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          forum.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (editing)
                        Icon(
                          Icons.drag_handle,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (editing && onRemove != null)
            Positioned(
              right: -4,
              top: -4,
              child: InkWell(
                onTap: onRemove,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: scheme.error,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.close,
                    size: 14,
                    color: scheme.onError,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
