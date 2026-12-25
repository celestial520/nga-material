import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/backup_service.dart';
import '../../providers/app_providers.dart';

/// 个人配置与收藏版块的一键导出 / 导入（换机迁移）。
class BackupRestorePage extends ConsumerStatefulWidget {
  const BackupRestorePage({super.key});

  @override
  ConsumerState<BackupRestorePage> createState() => _BackupRestorePageState();
}

class _BackupRestorePageState extends ConsumerState<BackupRestorePage> {
  final TextEditingController _importCtrl = TextEditingController();
  bool _busy = false;

  static const MethodChannel _shareChannel = MethodChannel(
    'com.nga.material/share',
  );

  @override
  void dispose() {
    _importCtrl.dispose();
    super.dispose();
  }

  String _buildBackupJson() {
    final settings = ref.read(settingsProvider.notifier).exportSettingsMap();
    final forums = ref.read(favouriteForumsProvider).value ?? const [];
    final hupuBoards = ref.read(hupuFavouriteBoardsProvider);
    final hupuFavTopics = ref.read(hupuFavouriteTopicsProvider);
    final hupuHistory = ref.read(hupuHistoryProvider);
    return encodeBackup(
      AppBackupPayload(
        version: AppBackupPayload.currentVersion,
        exportedAt: DateTime.now().toUtc().toIso8601String(),
        settings: settings,
        favouriteForums: forums,
        hupuFavouriteBoards: hupuBoards,
        hupuFavouriteTopics: hupuFavTopics,
        hupuHistory: hupuHistory,
      ),
    );
  }

  String _timestamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}';
  }

  Future<void> _copyBackup() async {
    final jsonStr = _buildBackupJson();
    await Clipboard.setData(ClipboardData(text: jsonStr));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制备份数据，可粘贴到备忘录保存')),
    );
  }

  Future<void> _shareBackupFile() async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/nga_material_backup_${_timestamp(DateTime.now())}.json',
      );
      await file.writeAsString(_buildBackupJson(), flush: true);
      await _shareChannel.invokeMethod('shareFile', {
        'path': file.path,
        'mimeType': 'application/json',
        'title': '分享 NGA Material 配置备份',
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('导出分享失败: $e')));
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null && text.isNotEmpty) {
      setState(() => _importCtrl.text = text);
    }
  }

  int _countOf(Object? value) {
    if (value is List) return value.length;
    if (value is Map) return value.length;
    return 0;
  }

  Future<void> _validateAndRestore() async {
    if (_busy) return;
    AppBackupPayload payload;
    try {
      payload = decodeBackup(_importCtrl.text);
    } on FormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }

    final settings = payload.settings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认恢复备份'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('导出时间：${payload.exportedAt}'),
              const SizedBox(height: 6),
              Text('NGA 收藏版块：${payload.favouriteForums.length} 个'),
              Text('虎扑收藏版块：${payload.hupuFavouriteBoards.length} 个'),
              Text('虎扑收藏帖子：${payload.hupuFavouriteTopics.length} 条'),
              Text('虎扑浏览历史：${payload.hupuHistory.length} 条'),
              Text('关注用户：${_countOf(settings['followedUsers'])} 人'),
              Text('用户备注：${_countOf(settings['userNotes'])} 条'),
              Text('黑名单用户：${_countOf(settings['blockUsers'])} 个'),
              Text('屏蔽词：${_countOf(settings['blockWords'])} 个'),
              Text('屏蔽主题：${_countOf(settings['blockedTopics'])} 条'),
              const SizedBox(height: 12),
              const Text('确认用此备份覆盖当前本地配置吗？'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认恢复'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref
          .read(settingsProvider.notifier)
          .importSettingsMap(payload.settings);
      if (payload.favouriteForums.isNotEmpty) {
        await ref
            .read(favouriteForumsProvider.notifier)
            .reorder(payload.favouriteForums);
      }
      if (payload.hupuFavouriteBoards.isNotEmpty) {
        await ref
            .read(hupuFavouriteBoardsProvider.notifier)
            .reorder(payload.hupuFavouriteBoards);
      }
      if (payload.hupuFavouriteTopics.isNotEmpty) {
        await ref
            .read(hupuFavouriteTopicsProvider.notifier)
            .replaceAll(payload.hupuFavouriteTopics);
      }
      if (payload.hupuHistory.isNotEmpty) {
        await ref
            .read(hupuHistoryProvider.notifier)
            .replaceAll(payload.hupuHistory);
      }
      _importCtrl.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('配置已恢复完成')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('恢复失败: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _overviewRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
          Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final forums = ref.watch(favouriteForumsProvider).value ?? const [];

    return Scaffold(
      appBar: AppBar(title: const Text('配置备份与恢复')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.insights_outlined),
                      const SizedBox(width: 8),
                      Text(
                        '当前数据概览',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _overviewRow('收藏版块', '${forums.length} 个'),
                  _overviewRow('关注用户', '${settings.followedUsers.length} 人'),
                  _overviewRow('用户备注', '${settings.userNotes.length} 条'),
                  _overviewRow(
                    '黑名单用户',
                    '${settings.blockUsers.length} 个',
                  ),
                  _overviewRow('屏蔽词', '${settings.blockWords.length} 个'),
                  _overviewRow('屏蔽主题', '${settings.blockedTopics.length} 条'),
                  const SizedBox(height: 10),
                  Text(
                    '备份仅包含个性化配置与本地数据，不含账号 Cookie 与密码，可放心保存。',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.ios_share_outlined),
                      const SizedBox(width: 8),
                      Text(
                        '导出备份',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _copyBackup,
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('复制备份 JSON'),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: _shareBackupFile,
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('导出并分享备份文件'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.restore_outlined),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '从备份恢复',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _pasteFromClipboard,
                        icon: const Icon(Icons.paste_outlined, size: 18),
                        label: const Text('从剪贴板粘贴'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _importCtrl,
                    minLines: 4,
                    maxLines: 8,
                    decoration: const InputDecoration(
                      hintText: '将此前导出的备份 JSON 粘贴到此处...',
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _busy ? null : _validateAndRestore,
                    child: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('校验并恢复配置'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
