import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/check_in.dart';
import '../../core/layout.dart';
import '../../data/models/user.dart';
import '../../data/repositories/update_repository.dart';
import '../../providers/app_providers.dart';
import 'about_page.dart';
import 'favourites_history_page.dart';
import 'forums_page.dart';
import 'mine_page.dart';
import 'search_page.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _selectedIndex = 0;

  /// 冷启动任务全局只跑一次（避免热重载 / 重建重复弹更新框）。
  static bool _startupTasksDone = false;

  static const _pages = [
    ForumsPage(),
    FavouritesHistoryPage(),
    SearchPage(),
    MinePage(),
  ];

  @override
  void initState() {
    super.initState();
    if (!_startupTasksDone) {
      _startupTasksDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _runStartupTasks();
      });
    }
  }

  Future<void> _runStartupTasks() async {
    // 读取时先记录当前值，后续异步不得再用 context（可能已 dispose）。
    final settings = ref.read(settingsProvider);
    if (settings.autoCheckUpdate) {
      _silentCheckUpdate();
    }
    CacheUser? user;
    try {
      final account = await ref.read(accountProvider.future);
      user = account.activeUser;
    } catch (_) {
      user = ref.read(accountProvider).value?.activeUser;
    }
    if (!mounted) return;
    if (user != null) {
      _refreshUnread();
      if (settings.autoCheckIn) {
        _autoCheckIn(user.uid);
      }
    }
  }

  Future<void> _refreshUnread() async {
    try {
      final data = await ref
          .read(messageRepositoryProvider)
          .getNotifications();
      if (!mounted) return;
      ref.read(notificationUnreadProvider.notifier).set(data.unread);
    } catch (_) {
      // 静默失败，角标保持原值。
    }
  }

  Future<void> _autoCheckIn(String uid) async {
    final today = formatCheckInDate(DateTime.now());
    if (!shouldCheckIn(ref.read(settingsProvider).lastCheckInByUid, uid, today)) {
      return;
    }
    try {
      final msg = await ref.read(userRepositoryProvider).checkIn();
      if (!mounted) return;
      if (isCheckInSuccessMessage(msg)) {
        await ref
            .read(settingsProvider.notifier)
            .markCheckInIfNeeded(uid, today);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('每日签到成功${msg.isNotEmpty ? '：$msg' : ''}')),
        );
      }
    } catch (_) {
      // 静默失败，明天再试。
    }
  }

  Future<void> _silentCheckUpdate() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      final result = await UpdateRepository().checkForUpdate(info.version);
      if (!mounted || !result.hasUpdate) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => InAppUpdateDialog(
          currentVersion: result.currentVersion,
          release: result.latestRelease,
        ),
      );
    } catch (_) {
      // 网络异常或检查失败：完全静默。
    }
  }

  /// 为每个主 Tab 页面包裹柔和的淡入 + 微缩过渡。
  ///
  /// 保留 [IndexedStack] 以维持各页滚动位置与状态；非当前页忽略指针事件。
  Widget _animatedPage(Widget page, int i) {
    final active = _selectedIndex == i;
    return IgnorePointer(
      ignoring: !active,
      child: AnimatedOpacity(
        opacity: active ? 1.0 : 0.92,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: AnimatedScale(
          scale: active ? 1.0 : 0.985,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: page,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sizeClass = WindowSizeClass.of(context);
    final useRail = sizeClass.isMediumOrLarger;

    return Scaffold(
      body: Row(
        children: [
          if (useRail) ...[
            NavigationRail(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (i) => setState(() => _selectedIndex = i),
              labelType: NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: CircleAvatar(
                  backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                  child: Icon(
                    Icons.forum,
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              destinations: const [
                NavigationRailDestination(
                  icon: Icon(Icons.dashboard_outlined),
                  selectedIcon: Icon(Icons.dashboard),
                  label: Text('版块'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.bookmarks_outlined),
                  selectedIcon: Icon(Icons.bookmarks),
                  label: Text('收藏'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.search_outlined),
                  selectedIcon: Icon(Icons.search),
                  label: Text('搜索'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.person_outline),
                  selectedIcon: Icon(Icons.person),
                  label: Text('我的'),
                ),
              ],
            ),
            const VerticalDivider(width: 1, thickness: 1),
          ],
          Expanded(
            child: IndexedStack(
              index: _selectedIndex,
              children: [
                for (var i = 0; i < _pages.length; i++)
                  _animatedPage(_pages[i], i),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: useRail
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (i) => setState(() => _selectedIndex = i),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.dashboard_outlined),
                  selectedIcon: Icon(Icons.dashboard),
                  label: '版块',
                ),
                NavigationDestination(
                  icon: Icon(Icons.bookmarks_outlined),
                  selectedIcon: Icon(Icons.bookmarks),
                  label: '收藏',
                ),
                NavigationDestination(
                  icon: Icon(Icons.search_outlined),
                  selectedIcon: Icon(Icons.search),
                  label: '搜索',
                ),
                NavigationDestination(
                  icon: Icon(Icons.person_outline),
                  selectedIcon: Icon(Icons.person),
                  label: '我的',
                ),
              ],
            ),
    );
  }
}
