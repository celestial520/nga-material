import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_icon_service.dart';
import '../../core/page_transitions.dart';
import '../../core/theme.dart';
import '../../core/thread_read_mode.dart';
import '../../data/models/base_url_config.dart';
import '../../data/models/block.dart';
import '../../providers/app_providers.dart';
import 'about_page.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _SectionTitle('外观与 Material 3 主题'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.brightness_6_outlined),
                  title: const Text('明暗模式'),
                  trailing: DropdownButton<ThemeMode>(
                    value: settings.themeMode,
                    underline: const SizedBox.shrink(),
                    onChanged: (m) {
                      if (m != null) notifier.setThemeMode(m);
                    },
                    items: const [
                      DropdownMenuItem(
                        value: ThemeMode.system,
                        child: Text('跟随系统'),
                      ),
                      DropdownMenuItem(
                        value: ThemeMode.light,
                        child: Text('浅色模式'),
                      ),
                      DropdownMenuItem(
                        value: ThemeMode.dark,
                        child: Text('深色模式'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('配色风格'),
                  trailing: DropdownButton<AppColorPreset>(
                    value: settings.colorPreset,
                    underline: const SizedBox.shrink(),
                    onChanged: (p) {
                      if (p != null) notifier.setColorPreset(p);
                    },
                    items: [
                      for (final p in AppColorPreset.values)
                        DropdownMenuItem(value: p, child: Text(p.label)),
                    ],
                  ),
                ),
                const Divider(height: 1),
                _AppIconSelector(
                  current: settings.appIconStyle,
                  onSelect: (style) async {
                    final ok = await notifier.setAppIconStyle(style);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? '已切换为「${style.title}」，桌面图标约数秒内刷新'
                                : '切换桌面图标失败，请稍后重试',
                          ),
                        ),
                      );
                  },
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('帖子列表字号缩放：${(settings.listFontScale * 100).round()}%'),
                      Slider(
                        min: 0.85,
                        max: 1.45,
                        divisions: 12,
                        value: settings.listFontScale,
                        onChanged: notifier.setListFontScale,
                      ),
                      Text('帖子正文字号缩放：${(settings.fontScale * 100).round()}%'),
                      Slider(
                        min: 0.85,
                        max: 1.45,
                        divisions: 12,
                        value: settings.fontScale,
                        onChanged: notifier.setFontScale,
                      ),
                      Text('正文行高：${settings.lineHeight.toStringAsFixed(2)}'),
                      Slider(
                        min: 1.2,
                        max: 1.9,
                        divisions: 7,
                        value: settings.lineHeight,
                        onChanged: notifier.setLineHeight,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const _SectionTitle('阅读设置'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.account_tree_outlined),
                  title: const Text('默认帖子阅读样式'),
                  subtitle: Text(
                    settings.threadReadMode == ThreadReadMode.tree
                        ? '递进树：楼中楼按回复关系分层展示'
                        : '常规列表：楼层按时间顺序平铺',
                  ),
                  trailing: DropdownButton<ThreadReadMode>(
                    value: settings.threadReadMode,
                    underline: const SizedBox.shrink(),
                    onChanged: (m) {
                      if (m != null) notifier.setThreadReadMode(m);
                    },
                    items: [
                      for (final mode in ThreadReadMode.values)
                        DropdownMenuItem(value: mode, child: Text(mode.label)),
                    ],
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.location_on_outlined),
                  title: const Text('楼层显示 IP 属地'),
                  subtitle: const Text(
                    '有属地数据时在楼层直接展示；关闭后可在用户主页查看',
                  ),
                  value: settings.showFloorIpLocation,
                  onChanged: (value) => notifier.setShowFloorIpLocation(value),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const _SectionTitle('网络与接口'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('NGA 站点域名'),
                  trailing: DropdownButton<BaseUrlPreset>(
                    value: settings.baseUrlPreset,
                    underline: const SizedBox.shrink(),
                    onChanged: (b) {
                      if (b != null) notifier.setBaseUrlPreset(b);
                    },
                    items: [
                      for (final b in BaseUrlPreset.all)
                        DropdownMenuItem(value: b, child: Text(b.name)),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.devices_outlined),
                  title: const Text('请求 User-Agent'),
                  trailing: DropdownButton<UserAgentPreset>(
                    value: settings.userAgentPreset,
                    underline: const SizedBox.shrink(),
                    onChanged: (u) {
                      if (u != null) notifier.setUserAgentPreset(u);
                    },
                    items: [
                      for (final u in UserAgentPreset.all)
                        DropdownMenuItem(value: u, child: Text(u.name)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const _SectionTitle('屏蔽黑名单'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.block_outlined),
                  title: const Text('屏蔽用户与关键词'),
                  subtitle: Text(
                    '已屏蔽 ${settings.blockUsers.length} 位用户，${settings.blockWords.length} 个关键词',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    SpringOptionPageRoute<void>(
                      builder: (_) => const BlocklistSettingsPage(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const _SectionTitle('自动化'),
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.event_available_outlined),
              title: const Text('每日自动签到'),
              subtitle: const Text('登录后每天首次打开自动签到一次'),
              value: settings.autoCheckIn,
              onChanged: (value) => notifier.setAutoCheckIn(value),
            ),
          ),
          const SizedBox(height: 18),
          const _SectionTitle('关于'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('关于与检查更新'),
              subtitle: const Text(
                '查看当前版本、更新日志、GitHub 开源仓库并在线检查新版本',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                SpringOptionPageRoute<void>(
                  builder: (_) => const AboutPage(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

class BlocklistSettingsPage extends ConsumerWidget {
  const BlocklistSettingsPage({super.key});

  Future<void> _addItem(
    BuildContext context,
    String title,
    Future<void> Function(String value) onAdd,
  ) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _BlockItemInputDialog(title: title),
    );
    if (value != null && value.isNotEmpty) {
      await onAdd(value);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final activeUser = ref.watch(accountProvider).value?.activeUser;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final activeTopics = settings.blockedTopics
        .where((rule) => rule.isActiveAt(nowMs))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('黑名单管理'),
        actions: [
          if (activeUser != null)
            IconButton(
              tooltip: '从账号拉取云端黑名单',
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  final remote =
                      await ref.read(userRepositoryProvider).getBlockInfo();
                  await notifier.replaceBlockLists(
                    users: remote.blockUserList,
                    words: remote.blockWordList,
                  );
                  messenger.showSnackBar(
                    const SnackBar(content: Text('已同步云端黑名单')),
                  );
                } catch (e) {
                  messenger.showSnackBar(
                    SnackBar(content: Text('同步失败: $e')),
                  );
                }
              },
              icon: const Icon(Icons.cloud_download_outlined),
            ),
          if (activeUser != null)
            IconButton(
              tooltip: '上传到云端黑名单',
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  await ref.read(userRepositoryProvider).setBlockInfo(
                        BlockInfoData(settings.blockUsers, settings.blockWords),
                      );
                  messenger.showSnackBar(
                    const SnackBar(content: Text('已上传到云端黑名单')),
                  );
                } catch (e) {
                  messenger.showSnackBar(
                    SnackBar(content: Text('上传失败: $e')),
                  );
                }
              },
              icon: const Icon(Icons.cloud_upload_outlined),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Text('屏蔽用户', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: () =>
                    _addItem(context, '输入用户名或 UID', notifier.addBlockUser),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('添加'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final u in settings.blockUsers)
                InputChip(
                  label: Text(u),
                  onDeleted: () => notifier.removeBlockUser(u),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Text('屏蔽关键词', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: () =>
                    _addItem(context, '输入关键词', notifier.addBlockWord),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('添加'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final w in settings.blockWords)
                InputChip(
                  label: Text(w),
                  onDeleted: () => notifier.removeBlockWord(w),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Text('已屏蔽主题', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              Text(
                '${activeTopics.length} 条',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (activeTopics.isEmpty)
            Text(
              '暂无屏蔽主题，长按版块内的帖子可设置折叠或隐藏',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            )
          else
            for (final rule in activeTopics)
              Card(
                elevation: 0,
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(
                    rule.subject,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${rule.mode.label} · ${formatBlockRemaining(rule)}',
                  ),
                  trailing: IconButton(
                    tooltip: '解除屏蔽',
                    onPressed: () => notifier.removeBlockedTopic(
                      rule.tid,
                      source: rule.source,
                    ),
                    icon: const Icon(Icons.delete_outline, size: 20),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _AppIconSelector extends StatelessWidget {
  const _AppIconSelector({
    required this.current,
    required this.onSelect,
  });

  final AppIconStyle current;
  final Future<void> Function(AppIconStyle style) onSelect;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.apps_rounded, size: 22, color: cs.onSurfaceVariant),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('桌面图标样式', style: tt.bodyLarge),
                    Text(
                      '默认 N02 · 点击下方图标切换（桌面约数秒后刷新）',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (var rowStart = 0; rowStart < AppIconStyle.values.length; rowStart += 2) ...[
            if (rowStart > 0) const SizedBox(height: 10),
            Row(
              children: [
                for (var col = 0; col < 2; col++) ...[
                  if (col > 0) const SizedBox(width: 10),
                  if (rowStart + col < AppIconStyle.values.length)
                    Expanded(
                      child: _AppIconOptionCard(
                        style: AppIconStyle.values[rowStart + col],
                        selected: current == AppIconStyle.values[rowStart + col],
                        onTap: () => onSelect(AppIconStyle.values[rowStart + col]),
                      ),
                    )
                  else
                    const Spacer(),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AppIconOptionCard extends StatelessWidget {
  const _AppIconOptionCard({
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final AppIconStyle style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('app_icon_option_${style.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: selected
                ? cs.primaryContainer.withValues(alpha: 0.45)
                : cs.surfaceContainerLow,
            border: Border.all(
              color: selected
                  ? cs.primary
                  : cs.outlineVariant.withValues(alpha: 0.55),
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Image.asset(
                    style.assetPath,
                    width: 54,
                    height: 54,
                    fit: BoxFit.contain,
                  ),
                  if (selected)
                    Positioned(
                      right: -4,
                      top: -4,
                      child: Container(
                        decoration: BoxDecoration(
                          color: cs.surface,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check_circle_rounded,
                          size: 18,
                          color: cs.primary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                style.title,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: tt.labelMedium?.copyWith(
                  height: 1.2,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? cs.primary : cs.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                style.subtitle,
                maxLines: 1,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: tt.labelSmall?.copyWith(
                  fontSize: 10,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 黑名单输入对话框：控制器随对话框生命周期释放。
class _BlockItemInputDialog extends StatefulWidget {
  const _BlockItemInputDialog({required this.title});

  final String title;

  @override
  State<_BlockItemInputDialog> createState() => _BlockItemInputDialogState();
}

class _BlockItemInputDialogState extends State<_BlockItemInputDialog> {
  final _ctrl = TextEditingController();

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
          child: const Text('添加'),
        ),
      ],
    );
  }
}
