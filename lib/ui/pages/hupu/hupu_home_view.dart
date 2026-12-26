import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/page_transitions.dart';
import '../../../core/ui_motion.dart';
import '../../../data/hupu/hupu_models.dart';
import '../../../providers/app_providers.dart';
import 'hupu_board_page.dart';

/// 按 slug 实时调整虎扑收藏版块顺序（与 NGA `reorderByIdentity` 逻辑一致）。
List<HupuBoard> reorderHupuBoardsBySlug(
  List<HupuBoard> list,
  String draggedSlug,
  String targetSlug,
) {
  final fromIndex = list.indexWhere((b) => b.slug == draggedSlug);
  final toIndex = list.indexWhere((b) => b.slug == targetSlug);
  if (fromIndex < 0 || toIndex < 0 || fromIndex == toIndex) return list;
  final next = List<HupuBoard>.of(list);
  next.insert(toIndex, next.removeAt(fromIndex));
  return next;
}

/// 虎扑首页内容视图（与 NGA 首页结构一致）：
/// - Tab 1：我的版块（步行街热榜默认置顶，支持长按拖拽排序与取消收藏）
/// - Tab 2：全部版块（按分类展示 + 关键词搜索 + 星标一键收藏）
class HupuHomeBody extends StatefulWidget {
  const HupuHomeBody({super.key});

  @override
  State<HupuHomeBody> createState() => _HupuHomeBodyState();
}

class _HupuHomeBodyState extends State<HupuHomeBody> {
  bool _isEditingBoards = false;

  @override
  Widget build(BuildContext context) {
    return TabBarView(
      physics: _isEditingBoards ? const NeverScrollableScrollPhysics() : null,
      children: [
        _HupuMyBoardsTab(
          onEditingChanged: (editing) {
            if (mounted && _isEditingBoards != editing) {
              setState(() => _isEditingBoards = editing);
            }
          },
        ),
        const _HupuAllBoardsTab(),
      ],
    );
  }
}

class _HupuMyBoardsTab extends ConsumerStatefulWidget {
  const _HupuMyBoardsTab({this.onEditingChanged});

  final ValueChanged<bool>? onEditingChanged;

  @override
  ConsumerState<_HupuMyBoardsTab> createState() => _HupuMyBoardsTabState();
}

class _HupuMyBoardsTabState extends ConsumerState<_HupuMyBoardsTab>
    with AutomaticKeepAliveClientMixin {
  static const int _swapCooldownMs = 120;

  bool _editing = false;
  List<HupuBoard>? _draft;
  String? _draggingSlug;
  DateTime? _lastSwapAt;

  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _gridKey = GlobalKey();
  Timer? _autoScrollTimer;
  double _autoScrollDelta = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _stopAutoScroll();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    _autoScrollDelta = 0;
  }

  void _handleDragAutoScroll(Offset globalPosition) {
    final box = _gridKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !_scrollCtrl.hasClients) {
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
        if (!mounted || !_scrollCtrl.hasClients || _autoScrollDelta == 0) {
          _stopAutoScroll();
          return;
        }
        final pos = _scrollCtrl.position;
        final next = (pos.pixels + _autoScrollDelta).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        );
        if ((next - pos.pixels).abs() > 0.1) {
          _scrollCtrl.jumpTo(next);
        }
      },
    );
  }

  void _openBoard(BuildContext context, HupuBoard board, {Rect? sourceRect}) {
    Navigator.of(context).push(
      SourceContainerPageRoute<void>(
        sourceRect: sourceRect,
        sourceBorderRadius: 18.0,
        builder: (_) => HupuBoardPage(slug: board.slug, title: board.name),
      ),
    );
  }

  void _enterEditMode(List<HupuBoard> boards) {
    HapticFeedback.mediumImpact();
    setState(() {
      _editing = true;
      _draft = List<HupuBoard>.of(boards);
      _draggingSlug = null;
      _lastSwapAt = null;
    });
    widget.onEditingChanged?.call(true);
  }

  Future<void> _finishEditMode() async {
    _stopAutoScroll();
    final ordered = _draft;
    setState(() {
      _editing = false;
      _draft = null;
      _draggingSlug = null;
      _lastSwapAt = null;
    });
    widget.onEditingChanged?.call(false);
    if (ordered != null) {
      await ref.read(hupuFavouriteBoardsProvider.notifier).reorder(ordered);
    }
  }

  void _startDrag(String slug) {
    HapticFeedback.selectionClick();
    setState(() => _draggingSlug = slug);
  }

  void _endDrag() {
    _stopAutoScroll();
    if (!mounted || (_draggingSlug == null && _lastSwapAt == null)) return;
    setState(() {
      _draggingSlug = null;
      _lastSwapAt = null;
    });
  }

  void _reorderDraft(String draggedSlug, String targetSlug) {
    final list = _draft;
    if (list == null) return;
    final next = reorderHupuBoardsBySlug(list, draggedSlug, targetSlug);
    if (identical(next, list)) return;
    setState(() {
      _draft = next;
      _lastSwapAt = DateTime.now();
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _removeDraftItem(int index) async {
    final list = _draft;
    if (list == null || index < 0 || index >= list.length) return;
    setState(() => list.removeAt(index));
    await ref.read(hupuFavouriteBoardsProvider.notifier).reorder(list);
  }

  Future<void> _syncRemoteBoards() async {
    final account = ref.read(hupuAccountProvider);
    if (account == null || !account.isValid) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text('请先在「我的」页登录虎扑账号后再下拉同步'),
        ),
      );
      return;
    }
    final count = await ref
        .read(hupuFavouriteBoardsProvider.notifier)
        .syncRemote();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(
          count > 0
              ? '已同步 $count 个虎扑关注版块'
              : '虎扑网页端未返回关注版块，可在「全部版块」星标或点右上角 + 添加',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    final savedBoards = ref.watch(hupuFavouriteBoardsProvider);
    final activeBoards = _editing ? (_draft ?? savedBoards) : savedBoards;

    if (activeBoards.isEmpty) {
      return RefreshIndicator(
        onRefresh: _syncRemoteBoards,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 80),
          children: [
            Icon(
              Icons.favorite_border,
              size: 48,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              '还没有收藏的虎扑版块',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              '去「全部版块」点亮收藏，或点击右上角 + 添加任意版块',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (_editing) ...[
              const SizedBox(height: 14),
              Center(
                child: FilledButton.tonal(
                  onPressed: _finishEditMode,
                  child: const Text('完成编辑'),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      children: [
        if (_editing)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: scheme.secondaryContainer.withValues(alpha: 0.65),
            child: Row(
              children: [
                Icon(
                  Icons.drag_indicator,
                  size: 18,
                  color: scheme.onSecondaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '按住卡片拖动调整顺序，点击角标移出',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSecondaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                FilledButton.tonal(
                  onPressed: _finishEditMode,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('完成'),
                ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _syncRemoteBoards,
            notificationPredicate: (_) => !_editing,
            child: GridView.builder(
            key: _gridKey,
            controller: _scrollCtrl,
            scrollCacheExtent: ScrollCacheExtent.pixels(1000),
            padding: const EdgeInsets.all(14),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 190,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 2.35,
            ),
            itemCount: activeBoards.length,
            findChildIndexCallback: (key) {
              final value = key is ValueKey<String> ? key.value : null;
              const prefix = 'hupu-fav-drag-';
              if (value == null || !value.startsWith(prefix)) return null;
              final slug = value.substring(prefix.length);
              final idx = activeBoards.indexWhere((b) => b.slug == slug);
              return idx < 0 ? null : idx;
            },
            itemBuilder: (context, index) {
              final board = activeBoards[index];
              if (!_editing) {
                return _HupuBoardCard(
                  board: board,
                  onTap: (rect) => _openBoard(context, board, sourceRect: rect),
                  onLongPress: () => _enterEditMode(activeBoards),
                );
              }
              final dragKey = board.slug;
              return LayoutBuilder(
                key: ValueKey('hupu-fav-drag-$dragKey'),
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
                          child: _HupuBoardCard(
                            board: board,
                            editing: true,
                            onTap: (_) {},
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
                    child: _HupuBoardCard(
                      board: board,
                      editing: true,
                      onTap: (_) {},
                      onRemove: () => _removeDraftItem(index),
                    ),
                  ),
                ),
              );
            },
          ),
          ),
        ),
      ],
    );
  }
}

class _HupuAllBoardsTab extends ConsumerStatefulWidget {
  const _HupuAllBoardsTab();

  @override
  ConsumerState<_HupuAllBoardsTab> createState() => _HupuAllBoardsTabState();
}

class _HupuAllBoardsTabState extends ConsumerState<_HupuAllBoardsTab>
    with AutomaticKeepAliveClientMixin {
  final TextEditingController _searchCtrl = TextEditingController();
  String _keyword = '';
  String _selectedCategory = '全部';

  static const List<String> _preferredCategoryOrder = [
    '热门精选',
    '数码与生活',
    '游戏电竞',
    '篮球专区',
    '足球与综合体育',
    '更多版块',
  ];

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openBoard(BuildContext context, HupuBoard board, {Rect? sourceRect}) {
    Navigator.of(context).push(
      SourceContainerPageRoute<void>(
        sourceRect: sourceRect,
        sourceBorderRadius: 16.0,
        builder: (_) => HupuBoardPage(slug: board.slug, title: board.name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    final favs = ref.watch(hupuFavouriteBoardsProvider);
    final directory = ref.watch(hupuBoardDirectoryProvider);
    final favSlugs = {for (final b in favs) normalizeHupuBoardSlug(b.slug)};
    final favNameKeys = {
      for (final b in favs)
        if (normalizeHupuBoardNameKey(b.name).isNotEmpty)
          normalizeHupuBoardNameKey(b.name),
    };
    final filtered = searchHupuBoards(_keyword, source: directory);

    final grouped = <String, List<HupuBoard>>{};
    for (final b in filtered) {
      grouped.putIfAbsent(b.category, () => []).add(b);
    }

    // 整理分类展示顺序：优先预设分类，随后按出现顺序展示线上拉取到的额外分类
    final allCategories = <String>{
      for (final c in _preferredCategoryOrder)
        if (directory.any((b) => b.category == c)) c,
      for (final b in directory)
        if (!_preferredCategoryOrder.contains(b.category)) b.category,
    }.toList();

    final visibleCategories = _keyword.trim().isNotEmpty ||
            _selectedCategory == '全部' ||
            !allCategories.contains(_selectedCategory)
        ? [
            for (final c in allCategories)
              if (grouped[c] != null && grouped[c]!.isNotEmpty) c,
          ]
        : [
            if (grouped[_selectedCategory] != null &&
                grouped[_selectedCategory]!.isNotEmpty)
              _selectedCategory,
          ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: '筛选虎扑版块（名称或路径标识）',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _keyword.isNotEmpty
                  ? IconButton(
                      tooltip: '清除',
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _keyword = '');
                      },
                      icon: const Icon(Icons.clear, size: 18),
                    )
                  : null,
              isDense: true,
              filled: true,
              fillColor: scheme.surfaceContainerLow,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (v) => setState(() => _keyword = v),
          ),
        ),
        if (_keyword.trim().isEmpty) ...[
          SizedBox(
            height: 52,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: allCategories.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final label = idx == 0 ? '全部' : allCategories[idx - 1];
                return ChoiceChip(
                  label: Text(label),
                  selected: _selectedCategory == label,
                  onSelected: (_) => setState(() => _selectedCategory = label),
                );
              },
            ),
          ),
          const Divider(height: 1),
        ],
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              final total = await ref
                  .read(hupuBoardDirectoryProvider.notifier)
                  .refresh();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  duration: const Duration(seconds: 1),
                  content: Text('已更新虎扑版块目录（共 $total 个版块）'),
                ),
              );
            },
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                if (visibleCategories.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Text(
                        '未匹配到版块，可点右上角 + 直接输入路径进入',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  for (final category in visibleCategories) ...[
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      sliver: SliverToBoxAdapter(
                        child: Text(
                          category,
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
                        itemCount: grouped[category]!.length,
                        itemBuilder: (context, index) {
                          final board = grouped[category]![index];
                          final boardNameKey = normalizeHupuBoardNameKey(board.name);
                          final isFav =
                              favSlugs.contains(
                                normalizeHupuBoardSlug(board.slug),
                              ) ||
                              (boardNameKey.isNotEmpty &&
                                  favNameKeys.contains(boardNameKey));
                          return _HupuBoardCard(
                            board: board,
                            isFavourite: isFav,
                            onToggleFavourite: () async {
                              final added = await ref
                                  .read(hupuFavouriteBoardsProvider.notifier)
                                  .toggle(board);
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  duration: const Duration(seconds: 1),
                                  content: Text(
                                    added
                                        ? '已收藏「${board.name}」到我的收藏'
                                        : '已从我的收藏移除「${board.name}」',
                                  ),
                                ),
                              );
                            },
                            onTap: (rect) =>
                                _openBoard(context, board, sourceRect: rect),
                          );
                        },
                      ),
                    ),
                  ],
                const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

final Map<String, ({IconData icon, Color tint})> _hupuBoardVisualCache = {};

/// 根据虎扑版块 slug / 名称 / 分类解析语义化彩色图标，对齐 NGA 版块图标网格观感。
({IconData icon, Color tint}) resolveHupuBoardVisual(HupuBoard board) {
  final cacheKey = '${board.slug}|${board.name}|${board.category}';
  final cached = _hupuBoardVisualCache[cacheKey];
  if (cached != null) return cached;
  final result = _resolveHupuBoardVisualUncached(board);
  if (_hupuBoardVisualCache.length < 512) {
    _hupuBoardVisualCache[cacheKey] = result;
  }
  return result;
}

({IconData icon, Color tint}) _resolveHupuBoardVisualUncached(HupuBoard board) {
  final slug = board.slug.toLowerCase();
  final name = board.name.toLowerCase();
  final cat = board.category.toLowerCase();
  bool has(List<String> keys) =>
      keys.any((k) => slug.contains(k) || name.contains(k));

  if (has(['all-gambia', 'bxj', '步行街', '热榜'])) {
    if (has(['nba', 'cba', '篮球'])) {
      return (icon: Icons.sports_basketball_rounded, tint: const Color(0xFFEF6C00));
    }
    if (has(['soccer', '足球'])) {
      return (icon: Icons.sports_soccer_rounded, tint: const Color(0xFF2E7D32));
    }
    return (icon: Icons.local_fire_department_rounded, tint: const Color(0xFFE53935));
  }
  if (has(['lol', 'dota', 'kog', 'pubg', '英雄联盟', '王者', '电竞', '绝地求生', '无畏契约', 'cs'])) {
    return (icon: Icons.sports_esports_rounded, tint: const Color(0xFF3949AB));
  }
  if (has(['game', '游戏', '主机', 'ps', 'switch', 'steam', '单机'])) {
    return (icon: Icons.videogame_asset_rounded, tint: const Color(0xFF7B1FA2));
  }
  if (has(['acg', '动漫', '二次元', '漫画'])) {
    return (icon: Icons.auto_awesome_rounded, tint: const Color(0xFFD81B60));
  }
  if (has(['手机', 'phone', 'iphone', 'android'])) {
    return (icon: Icons.smartphone_rounded, tint: const Color(0xFF0288D1));
  }
  if (has(['pc', '电脑', '硬件', '显卡', 'diy'])) {
    return (icon: Icons.computer_rounded, tint: const Color(0xFF1565C0));
  }
  if (has(['digital', '数码', '科技'])) {
    return (icon: Icons.devices_other_rounded, tint: const Color(0xFF00838F));
  }
  if (has(['自行车', '骑行', 'bike'])) {
    return (icon: Icons.pedal_bike_rounded, tint: const Color(0xFF558B2F));
  }
  if (has(['机车', '摩托', 'moto'])) {
    return (icon: Icons.two_wheeler_rounded, tint: const Color(0xFFD84315));
  }
  if (has(['cars', '汽车', '新能源', '车'])) {
    return (icon: Icons.directions_car_rounded, tint: const Color(0xFF00796B));
  }
  if (has(['ent', '影视', '电影', '剧', '综艺'])) {
    return (icon: Icons.movie_rounded, tint: const Color(0xFFF57C00));
  }
  if (has(['娱乐', '明星', '八卦'])) {
    return (icon: Icons.theaters_rounded, tint: const Color(0xFFC2185B));
  }
  if (has(['stock', '股票', '基金', '财经'])) {
    return (icon: Icons.candlestick_chart_rounded, tint: const Color(0xFFC62828));
  }
  if (has(['职场', '工作', '招聘', 'job'])) {
    return (icon: Icons.work_rounded, tint: const Color(0xFF455A64));
  }
  if (has(['history', '历史', '人文'])) {
    return (icon: Icons.account_balance_rounded, tint: const Color(0xFF6D4C41));
  }
  if (has(['love', '恋爱', '情感', '婚姻'])) {
    return (icon: Icons.favorite_rounded, tint: const Color(0xFFE91E63));
  }
  if (has(['gear', '装备', '球鞋', '潮流', '穿搭'])) {
    return (icon: Icons.checkroom_rounded, tint: const Color(0xFF5E35B1));
  }
  if (has(['selfie', '爆照', '摄影', '相机'])) {
    return (icon: Icons.photo_camera_rounded, tint: const Color(0xFFF9A825));
  }
  if (has(['4836', '家装', '房产', '家居'])) {
    return (icon: Icons.home_work_rounded, tint: const Color(0xFF00897B));
  }
  if (has(['f1', '赛车'])) {
    return (icon: Icons.sports_motorsports_rounded, tint: const Color(0xFFD32F2F));
  }
  if (has(['网球', '羽毛球', '乒乓'])) {
    return (icon: Icons.sports_tennis_rounded, tint: const Color(0xFF388E3C));
  }
  if (has(['健身', '跑步', '游泳'])) {
    return (icon: Icons.fitness_center_rounded, tint: const Color(0xFF0097A7));
  }
  if (cat.contains('篮球') ||
      has(['vote', 'nba', 'cba', '篮球', '湖人', '勇士', '火箭', '凯尔特人', '快船', '太阳', '掘金', '独行侠', '热火', '篮网', '公牛', '马刺'])) {
    return (icon: Icons.sports_basketball_rounded, tint: const Color(0xFFEF6C00));
  }
  if (cat.contains('足球') ||
      has(['topic', 'soccer', '足球', '英超', '西甲', '意甲', '德甲', '法甲', '中超', '欧冠', '曼城', '曼联', '阿森纳', '利物浦', '切尔西', '皇马', '巴萨', '拜仁', '国米', '米兰', '尤文', '蓉城', '三镇', '客家', '海牛', '西海岸'])) {
    return (icon: Icons.sports_soccer_rounded, tint: const Color(0xFF2E7D32));
  }

  const fallbackPalette = <Color>[
    Color(0xFF1E88E5),
    Color(0xFF00897B),
    Color(0xFF8E24AA),
    Color(0xFFF4511E),
    Color(0xFF3949AB),
    Color(0xFF039BE5),
  ];
  final hash = (board.slug.isNotEmpty ? board.slug : board.name).hashCode.abs();
  return (
    icon: Icons.forum_rounded,
    tint: fallbackPalette[hash % fallbackPalette.length],
  );
}

class _HupuBoardIconBox extends StatelessWidget {
  const _HupuBoardIconBox({required this.board});

  final HupuBoard board;

  Widget _buildSemanticBadge(BuildContext context) {
    final visual = resolveHupuBoardVisual(board);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = visual.tint.withValues(alpha: isDark ? 0.24 : 0.14);
    final borderColor = visual.tint.withValues(alpha: isDark ? 0.42 : 0.26);
    final iconColor = isDark
        ? Color.lerp(visual.tint, Colors.white, 0.28)!
        : visual.tint;

    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor, width: 1),
      ),
      alignment: Alignment.center,
      child: Icon(visual.icon, size: 19, color: iconColor),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = board.iconUrl?.trim() ?? '';
    if (url.isEmpty) return _buildSemanticBadge(context);
    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: url,
        width: 34,
        height: 34,
        fit: BoxFit.cover,
        memCacheWidth: 96,
        memCacheHeight: 96,
        placeholder: (_, _) => _buildSemanticBadge(context),
        errorWidget: (_, _, _) => _buildSemanticBadge(context),
      ),
    );
  }
}

class _HupuBoardCard extends StatelessWidget {
  const _HupuBoardCard({
    required this.board,
    required this.onTap,
    this.onLongPress,
    this.editing = false,
    this.onRemove,
    this.isFavourite,
    this.onToggleFavourite,
  });

  final HupuBoard board;
  final ValueChanged<Rect?> onTap;
  final VoidCallback? onLongPress;
  final bool editing;
  final VoidCallback? onRemove;
  final bool? isFavourite;
  final VoidCallback? onToggleFavourite;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // 与 NGA _ForumGridCard 保持一致：非编辑态直接返回 card 撑满网格单元格，
    // 编辑态使用 Positioned.fill 避免网格出现多余行间空白。
    final card = RepaintBoundary(
      child: PressScale(
        style: AppPress.card,
        enabled: !editing,
        child: Material(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: editing ? null : () => onTap(captureWidgetRect(context)),
            onLongPress: editing ? null : onLongPress,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              child: Row(
                children: [
                  _HupuBoardIconBox(board: board),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      board.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (editing)
                    Icon(
                      Icons.drag_handle,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    )
                  else if (onToggleFavourite != null && isFavourite != null)
                    Tooltip(
                      message: isFavourite! ? '取消收藏' : '收藏到我的收藏',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: onToggleFavourite,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            isFavourite!
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                            size: 19,
                            color: isFavourite!
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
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

/// 底部面板输入任意虎扑版块 slug（如 `bxj`、`digital`、`lol`）快速直达，可选一键收藏。
Future<void> showOpenCustomHupuBoardDialog(
  BuildContext context, {
  WidgetRef? ref,
}) async {
  final result =
      await showModalBottomSheet<({String slug, String name, bool fav})>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        sheetAnimationStyle: AppMotion.sheetAnimationStyle,
        backgroundColor: Theme.of(context).colorScheme.surface,
        builder: (_) => _AddHupuBoardSheet(hasRef: ref != null),
      );
  if (result == null || result.slug.isEmpty || !context.mounted) return;
  final displayName = result.name.isNotEmpty ? result.name : result.slug;
  if (result.fav && ref != null) {
    await ref
        .read(hupuFavouriteBoardsProvider.notifier)
        .addCustom(result.slug, name: displayName);
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(
    SpringOptionPageRoute<void>(
      builder: (_) => HupuBoardPage(slug: result.slug, title: displayName),
    ),
  );
}

class _AddHupuBoardSheet extends StatefulWidget {
  const _AddHupuBoardSheet({required this.hasRef});

  final bool hasRef;

  @override
  State<_AddHupuBoardSheet> createState() => _AddHupuBoardSheetState();
}

class _AddHupuBoardSheetState extends State<_AddHupuBoardSheet> {
  final TextEditingController _slugCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  bool _addToFav = true;

  @override
  void dispose() {
    _slugCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final s = _slugCtrl.text.trim();
    if (s.isEmpty) return;
    Navigator.of(context).pop((
      slug: s,
      name: _nameCtrl.text.trim(),
      fav: _addToFav,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '添加或打开虎扑版块',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _slugCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '版块路径标识',
              hintText: '例如 bxj、digital、lol、nba',
              prefixText: 'bbs.hupu.com/',
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
              labelText: '显示名称（可选）',
              hintText: '留空默认使用路径标识',
            ),
            onSubmitted: (_) => _submit(),
          ),
          if (widget.hasRef) ...[
            const SizedBox(height: 6),
            CheckboxListTile(
              value: _addToFav,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('同时收藏到我的收藏'),
              onChanged: (v) => setState(() => _addToFav = v ?? true),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _submit,
                child: const Text('进入'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
