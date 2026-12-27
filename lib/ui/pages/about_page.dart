import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../data/repositories/update_repository.dart';
import '../../providers/app_providers.dart';

class AboutPage extends ConsumerStatefulWidget {
  const AboutPage({super.key});

  @override
  ConsumerState<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends ConsumerState<AboutPage> {
  String _version = '1.0.0';
  String _buildNumber = '1';
  bool _checking = false;
  UpdateCheckResult? _lastCheck;
  String? _checkError;

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
  }

  Future<void> _loadPackageInfo() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _version = info.version;
        _buildNumber = info.buildNumber;
      });
    } catch (_) {}
  }

  Future<void> _checkForUpdates() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _checkError = null;
    });
    try {
      final res = await UpdateRepository().checkForUpdate(_version);
      if (!mounted) return;
      setState(() {
        _lastCheck = res;
        _checking = false;
      });
      if (res.hasUpdate) {
        _showUpdateDialog(res.latestRelease);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('当前已是最新版本 (v$_version)')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _checkError = '检查更新失败：$e';
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('检查更新失败：$e')));
    }
  }

  void _showUpdateDialog(AppReleaseInfo release) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => InAppUpdateDialog(
        currentVersion: _version,
        release: release,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('关于与检查更新')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.asset(
                      ref
                          .watch(settingsProvider.select((s) => s.appIconStyle))
                          .assetPath,
                      width: 72,
                      height: 72,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'NGA Material',
                    style: textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '当前版本 v$_version (Build $_buildNumber)',
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: _checking ? null : _checkForUpdates,
                    icon: _checking
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.system_update_outlined),
                    label: Text(_checking ? '正在检查更新...' : '检查更新'),
                  ),
                  if (_lastCheck != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _lastCheck!.hasUpdate
                          ? '发现新版本：${_lastCheck!.latestRelease.tagName}'
                          : '已是最新版本（最新 Release：${_lastCheck!.latestRelease.tagName}）',
                      style: textTheme.bodySmall?.copyWith(
                        color: _lastCheck!.hasUpdate
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (_checkError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _checkError!,
                      style: textTheme.bodySmall?.copyWith(color: scheme.error),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.system_update_alt_outlined),
                  title: const Text('启动时自动检查更新'),
                  subtitle: const Text('每次打开应用自动检测 GitHub 是否有新版本'),
                  value: ref.watch(
                    settingsProvider.select((s) => s.autoCheckUpdate),
                  ),
                  onChanged: (value) =>
                      ref.read(settingsProvider.notifier).setAutoCheckUpdate(value),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.route_outlined,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('更新下载线路', style: textTheme.bodyLarge),
                                const SizedBox(height: 2),
                                Text(
                                  '直连慢时可切换国内镜像加速',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      InputDecorator(
                        decoration: const InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<DownloadMirror>(
                            value: ref.watch(
                              settingsProvider.select((s) => s.downloadMirror),
                            ),
                            isExpanded: true,
                            isDense: true,
                            onChanged: (mirror) {
                              if (mirror != null) {
                                ref
                                    .read(settingsProvider.notifier)
                                    .setDownloadMirror(mirror);
                              }
                            },
                            items: [
                              for (final m in DownloadMirror.values)
                                DropdownMenuItem(
                                  value: m,
                                  child: Text(
                                    m.label,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.code_outlined),
                  title: const Text('GitHub 开源仓库'),
                  subtitle: const Text(kGithubRepoUrl),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: () => launchUrl(
                    Uri.parse(kGithubRepoUrl),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.new_releases_outlined),
                  title: const Text('查看历史版本与更新日志'),
                  subtitle: const Text('$kGithubRepoUrl/releases'),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: () => launchUrl(
                    Uri.parse('$kGithubRepoUrl/releases'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.verified_user_outlined),
                  title: Text('固定签名与应用内更新'),
                  subtitle: Text(
                    '支持在应用内直接下载新版 APK 并调起系统覆盖安装，无需卸载即可保留登录与设置',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.favorite_outline),
                  title: const Text('开源致谢'),
                  subtitle: const Text(
                    '基于 Flutter + Material Design 3 构建；NGA 协议与 UBB 解析参考 loshine/flutter-nga',
                  ),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: () => launchUrl(
                    Uri.parse('https://github.com/loshine/flutter-nga'),
                    mode: LaunchMode.externalApplication,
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

enum _UpdatePhase { ready, downloading, permissionNeeded, readyToInstall, failed }

/// Update prompt dialog with remembered mirror selection and in-app APK downloader.
class InAppUpdateDialog extends ConsumerStatefulWidget {
  const InAppUpdateDialog({
    super.key,
    required this.currentVersion,
    required this.release,
  });

  final String currentVersion;
  final AppReleaseInfo release;

  @override
  ConsumerState<InAppUpdateDialog> createState() => _InAppUpdateDialogState();
}

class _InAppUpdateDialogState extends ConsumerState<InAppUpdateDialog> {
  final _repo = UpdateRepository();
  late DownloadMirror _mirror;
  _UpdatePhase _phase = _UpdatePhase.ready;
  CancelToken? _cancelToken;
  int _received = 0;
  int _total = 0;
  String? _downloadedPath;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _mirror = ref.read(settingsProvider).downloadMirror;
    _total = widget.release.apkSize ?? 0;
  }

  @override
  void dispose() {
    _cancelToken?.cancel('dialog closed');
    super.dispose();
  }

  Future<void> _startDownload() async {
    final apkUrl = widget.release.apkDownloadUrl;
    if (apkUrl == null || apkUrl.isEmpty) {
      await launchUrl(
        Uri.parse(widget.release.htmlUrl),
        mode: LaunchMode.externalApplication,
      );
      return;
    }

    _cancelToken?.cancel();
    final token = CancelToken();
    setState(() {
      _cancelToken = token;
      _phase = _UpdatePhase.downloading;
      _received = 0;
      _total = widget.release.apkSize ?? 0;
      _errorMsg = null;
    });

    try {
      final path = await _repo.downloadApk(
        rawUrl: apkUrl,
        versionTag: widget.release.tagName,
        mirror: _mirror,
        expectedSizeBytes: widget.release.apkSize,
        cancelToken: token,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            if (total > 0) {
              _total = total;
            }
          });
        },
      );
      if (!mounted) return;
      _downloadedPath = path;
      await _triggerInstall();
    } on DioException catch (e) {
      if (!mounted) return;
      if (CancelToken.isCancel(e)) {
        setState(() {
          _phase = _UpdatePhase.ready;
          _errorMsg = null;
        });
      } else {
        setState(() {
          _phase = _UpdatePhase.failed;
          _errorMsg = '下载失败：${e.message ?? e.error ?? e}';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.failed;
        _errorMsg = '下载或安装失败：$e';
      });
    }
  }

  Future<void> _triggerInstall() async {
    final path = _downloadedPath;
    if (path == null) return;
    try {
      final status = await ApkInstaller.installApk(path);
      if (!mounted) return;
      if (status == ApkInstallStatus.permissionRequired) {
        setState(() => _phase = _UpdatePhase.permissionNeeded);
      } else {
        setState(() => _phase = _UpdatePhase.readyToInstall);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.failed;
        _errorMsg = '调起系统安装器失败：$e';
      });
    }
  }

  Future<void> _openPermissionSettings() async {
    await ApkInstaller.openUnknownSourcesSettings();
    if (!mounted) return;
    setState(() => _phase = _UpdatePhase.readyToInstall);
  }

  void _cancelDownload() {
    _cancelToken?.cancel('user cancelled');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final progress = (_total > 0 && _received >= 0)
        ? (_received / _total).clamp(0.0, 1.0)
        : null;

    return AlertDialog(
      title: Text('发现新版本 ${widget.release.tagName}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '当前版本：v${widget.currentVersion} → 最新版本：${widget.release.tagName}',
                style: textTheme.labelLarge?.copyWith(color: scheme.primary),
              ),
              if (widget.release.apkSize != null) ...[
                const SizedBox(height: 4),
                Text(
                  '安装包大小：${code_utils.formatSize(widget.release.apkSize!)}',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Container(
                constraints: const BoxConstraints(maxHeight: 200),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    widget.release.body.trim().isEmpty
                        ? '暂无更新说明'
                        : widget.release.body.trim(),
                    style: textTheme.bodyMedium,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (_phase == _UpdatePhase.ready || _phase == _UpdatePhase.failed)
                DropdownButtonFormField<DownloadMirror>(
                  initialValue: _mirror,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '下载线路（直连慢可切换镜像加速）',
                    isDense: true,
                  ),
                  items: [
                    for (final m in DownloadMirror.values)
                      DropdownMenuItem(
                        value: m,
                        child: Text(
                          m.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (m) {
                    if (m == null) return;
                    setState(() => _mirror = m);
                    ref.read(settingsProvider.notifier).setDownloadMirror(m);
                  },
                ),
              if (_phase == _UpdatePhase.downloading) ...[
                const SizedBox(height: 4),
                LinearProgressIndicator(value: progress),
                const SizedBox(height: 8),
                Text(
                  _total > 0
                      ? '正在下载 ${(progress! * 100).toStringAsFixed(0)}%  (${code_utils.formatSize(_received)} / ${code_utils.formatSize(_total)})'
                      : '正在下载 ${code_utils.formatSize(_received)}...',
                  style: textTheme.bodySmall?.copyWith(color: scheme.primary),
                ),
              ],
              if (_phase == _UpdatePhase.permissionNeeded) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '安装包已下载完成！首次应用内更新需要您授权「允许安装来自此来源的应用」，授权后点击「立即安装」即可覆盖升级。',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
              if (_phase == _UpdatePhase.readyToInstall) ...[
                const SizedBox(height: 10),
                Text(
                  '安装包已准备就绪，若系统安装界面未自动弹出，请点击下方「立即安装」。',
                  style: textTheme.bodySmall?.copyWith(color: scheme.primary),
                ),
              ],
              if (_phase == _UpdatePhase.failed && _errorMsg != null) ...[
                const SizedBox(height: 10),
                Text(
                  '$_errorMsg\n提示：可尝试切换上方「下载线路」为镜像加速后重试。',
                  style: textTheme.bodySmall?.copyWith(color: scheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (_phase == _UpdatePhase.downloading) ...[
          TextButton(
            onPressed: _cancelDownload,
            child: const Text('取消下载'),
          ),
        ] else ...[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('稍后'),
          ),
          TextButton(
            onPressed: () {
              final url =
                  widget.release.apkDownloadUrl ?? widget.release.htmlUrl;
              launchUrl(
                Uri.parse(_mirror.resolveUrl(url)),
                mode: LaunchMode.externalApplication,
              );
            },
            child: const Text('浏览器下载'),
          ),
          if (_phase == _UpdatePhase.permissionNeeded) ...[
            FilledButton.icon(
              onPressed: _openPermissionSettings,
              icon: const Icon(Icons.security_outlined, size: 18),
              label: const Text('去授权'),
            ),
            FilledButton.tonal(
              onPressed: _triggerInstall,
              child: const Text('我已授权，安装'),
            ),
          ] else if (_phase == _UpdatePhase.readyToInstall) ...[
            FilledButton.icon(
              onPressed: _triggerInstall,
              icon: const Icon(Icons.install_mobile_outlined, size: 18),
              label: const Text('立即安装'),
            ),
          ] else ...[
            FilledButton.icon(
              onPressed: _startDownload,
              icon: const Icon(Icons.download_outlined, size: 18),
              label: Text(_phase == _UpdatePhase.failed ? '重试下载' : '立即更新'),
            ),
          ],
        ],
      ],
    );
  }
}
