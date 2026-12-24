import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_logger.dart';
import '../../core/check_in.dart';
import '../../core/page_transitions.dart';
import '../../providers/app_providers.dart';
import '../widgets/import_cookies_dialog.dart';
import 'about_page.dart';
import 'backup_restore_page.dart';
import 'hupu/hupu_login_page.dart';
import 'login_page.dart';
import 'logs_page.dart';
import 'photo_preview_page.dart';
import 'settings_page.dart';
import 'user_profile_page.dart';

class MinePage extends ConsumerWidget {
  const MinePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accountAsync = ref.watch(accountProvider);
    final activeUser = accountAsync.value?.activeUser;
    final accounts = accountAsync.value?.accounts ?? const [];
    final avatarUrl = ref.watch(activeUserAvatarProvider).value;
    final hupuAccount = ref.watch(hupuAccountProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('我的'),
        actions: [
          IconButton(
            tooltip: '设置',
            onPressed: () => Navigator.of(context).push(
              SpringOptionPageRoute<void>(
                builder: (_) => const SettingsPage(),
              ),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  _MineAvatar(
                    avatarUrl: avatarUrl,
                    isLoggedIn: activeUser != null,
                    scheme: scheme,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activeUser?.nickname ?? '未登录（游客模式）',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          activeUser != null
                              ? 'UID: ${activeUser.uid}'
                              : '登录后可发帖、回帖、查看收藏与完整楼层',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  if (activeUser != null)
                    IconButton(
                      tooltip: '查看我的主页',
                      onPressed: () => Navigator.of(context).push(
                        SpringOptionPageRoute<void>(
                          builder: (_) => UserProfilePage(uid: activeUser.uid),
                        ),
                      ),
                      icon: const Icon(Icons.chevron_right),
                    ),
                ],
              ),
            ),
          ),
          if (activeUser != null) ...[
            const SizedBox(height: 10),
            _CheckInBanner(uid: activeUser.uid),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    SpringOptionPageRoute<bool>(
                      builder: (_) => const LoginPage(),
                    ),
                  ),
                  icon: const Icon(Icons.login),
                  label: Text(activeUser == null ? '网页登录 NGA' : '添加其他账号'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => showDialog<bool>(
                    context: context,
                    builder: (_) => ImportCookiesDialog(
                      onImportCookies: (c) =>
                          ref.read(accountProvider.notifier).saveCookies(c),
                    ),
                  ),
                  icon: const Icon(Icons.cookie_outlined),
                  label: const Text('导入 Cookies'),
                ),
              ),
            ],
          ),
          if (accounts.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text(
              '多账号切换 (${accounts.length})',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  for (final acc in accounts) ...[
                    ListTile(
                      leading: Icon(
                        acc.enabled
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color: acc.enabled ? scheme.primary : null,
                      ),
                      title: Text(acc.nickname),
                      subtitle: Text('UID: ${acc.uid}'),
                      trailing: IconButton(
                        tooltip: '移除账号',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => ref
                            .read(accountProvider.notifier)
                            .deleteAccount(acc),
                      ),
                      onTap: () => ref
                          .read(accountProvider.notifier)
                          .switchAccount(acc),
                    ),
                    if (acc != accounts.last) const Divider(height: 1),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 22),
          Text(
            '虎扑账号（独立隔离）',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: hupuAccount != null
                            ? scheme.errorContainer
                            : scheme.surfaceContainerHighest,
                        child: Text(
                          '虎',
                          style: TextStyle(
                            color: hupuAccount != null
                                ? scheme.onErrorContainer
                                : scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              hupuAccount != null
                                  ? hupuAccount.username
                                  : '未登录虎扑（免登录可浏览）',
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              hupuAccount != null
                                  ? '已绑定独立虎扑凭证（仅向 hupu.com 发送）'
                                  : '登录后可点亮、回帖（风控时自动降级网页版）',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      if (hupuAccount != null)
                        IconButton(
                          tooltip: '退出虎扑账号',
                          icon: const Icon(Icons.logout_outlined),
                          onPressed: () async {
                            await ref
                                .read(hupuAccountProvider.notifier)
                                .logout();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('已退出虎扑账号')),
                              );
                            }
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () => Navigator.of(context).push(
                            SpringOptionPageRoute<bool>(
                              builder: (_) => const HupuLoginPage(),
                            ),
                          ),
                          icon: const Icon(Icons.login, size: 18),
                          label: Text(
                            hupuAccount == null ? '网页登录虎扑' : '重新登录虎扑',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final ok = await showImportHupuCookiesDialog(
                              context,
                              ref,
                            );
                            if (ok == true && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('虎扑 Cookies 已导入')),
                              );
                            }
                          },
                          icon: const Icon(Icons.cookie_outlined, size: 18),
                          label: const Text('导入虎扑 Cookies'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('主题配色与阅读设置'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    SpringOptionPageRoute<void>(
                      builder: (_) => const SettingsPage(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.people_outline),
                  title: const Text('关注与用户备注'),
                  subtitle: Consumer(
                    builder: (_, ref, _) {
                      final (followedCount, noteCount) = ref.watch(
                        settingsProvider.select(
                          (s) => (s.followedUsers.length, s.userNotes.length),
                        ),
                      );
                      return Text(
                        '已关注 $followedCount 人 · 备注 $noteCount 人',
                      );
                    },
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    SpringOptionPageRoute<void>(
                      builder: (_) => const FollowedAndNotesPage(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.block_outlined),
                  title: const Text('黑名单屏蔽管理'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    SpringOptionPageRoute<void>(
                      builder: (_) => const BlocklistSettingsPage(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.backup_outlined),
                  title: const Text('配置备份与恢复'),
                  subtitle: const Text(
                    '导出或导入收藏版块、屏蔽规则、用户备注与阅读设置',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    SpringOptionPageRoute<void>(
                      builder: (_) => const BackupRestorePage(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.bug_report_outlined),
                  title: const Text('诊断日志'),
                  subtitle: ListenableBuilder(
                    listenable: AppLogger.instance,
                    builder: (_, _) => Text(
                      '当前内存保留 ${AppLogger.instance.length}/${AppLogger.instance.maxEntries} 条，可一键复制排查',
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    SpringOptionPageRoute<void>(
                      builder: (_) => const LogsPage(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('关于与检查更新'),
                  subtitle: const Text('查看版本信息并从 GitHub 检查更新'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    SpringOptionPageRoute<void>(
                      builder: (_) => const AboutPage(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class FollowedAndNotesPage extends ConsumerWidget {
  const FollowedAndNotesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('关注与用户备注'),
          bottom: TabBar(
            tabs: [
              Tab(text: '关注 (${settings.followedUsers.length})'),
              Tab(text: '备注 (${settings.userNotes.length})'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            settings.followedUsers.isEmpty
                ? const Center(child: Text('暂无关注用户，在帖子内点击头像即可关注'))
                : ListView(
                    children: [
                      for (final e in settings.followedUsers.entries)
                        ListTile(
                          leading: const Icon(Icons.person_outline),
                          title: Text(e.value),
                          subtitle: Text('UID: ${e.key}'),
                          trailing: IconButton(
                            tooltip: '取消关注',
                            icon: const Icon(Icons.person_remove_outlined),
                            onPressed: () =>
                                notifier.toggleFollowUser(e.key, e.value),
                          ),
                          onTap: () => Navigator.of(context).push(
                            SpringOptionPageRoute<void>(
                              builder: (_) =>
                                  UserProfilePage(uid: e.key, username: e.value),
                            ),
                          ),
                        ),
                    ],
                  ),
            settings.userNotes.isEmpty
                ? const Center(child: Text('暂无用户备注，在帖子内点击头像即可添加'))
                : ListView(
                    children: [
                      for (final e in settings.userNotes.entries)
                        ListTile(
                          leading: const Icon(Icons.sell_outlined),
                          title: Text(e.value),
                          subtitle: Text('UID: ${e.key}'),
                          trailing: IconButton(
                            tooltip: '删除备注',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => notifier.setUserNote(e.key, ''),
                          ),
                          onTap: () => Navigator.of(context).push(
                            SpringOptionPageRoute<void>(
                              builder: (_) => UserProfilePage(uid: e.key),
                            ),
                          ),
                        ),
                    ],
                  ),
          ],
        ),
      ),
    );
  }
}

/// 顶部签到状态条：今日已签显示勾选，否则可一键签到。
class _CheckInBanner extends ConsumerStatefulWidget {
  const _CheckInBanner({required this.uid});

  final String uid;

  @override
  ConsumerState<_CheckInBanner> createState() => _CheckInBannerState();
}

class _CheckInBannerState extends ConsumerState<_CheckInBanner> {
  bool _checking = false;

  Future<void> _checkInNow() async {
    if (_checking) return;
    setState(() => _checking = true);
    final today = formatCheckInDate(DateTime.now());
    try {
      final msg = await ref.read(userRepositoryProvider).checkIn();
      if (!mounted) return;
      if (isCheckInSuccessMessage(msg)) {
        await ref
            .read(settingsProvider.notifier)
            .markCheckInIfNeeded(widget.uid, today);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg.isNotEmpty ? msg : '签到完成')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('签到失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = formatCheckInDate(DateTime.now());
    final signed =
        ref.watch(settingsProvider.select((s) => s.lastCheckInByUid))[widget.uid] ==
            today;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: signed ? scheme.primaryContainer : null,
      child: ListTile(
        dense: true,
        leading: Icon(
          signed ? Icons.check_circle : Icons.event_available_outlined,
          color: signed ? scheme.onPrimaryContainer : scheme.primary,
        ),
        title: Text(
          signed ? '今日已签 ✓' : '每日签到',
          style: TextStyle(
            color: signed ? scheme.onPrimaryContainer : null,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          signed ? '明天再来领取奖励吧' : '签到领取每日奖励',
          style: TextStyle(
            fontSize: 12,
            color: signed
                ? scheme.onPrimaryContainer.withValues(alpha: 0.75)
                : scheme.onSurfaceVariant,
          ),
        ),
        trailing: signed
            ? null
            : (_checking
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : FilledButton.tonal(
                    onPressed: _checkInNow,
                    child: const Text('立即签到'),
                  )),
      ),
    );
  }
}

class _MineAvatar extends StatelessWidget {
  const _MineAvatar({
    required this.avatarUrl,
    required this.isLoggedIn,
    required this.scheme,
  });

  final String? avatarUrl;
  final bool isLoggedIn;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final canPreview = avatarUrl != null && avatarUrl!.startsWith('http');
    final avatar = CircleAvatar(
      radius: 28,
      backgroundColor: scheme.primaryContainer,
      backgroundImage: canPreview
          ? ResizeImage(CachedNetworkImageProvider(avatarUrl!), width: 120)
          : null,
      child: canPreview
          ? null
          : Icon(
              isLoggedIn ? Icons.person : Icons.person_outline,
              color: scheme.onPrimaryContainer,
              size: 30,
            ),
    );
    if (!canPreview) return avatar;
    return GestureDetector(
      onTap: () => Navigator.of(context).push(
        SpringOptionPageRoute<void>(
          builder: (_) => PhotoPreviewPage(imageUrl: avatarUrl!),
        ),
      ),
      child: avatar,
    );
  }
}
