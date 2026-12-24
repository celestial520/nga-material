import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/page_transitions.dart';
import '../../core/ui_motion.dart';
import '../../data/models/forum.dart';
import '../../providers/app_providers.dart';
import '../widgets/add_forum_sheet.dart';
import 'forum_detail_page.dart';
import '../../data/sources/forum_source.dart';
import 'hupu/hupu_home_view.dart';
import 'notifications_messages_page.dart';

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

  final ScrollController _favScrollCtrl = ScrollController();
  final GlobalKey _favGridKey = GlobalKey();
  Timer? _autoScrollTimer;
  double _autoScrollDelta = 0;

  @override
  void dispose() {
    _stopAutoScroll();
    _favScrollCtrl.dispose();
    super.dispose();
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    _autoScrollDelta = 0;
  }

  void _handleDragAutoScroll(Offset globalPosition) {
    final box = _favGridKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !_favScrollCtrl.hasClients) {
      _stopAutoScroll();
      return;
    }
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    const edgeExtent = 72.0;
    double delta = 0;
    if (globalPosition.dy < top + edgeExtent) {
      final ratio = ((top + edgeExtent - globalPosition.dy) / edgeExtent)
          .clamp(0.2, 1.0);
      delta = -14.0 * ratio;
    } else if (globalPosition.dy > bottom - edgeExtent) {
      final ratio = ((globalPosition.dy - (bottom - edgeExtent)) / edgeExtent)
          .clamp(0.2, 1.0);
      delta = 14.0 * ratio;
    }
    if (delta == 0) {
      _stopAutoScroll();
      return;
    }
    _autoScrollDelta = delta;
    _autoScrollTimer ??= Timer.periodic(
      const Duration(milliseconds: 16),
      (_) {
        if (!mounted || !_favScrollCtrl.hasClients || _autoScrollDelta == 0) {
          _stopAutoScroll();
          return;
        }
        final pos = _favScrollCtrl.position;
        final next = (pos.pixels + _autoScrollDelta).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        );
        if ((next - pos.pixels).abs() > 0.1) {
          _favScrollCtrl.jumpTo(next);
        }
      },
    );
  }

  void _openForum(BuildContext context, Forum forum, {Rect? sourceRect}) {
    Navigator.of(context).push(
      SourceContainerPageRoute<void>(
        sourceRect: sourceRect,
        sourceBorderRadius: 18.0,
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
    _stopAutoScroll();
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
    _stopAutoScroll();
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

  void _openAddForumSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      sheetAnimationStyle: AppMotion.sheetAnimationStyle,
      builder: (_) => DeferredFrameMount(
        frames: 1,
        placeholder: const SizedBox(height: 320),
        child: AddForumSheet(
          onOpenForum: (forum) => _openForum(context, forum),
        ),
      ),
    );
  }

  void _openNotifications(BuildContext context) {
    Navigator.of(context).push(
      SpringOptionPageRoute<void>(
        builder: (_) => const NotificationsMessagesPage(),
      ),
    );
  }

  /// 我的收藏网格：编辑态禁用下拉刷新，其余态支持下拉同步账号收藏。
  Widget _buildFavouriteGrid(List<Forum> activeForums, ColorScheme scheme) {
    final grid = GridView.builder(
      key: _favGridKey,
      controller: _favScrollCtrl,
      padding: const EdgeInsets.all(14),
      scrollCacheExtent: ScrollCacheExtent.pixels(1000),
      physics: _kForumScrollPhysics,
      addRepaintBoundaries: false,
      addAutomaticKeepAlives: false,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 190,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 2.35,
      ),
      itemCount: activeForums.length,
      // 按 key 找回元素，重排时拖动中的卡片不会被重建，手势也不中断。
      findChildIndexCallback: (key) {
        final value = key is ValueKey<String> ? key.value : null;
        const prefix = 'fav-drag-';
        if (value == null || !value.startsWith(prefix)) return null;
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
            enableNetworkIcons: widget.enableNetworkIcons,
            onTap: () => _openForum(context, forum),
            onTapWithRect: (rect) =>
                _openForum(context, forum, sourceRect: rect),
            onLongPress: () => _enterEditMode(activeForums),
          );
        }
        final dragKey = forum.identity.storageKey;
        return LayoutBuilder(
          key: ValueKey('fav-drag-$dragKey'),
          builder: (context, constraints) => DragTarget<String>(
            onWillAcceptWithDetails: (details) => details.data != dragKey,
            onMove: (details) {
              final moved = details.data;
              if (moved == dragKey) return;
              final last = _lastSwapAt;
              if (last != null &&
                  DateTime.now().difference(last).inMilliseconds <
                      _swapCooldownMs) {
                return;
              }
              _reorderDraft(moved, dragKey);
            },
            builder: (context, _, _) => LongPressDraggable<String>(
              data: dragKey,
              delay: const Duration(milliseconds: 160),
              onDragStarted: () => _startDrag(dragKey),
              onDragUpdate: (details) =>
                  _handleDragAutoScroll(details.globalPosition),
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
                    borderRadius: BorderRadius.circular(16),
                    clipBehavior: Clip.antiAlias,
                    child: _ForumGridCard(
                      forum: forum,
                      enableNetworkIcons: widget.enableNetworkIcons,
                      editing: true,
                      onTap: () {},
                    ),
                  ),
                ),
              ),
              childWhenDragging: Container(
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.45),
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
                enableNetworkIcons: widget.enableNetworkIcons,
                editing: true,
                onTap: () {},
                onRemove: () => _removeDraftItem(index),
              ),
            ),
          ),
        );
      },
    );
    final content = _editingFavs
        ? grid
        : RefreshIndicator(
            onRefresh: () async {
              await ref.read(favouriteForumsProvider.notifier).syncRemote();
            },
            child: grid,
          );
    return ScrollConfiguration(
      behavior: const _BouncingNoStretchScrollBehavior(),
      child: content,
    );
  }

  @override
  Widget build(BuildContext context) {
    final favAsync = ref.watch(favouriteForumsProvider);
    final unread = ref.watch(notificationUnreadProvider);
    final scheme = Theme.of(context).colorScheme;
    final activeSource = ref.watch(activeForumSourceProvider);
    final isHupu = activeSource == ForumSource.hupu;

    final sourceSwitcher = SegmentedButton<ForumSource>(
      segments: const [
        ButtonSegment<ForumSource>(
          value: ForumSource.nga,
          label: Text('NGA'),
        ),
        ButtonSegment<ForumSource>(
          value: ForumSource.hupu,
          label: Text('虎扑'),
        ),
      ],
      selected: {activeSource},
      showSelectedIcon: false,
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onSelectionChanged: (selection) {
        if (selection.isEmpty) return;
        final next = selection.first;
        if (next != activeSource) {
          if (_editingFavs) {
            _stopAutoScroll();
            setState(() {
              _editingFavs = false;
              _draftFavs = null;
              _draggingIdentity = null;
              _lastSwapAt = null;
            });
          }
          ref.read(activeForumSourceProvider.notifier).select(next);
        }
      },
    );

    if (isHupu) {
      return DefaultTabController(
        key: const ValueKey('source-hupu'),
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: sourceSwitcher,
            scrolledUnderElevation: 0,
            actions: [
              IconButton(
                tooltip: '添加虎扑版块',
                onPressed: () => showOpenCustomHupuBoardDialog(context, ref: ref),
                icon: const Icon(Icons.add),
              ),
            ],
            bottom: const TabBar(
              tabs: [
                Tab(text: '我的收藏'),
                Tab(text: '全部版块'),
              ],
            ),
          ),
          body: const HupuHomeBody(),
        ),
      );
    }

    return DefaultTabController(
      key: const ValueKey('source-nga'),
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: sourceSwitcher,
          scrolledUnderElevation: 0,
          actions: [
            IconButton(
              tooltip: '通知与私信',
              onPressed: () => _openNotifications(context),
              icon: Badge(
                isLabelVisible: unread > 0,
                label: Text(unread > 99 ? '99+' : '$unread'),
                child: const Icon(Icons.notifications_outlined),
              ),
            ),
            IconButton(
              tooltip: '添加版块',
              onPressed: () => _openAddForumSheet(context),
              icon: const Icon(Icons.add),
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
                                '按住版块拖动排序 · 可上下滑动 · 点 × 移除',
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
                          : _buildFavouriteGrid(activeForums, scheme),
                    ),
                  ],
                );
              },
            ),
            _AllCategoriesTab(
              enableNetworkIcons: widget.enableNetworkIcons,
              onOpenForum: (f, rect) =>
                  _openForum(context, f, sourceRect: rect),
            ),
          ],
        ),
      ),
    );
  }
}

class _AllCategoriesTab extends ConsumerWidget {
  const _AllCategoriesTab({
    required this.onOpenForum,
    this.enableNetworkIcons = true,
  });

  final void Function(Forum forum, Rect? sourceRect) onOpenForum;
  final bool enableNetworkIcons;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catAsync = ref.watch(forumCategoriesProvider);
    return catAsync.when(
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
        enableNetworkIcons: enableNetworkIcons,
        onOpenForum: onOpenForum,
        onRefresh: () async {
          try {
            await ref.read(forumRepositoryProvider).fetchForumCategories();
            ref.invalidate(forumCategoriesProvider);
          } catch (e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('刷新版块目录失败：$e')),
              );
            }
          }
        },
      ),
    );
  }
}

class _AllCategoriesSliverView extends StatefulWidget {
  const _AllCategoriesSliverView({
    required this.categories,
    required this.onOpenForum,
    this.enableNetworkIcons = true,
    this.onRefresh,
  });

  final List<ForumCategory> categories;
  final void Function(Forum forum, Rect? sourceRect) onOpenForum;
  final bool enableNetworkIcons;
  final Future<void> Function()? onRefresh;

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
    final scrollView = CustomScrollView(
      key: ValueKey('cat-${activeCategory.id}'),
      scrollCacheExtent: ScrollCacheExtent.pixels(1000),
      physics: _kForumScrollPhysics,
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
              addRepaintBoundaries: false,
              addAutomaticKeepAlives: false,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 190,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.4,
              ),
              itemCount: group.forumList.length,
              itemBuilder: (context, i) {
                final forum = group.forumList[i];
                return _ForumGridCard(
                  forum: forum,
                  enableNetworkIcons: widget.enableNetworkIcons,
                  onTap: () => widget.onOpenForum(forum, null),
                  onTapWithRect: (rect) => widget.onOpenForum(forum, rect),
                );
              },
            ),
          ),
        ],
        const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
      ],
    );

    final bodyScroll = widget.onRefresh != null
        ? RefreshIndicator(
            onRefresh: widget.onRefresh!,
            child: scrollView,
          )
        : scrollView;

    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ScrollConfiguration(
            behavior: const _BouncingNoStretchScrollBehavior(),
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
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
        ),
        const Divider(height: 1),
        Expanded(
          child: ScrollConfiguration(
            behavior: const _BouncingNoStretchScrollBehavior(),
            child: bodyScroll,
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
    this.onTapWithRect,
    this.onLongPress,
    this.onRemove,
    this.editing = false,
    this.enableNetworkIcons = true,
  });

  final Forum forum;
  final VoidCallback onTap;
  final ValueChanged<Rect?>? onTapWithRect;
  final VoidCallback? onLongPress;
  final VoidCallback? onRemove;
  final bool editing;
  final bool enableNetworkIcons;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final card = RepaintBoundary(
      child: PressScale(
        style: AppPress.card,
        enabled: !editing,
        child: Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: editing
            ? null
            : () {
                if (onTapWithRect != null) {
                  onTapWithRect!(captureWidgetRect(context));
                } else {
                  onTap();
                }
              },
        onLongPress: editing ? null : onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          child: Row(
            children: [
              _ForumIconBox(
                imageUrl: forum.iconUrl,
                enableNetworkIcons: enableNetworkIcons,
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
    );
    if (!editing || onRemove == null) return card;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: card),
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
    );
  }
}

class _ForumIconBox extends StatelessWidget {
  const _ForumIconBox({
    required this.imageUrl,
    required this.enableNetworkIcons,
  });

  final String imageUrl;
  final bool enableNetworkIcons;

  static final ImageProvider<Object> _defaultAsset = ResizeImage(
    const AssetImage('assets/images/default_forum_icon.png'),
    width: 96,
    height: 96,
  );

  Widget _buildDecorated(ImageProvider<Object> provider) {
    return SizedBox(
      width: 34,
      height: 34,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          image: DecorationImage(image: provider, fit: BoxFit.cover),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!enableNetworkIcons) {
      return _buildDecorated(_defaultAsset);
    }
    return CachedNetworkImage(
      imageUrl: imageUrl,
      width: 34,
      height: 34,
      memCacheWidth: 96,
      memCacheHeight: 96,
      useOldImageOnUrlChange: true,
      placeholderFadeInDuration: Duration.zero,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      imageBuilder: (_, provider) => _buildDecorated(
        ResizeImage.resizeIfNeeded(96, 96, provider),
      ),
      placeholder: (_, _) => _buildDecorated(_defaultAsset),
      errorWidget: (_, _, _) => _buildDecorated(_defaultAsset),
    );
  }
}

const ScrollPhysics _kForumScrollPhysics = BouncingScrollPhysics(
  parent: AlwaysScrollableScrollPhysics(),
);

class _BouncingNoStretchScrollBehavior extends MaterialScrollBehavior {
  const _BouncingNoStretchScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
