import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/backup_coordinator.dart';
import '../../core/backup_service.dart';
import '../../core/webdav_service.dart';
import '../../providers/app_providers.dart';

/// 全量配置、版块、账号与本地数据备份/恢复页（参考 PiliPlus：支持 WebDAV 云端同步 + 本地文件 + 剪贴板）。
class BackupRestorePage extends ConsumerStatefulWidget {
  const BackupRestorePage({super.key});

  @override
  ConsumerState<BackupRestorePage> createState() => _BackupRestorePageState();
}

class _BackupRestorePageState extends ConsumerState<BackupRestorePage> {
  final TextEditingController _importCtrl = TextEditingController();
  final TextEditingController _webDavUrlCtrl = TextEditingController();
  final TextEditingController _webDavUserCtrl = TextEditingController();
  final TextEditingController _webDavPassCtrl = TextEditingController();
  final TextEditingController _webDavDirCtrl = TextEditingController();

  final WebDavService _webDavService = WebDavService();

  bool _busy = false;
  bool _webDavBusy = false;
  bool _obscurePassword = true;
  bool _includeAccounts = true;
  bool _includeOfflineTopics = false;
  BackupOverviewStats? _stats;

  static const MethodChannel _shareChannel = MethodChannel(
    'com.nga.material/share',
  );

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(appStorageProvider).prefs;
    final cfg = WebDavConfig.load(prefs);
    _webDavUrlCtrl.text = cfg.url;
    _webDavUserCtrl.text = cfg.username;
    _webDavPassCtrl.text = cfg.password;
    _webDavDirCtrl.text = cfg.remoteDir;
    _reloadStats();
  }

  @override
  void dispose() {
    _importCtrl.dispose();
    _webDavUrlCtrl.dispose();
    _webDavUserCtrl.dispose();
    _webDavPassCtrl.dispose();
    _webDavDirCtrl.dispose();
    super.dispose();
  }

  Future<void> _reloadStats() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final stats = await loadBackupOverviewStats(container);
    if (!mounted) return;
    setState(() => _stats = stats);
  }

  WebDavConfig _currentWebDavConfig() {
    return WebDavConfig(
      url: _webDavUrlCtrl.text.trim(),
      username: _webDavUserCtrl.text.trim(),
      password: _webDavPassCtrl.text,
      remoteDir: _webDavDirCtrl.text.trim().isEmpty
          ? 'NGA-Material'
          : _webDavDirCtrl.text.trim(),
    );
  }

  Future<void> _saveWebDavConfig(WebDavConfig cfg) async {
    final prefs = ref.read(appStorageProvider).prefs;
    await cfg.save(prefs);
  }

  Future<String> _buildBackupJson() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final payload = await collectFullBackupPayload(
      container,
      includeAccounts: _includeAccounts,
      includeOfflineTopics: _includeOfflineTopics,
    );
    return encodeBackup(payload);
  }

  String _timestamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}';
  }

  void _showSnack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _copyBackup() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final jsonStr = await _buildBackupJson();
      await Clipboard.setData(ClipboardData(text: jsonStr));
      _showSnack(
        _includeAccounts
            ? '已复制全量备份（含账号信息，请妥善保存）'
            : '已复制备份数据，可粘贴到备忘录保存',
      );
    } catch (e) {
      _showSnack('生成备份失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveBackupToFile() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final jsonStr = await _buildBackupJson();
      final fileName = 'nga_material_backup_${_timestamp(DateTime.now())}.json';
      final saved = await _shareChannel.invokeMethod<bool>('saveJsonFile', {
        'fileName': fileName,
        'content': jsonStr,
      });
      if (saved == true) {
        _showSnack('备份文件已保存：$fileName');
      }
    } on MissingPluginException {
      _showSnack('当前平台不支持系统文件保存，请改用分享或复制 JSON');
    } catch (e) {
      _showSnack('保存备份文件失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareBackupFile() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/nga_material_backup_${_timestamp(DateTime.now())}.json',
      );
      await file.writeAsString(await _buildBackupJson(), flush: true);
      await _shareChannel.invokeMethod('shareFile', {
        'path': file.path,
        'mimeType': 'application/json',
        'title': '分享 NGA Material 备份',
      });
    } catch (e) {
      _showSnack('导出分享失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickAndRestoreFile() async {
    if (_busy) return;
    try {
      final raw = await _shareChannel.invokeMethod<String>('pickJsonFile');
      if (raw == null || raw.trim().isEmpty) return;
      await _validateAndRestoreRaw(raw, clearTextField: false);
    } on MissingPluginException {
      _showSnack('当前平台不支持文件选择器，请改用剪贴板粘贴恢复');
    } catch (e) {
      _showSnack('读取备份文件失败: $e');
    }
  }

  Future<void> _testWebDav() async {
    if (_webDavBusy) return;
    final cfg = _currentWebDavConfig();
    setState(() => _webDavBusy = true);
    try {
      await _saveWebDavConfig(cfg);
      await _webDavService.testConnection(cfg);
      _showSnack('WebDAV 连接成功，配置已保存');
    } catch (e) {
      _showSnack('$e');
    } finally {
      if (mounted) setState(() => _webDavBusy = false);
    }
  }

  Future<void> _uploadWebDav() async {
    if (_webDavBusy) return;
    final cfg = _currentWebDavConfig();
    setState(() => _webDavBusy = true);
    try {
      await _saveWebDavConfig(cfg);
      final jsonStr = await _buildBackupJson();
      await _webDavService.uploadBackup(cfg, jsonStr);
      _showSnack('已上传全量备份到 WebDAV（${cfg.remoteDir}/${cfg.fileName}）');
    } catch (e) {
      _showSnack('$e');
    } finally {
      if (mounted) setState(() => _webDavBusy = false);
    }
  }

  Future<void> _restoreFromWebDav() async {
    if (_webDavBusy) return;
    final cfg = _currentWebDavConfig();
    setState(() => _webDavBusy = true);
    String raw;
    try {
      await _saveWebDavConfig(cfg);
      raw = await _webDavService.downloadBackup(cfg);
    } catch (e) {
      if (mounted) setState(() => _webDavBusy = false);
      _showSnack('$e');
      return;
    }
    if (mounted) setState(() => _webDavBusy = false);
    await _validateAndRestoreRaw(raw, clearTextField: false);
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

  Future<void> _validateAndRestoreRaw(
    String rawJson, {
    required bool clearTextField,
  }) async {
    if (_busy) return;
    AppBackupPayload payload;
    try {
      payload = decodeBackup(rawJson);
    } on FormatException catch (e) {
      _showSnack(e.message);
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
              Text('备份版本：v${payload.version}'),
              if (payload.exportedAt.isNotEmpty)
                Text('导出时间：${payload.exportedAt}'),
              const SizedBox(height: 8),
              Text('NGA 账号：${payload.ngaAccounts.length} 个'),
              Text(
                '虎扑账号：${payload.hupuAccount != null ? payload.hupuAccount!.username : '未包含'}',
              ),
              Text('NGA 收藏版块：${payload.favouriteForums.length} 个'),
              Text('虎扑收藏版块：${payload.hupuFavouriteBoards.length} 个'),
              Text('NGA 浏览历史：${payload.ngaHistory.length} 条'),
              Text('虎扑收藏帖子：${payload.hupuFavouriteTopics.length} 条'),
              Text('虎扑浏览历史：${payload.hupuHistory.length} 条'),
              Text('关注用户：${_countOf(settings['followedUsers'])} 人'),
              Text('用户备注：${_countOf(settings['userNotes'])} 条'),
              Text('黑名单用户：${_countOf(settings['blockUsers'])} 个'),
              Text('屏蔽词：${_countOf(settings['blockWords'])} 个'),
              Text('屏蔽主题：${_countOf(settings['blockedTopics'])} 条'),
              if (payload.offlineTopicsCount > 0)
                Text('离线整帖：${payload.offlineTopicsCount} 篇'),
              const SizedBox(height: 12),
              const Text('确认用此备份覆盖恢复本地配置吗？（备份中未包含的项会保留本地现状）'),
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
      final container = ProviderScope.containerOf(context, listen: false);
      await restoreFullBackupPayload(container, payload);
      if (clearTextField) {
        _importCtrl.clear();
      }
      await _reloadStats();
      _showSnack('全量配置已恢复完成');
    } catch (e) {
      _showSnack('恢复失败: $e');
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
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final forums = ref.watch(favouriteForumsProvider).value;
    final hupuBoards = ref.watch(hupuFavouriteBoardsProvider);
    final hupuFavTopics = ref.watch(hupuFavouriteTopicsProvider);
    final hupuHistory = ref.watch(hupuHistoryProvider);
    final hupuAccount = ref.watch(hupuAccountProvider);
    final stats = _stats;
    final scheme = Theme.of(context).colorScheme;

    final ngaAccountLabel = stats == null
        ? '读取中...'
        : stats.ngaAccounts.isEmpty
            ? '未登录'
            : '${stats.ngaAccounts.length} 个（当前：${stats.activeNgaUser?.nickname ?? stats.ngaAccounts.first.nickname}）';

    return Scaffold(
      appBar: AppBar(title: const Text('备份与恢复')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. 当前数据概览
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
                        '当前本地数据概览',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _overviewRow('NGA 账号', ngaAccountLabel),
                  _overviewRow(
                    '虎扑账号',
                    hupuAccount != null ? hupuAccount.username : '未登录',
                  ),
                  _overviewRow(
                    'NGA 收藏版块',
                    '${forums?.length ?? stats?.ngaForumsCount ?? 0} 个',
                  ),
                  _overviewRow('虎扑收藏版块', '${hupuBoards.length} 个'),
                  _overviewRow(
                    'NGA 浏览历史',
                    '${stats?.ngaHistoryCount ?? 0} 条',
                  ),
                  _overviewRow(
                    '虎扑收藏 / 历史',
                    '${hupuFavTopics.length} 收藏 · ${hupuHistory.length} 历史',
                  ),
                  _overviewRow(
                    '关注 / 备注',
                    '${settings.followedUsers.length} 人 · ${settings.userNotes.length} 条',
                  ),
                  _overviewRow(
                    '屏蔽规则',
                    '${settings.blockUsers.length} 用户 · ${settings.blockWords.length} 词 · ${settings.blockedTopics.length} 帖',
                  ),
                  _overviewRow(
                    '离线整帖',
                    '${stats?.totalOfflineTopics ?? 0} 篇',
                  ),
                  const Divider(height: 20),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _includeAccounts,
                    onChanged: (v) => setState(() => _includeAccounts = v),
                    title: const Text('包含账号登录信息（NGA + 虎扑）'),
                    subtitle: const Text('开启后换机免重新登录；备份文件含登录凭证请妥善保管'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _includeOfflineTopics,
                    onChanged: (v) => setState(() => _includeOfflineTopics = v),
                    title: const Text('包含离线保存的整帖'),
                    subtitle: const Text('体积可能较大，建议通过本地文件或 WebDAV 导出'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // 2. WebDAV 云端同步（对标 PiliPlus）
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.cloud_sync_outlined),
                      const SizedBox(width: 8),
                      Text(
                        'WebDAV 云端备份与恢复',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '支持坚果云、OpenList / Alist、绿联 NAS 等标准 WebDAV 服务。',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _webDavUrlCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'WebDAV 服务器地址',
                      hintText: '例如：https://dav.jianguoyun.com/dav',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _webDavUserCtrl,
                    decoration: const InputDecoration(
                      labelText: '用户名',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _webDavPassCtrl,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: '密码 / 应用专用密码',
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _webDavDirCtrl,
                    decoration: const InputDecoration(
                      labelText: '远端目录',
                      hintText: '默认 NGA-Material',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _webDavBusy ? null : _testWebDav,
                        icon: const Icon(Icons.link_outlined, size: 18),
                        label: const Text('测试连接'),
                      ),
                      FilledButton.icon(
                        onPressed: _webDavBusy ? null : _uploadWebDav,
                        icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                        label: const Text('上传备份'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _webDavBusy ? null : _restoreFromWebDav,
                        icon: const Icon(
                          Icons.cloud_download_outlined,
                          size: 18,
                        ),
                        label: const Text('云端恢复'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // 3. 本地文件导出与导入
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.folder_zip_outlined),
                      const SizedBox(width: 8),
                      Text(
                        '本地文件备份与恢复',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : _saveBackupToFile,
                    icon: const Icon(Icons.save_alt_outlined),
                    label: const Text('导出保存到本地文件 (.json)'),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : _pickAndRestoreFile,
                    icon: const Icon(Icons.file_open_outlined),
                    label: const Text('从本地备份文件导入恢复 (.json)'),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _shareBackupFile,
                          icon: const Icon(Icons.share_outlined, size: 18),
                          label: const Text('分享文件'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _copyBackup,
                          icon: const Icon(Icons.copy_outlined, size: 18),
                          label: const Text('复制 JSON'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // 4. 剪贴板粘贴恢复（兼容旧版操作）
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
                          '粘贴 JSON 恢复',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _pasteFromClipboard,
                        icon: const Icon(Icons.paste_outlined, size: 18),
                        label: const Text('粘贴'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _importCtrl,
                    minLines: 3,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      hintText: '将此前导出的备份 JSON 粘贴到此处...',
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _validateAndRestoreRaw(
                            _importCtrl.text,
                            clearTextField: true,
                          ),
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
