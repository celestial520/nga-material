import 'dart:async';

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
  static const Duration defaultAccountTasksDelay = Duration(milliseconds: 1200);
  static const Duration defaultUpdateCheckDelay = Duration(milliseconds: 2800);

  const HomeShell({
    super.key,
    this.accountTasksDelay = defaultAccountTasksDelay,
    this.updateCheckDelay = defaultUpdateCheckDelay,
    this.tabBuilder,
  });

  final Duration accountTasksDelay;
  final Duration updateCheckDelay;
  @visibleForTesting
  final Widget Function(int index)? tabBuilder;

  @visibleForTesting
  static void resetStartupTasksForTest() =>
      _HomeShellState._startupTasksDone = false;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with SingleTickerProviderStateMixin {
  int _selectedIndex = 0;

  /// 冷启动任务全局只跑一次（避免热重载 / 重建重复弹更新框）。
  static bool _startupTasksDone = false;

  late final AnimationController _tabAnimCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1.0,
  );

  final List<Widget?> _mountedPages = List<Widget?>.filled(4, null);
  Timer? _accountTasksTimer;
  Timer? _updateCheckTimer;

  Widget _buildTabPage(int index) {
    final custom = widget.tabBuilder;
    if (custom != null) {
      return RepaintBoundary(child: custom(index));
    }
    final Widget page = switch (index) {
      0 => const ForumsPage(),
      1 => const FavouritesHistoryPage(),
      2 => const SearchPage(),
      _ => const MinePage(),
    };
    return RepaintBoundary(child: page);
  }

  @override
  void initState() {
    super.initState();
    _mountedPages[0] = _buildTabPage(0);
    if (!_startupTasksDone) {
      _startupTasksDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scheduleStartupTasks();
      });
    }
  }

  @override
  void dispose() {
    _accountTasksTimer?.cancel();
    _updateCheckTimer?.cancel();
    _tabAnimCtrl.dispose();
    super.dispose();
  }

  void _selectTab(int index) {
    if (index == _selectedIndex) return;
    setState(() {
      _selectedIndex = index;
      _mountedPages[index] ??= _buildTabPage(index);
    });
    _tabAnimCtrl.forward(from: 0.0);
  }

  void _scheduleStartupTasks() {
    _accountTasksTimer = Timer(widget.accountTasksDelay, () {
      if (!mounted) return;
      _runAccountStartupTasks();
    });
    if (ref.read(settingsProvider).autoCheckUpdate) {
      _updateCheckTimer = Timer(widget.updateCheckDelay, () {
        if (!mounted) return;
        _silentCheckUpdate();
      });
    }
  }

  Future<void> _runAccountStartupTasks() async {
    final autoCheckIn = ref.read(settingsProvider).autoCheckIn;
    CacheUser? user;
    try {
      final account = await ref.read(accountProvider.future);
      user = account.activeUser;
    } catch (_) {
      user = ref.read(accountProvider).value?.activeUser;
    }
    if (!mounted || user == null) return;
    await _refreshUnread();
    if (!mounted) return;
    if (autoCheckIn) {
      await _autoCheckIn(user.uid);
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
              onDestinationSelected: _selectTab,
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
            child: AnimatedBuilder(
              animation: _tabAnimCtrl,
              child: IndexedStack(
                index: _selectedIndex,
                children: [
                  for (final page in _mountedPages)
                    page ?? const SizedBox.shrink(),
                ],
              ),
              builder: (context, child) {
                final scale = _tabAnimCtrl.value == 1.0
                    ? 1.0
                    : 0.988 +
                        0.012 * Curves.fastOutSlowIn.transform(_tabAnimCtrl.value);
                return Transform.scale(
                  scale: scale,
                  alignment: Alignment.center,
                  child: child,
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: useRail
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: _selectTab,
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
