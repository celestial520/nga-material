import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/repositories/update_repository.dart';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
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
    final downloadTarget = release.apkDownloadUrl ?? release.htmlUrl;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('发现新版本 ${release.tagName}'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '当前版本：v$_version → 最新版本：${release.tagName}',
                  style: Theme.of(ctx).textTheme.labelLarge?.copyWith(
                    color: Theme.of(ctx).colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  release.body.trim().isEmpty ? '暂无更新说明' : release.body.trim(),
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                Text(
                  '提示：本应用采用固定签名发布，下载新版本 APK 后可直接覆盖安装，无需卸载。',
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('稍后'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              launchUrl(
                Uri.parse(release.htmlUrl),
                mode: LaunchMode.externalApplication,
              );
            },
            child: const Text('查看 Release'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              launchUrl(
                Uri.parse(downloadTarget),
                mode: LaunchMode.externalApplication,
              );
            },
            icon: const Icon(Icons.download_outlined, size: 18),
            label: const Text('下载 APK'),
          ),
        ],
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
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Icon(
                      Icons.forum_rounded,
                      size: 38,
                      color: scheme.onPrimaryContainer,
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
                ListTile(
                  leading: const Icon(Icons.verified_user_outlined),
                  title: const Text('固定签名机制'),
                  subtitle: const Text('后续版本均使用同一签名密钥打包，直接覆盖安装即可保留登录与设置'),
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
