import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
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
                    MaterialPageRoute(
                      builder: (_) => const BlocklistSettingsPage(),
                    ),
                  ),
                ),
              ],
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
                MaterialPageRoute(builder: (_) => const AboutPage()),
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
    final ctrl = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('添加'),
          ),
        ],
      ),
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
        ],
      ),
    );
  }
}
