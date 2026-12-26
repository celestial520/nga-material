import 'dart:async';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/hupu/hupu_models.dart';
import '../../../data/hupu/hupu_repository.dart';
import '../../../providers/app_providers.dart';

/// 虎扑网页登录模式：
/// - [desktop]：电脑版登录页（`passport.hupu.com/pc/login`），支持账号密码与虎扑 App 扫码，
///   可避开移动端强制短信 + 阿里云智能验证拦截；
/// - [mobile]：手机版登录页（`passport.hupu.com/m/2`），保留设备真实 Chromium 版本以降低风控误杀。
enum HupuLoginMode { desktop, mobile }

/// 基于系统 WebView 真实 UA 清洗生成干净的浏览器 UA：
/// - 移动端模式：仅剥离 `; wv` 与 `Version/4.0 `，完整保留本机真实 Android / Chromium 版本，
///   避免硬编码旧版 Chrome UA 与 `Sec-CH-UA` / WebGL 指纹冲突触发阿里云人机拦截；
/// - 桌面端模式：提取本机真实 Chromium 版本号构造一致的桌面 Chrome UA。
String sanitizeHupuWebViewUserAgent(String rawUa, {required bool desktop}) {
  final trimmed = rawUa.trim();
  final chromeMatch = RegExp(r'Chrome/([\d.]+)').firstMatch(trimmed);
  final chromeVer = chromeMatch?.group(1) ?? '131.0.0.0';

  if (desktop) {
    return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/$chromeVer Safari/537.36';
  }

  if (trimmed.isEmpty) {
    return HupuRepository.mobileUserAgent;
  }

  var cleaned = trimmed
      .replaceAll(RegExp(r';\s*wv(?=\))', caseSensitive: false), '')
      .replaceAll(RegExp(r'\bVersion/\d+(?:\.\d+)*\s*', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();

  if (cleaned.isEmpty) {
    return HupuRepository.mobileUserAgent;
  }
  return cleaned;
}

/// 弹窗手动导入虎扑 Cookies（与 NGA Cookies 完全隔离，仅向 `*.hupu.com` 发送）。
Future<bool?> showImportHupuCookiesDialog(
  BuildContext context,
  WidgetRef ref,
) {
  return showDialog<bool>(
    context: context,
    builder: (_) => const _ImportHupuCookiesDialog(),
  );
}

class _ImportHupuCookiesDialog extends ConsumerStatefulWidget {
  const _ImportHupuCookiesDialog();

  @override
  ConsumerState<_ImportHupuCookiesDialog> createState() =>
      _ImportHupuCookiesDialogState();
}

class _ImportHupuCookiesDialogState
    extends ConsumerState<_ImportHupuCookiesDialog> {
  final TextEditingController _cookieCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  String? _errorText;
  bool _submitting = false;

  @override
  void dispose() {
    _cookieCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    try {
      await ref
          .read(hupuAccountProvider.notifier)
          .saveCookieString(
            _cookieCtrl.text,
            username: _nameCtrl.text.trim(),
          );
      unawaited(ref.read(hupuFavouriteBoardsProvider.notifier).syncRemote());
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e is FormatException ? e.message : '导入失败：$e';
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('导入虎扑 Cookies'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '在系统浏览器登录 m.hupu.com 或 bbs.hupu.com 后，复制请求头中的 Cookie 字符串粘贴到下方。虎扑凭证与 NGA 严格隔离，不会上传或导出到配置备份。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                enabled: !_submitting,
                decoration: const InputDecoration(
                  labelText: '昵称备注（可选）',
                  hintText: '例如：虎扑主号',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _cookieCtrl,
                enabled: !_submitting,
                maxLines: 4,
                minLines: 3,
                decoration: InputDecoration(
                  labelText: '虎扑 Cookie 字符串',
                  hintText: 'u=...; us=...; _dacevid3=...',
                  errorText: _errorText,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('导入并登录'),
        ),
      ],
    );
  }
}

/// 虎扑网页登录页：
/// - 默认打开电脑版登录页（支持账号密码 / 虎扑 App 扫码），也可一键切换手机版短信登录；
/// - 动态继承系统 WebView 真实 Chromium 版本并仅剥离 `; wv`，避免伪造旧 UA / 注入脚本触发阿里云风控；
/// - 自动捕获 `*.hupu.com` 登录 Cookie，并提供系统浏览器与手动导入兜底。
class HupuLoginPage extends ConsumerStatefulWidget {
  const HupuLoginPage({super.key});

  @override
  ConsumerState<HupuLoginPage> createState() => _HupuLoginPageState();
}

class _HupuLoginPageState extends ConsumerState<HupuLoginPage> {
  static final Uri _desktopLoginUri = Uri.parse(
    'https://passport.hupu.com/pc/login?project=bbs&from=pc',
  );
  static final Uri _mobileLoginUri = Uri.parse(
    'https://passport.hupu.com/m/2?jumpurl=https%3A%2F%2Fm.hupu.com%2Fbbs',
  );

  InAppWebViewController? _controller;
  HupuLoginMode _mode = HupuLoginMode.desktop;
  String _rawDefaultUa = '';
  bool _preparing = true;
  bool _loading = true;
  bool _handledLogin = false;
  bool _capturingCookies = false;

  Uri get _currentLoginUri =>
      _mode == HupuLoginMode.desktop ? _desktopLoginUri : _mobileLoginUri;

  String get _resolvedUserAgent => sanitizeHupuWebViewUserAgent(
    _rawDefaultUa,
    desktop: _mode == HupuLoginMode.desktop,
  );

  @override
  void initState() {
    super.initState();
    _prepareWebView();
  }

  Future<void> _prepareWebView() async {
    try {
      _rawDefaultUa = await InAppWebViewController.getDefaultUserAgent();
    } catch (_) {
      _rawDefaultUa = '';
    }
    try {
      final manager = CookieManager.instance();
      for (final domain in const [
        'https://passport.hupu.com',
        'https://m.hupu.com',
        'https://bbs.hupu.com',
        'https://www.hupu.com',
      ]) {
        await manager.deleteCookies(url: WebUri(domain));
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _preparing = false);
    }
  }

  void _switchMode(HupuLoginMode next) {
    if (_mode == next) return;
    setState(() {
      _mode = next;
      _loading = true;
      _controller = null;
    });
  }

  Future<void> _showImportDialog() async {
    final ok = await showImportHupuCookiesDialog(context, ref);
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('虎扑登录成功')),
      );
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _openInExternalBrowser() async {
    await launchUrl(_currentLoginUri, mode: LaunchMode.externalApplication);
  }

  Future<void> _tryCaptureHupuCookies(WebUri? url) async {
    if (_handledLogin || _capturingCookies || url == null || !isHupuHost(url.host)) {
      return;
    }
    _capturingCookies = true;
    try {
      final cookieManager = CookieManager.instance();
      final collected = <String, String>{};
      for (final target in [
        url,
        WebUri('https://m.hupu.com'),
        WebUri('https://bbs.hupu.com'),
        WebUri('https://www.hupu.com'),
        WebUri('https://passport.hupu.com'),
      ]) {
        final cookies = await cookieManager.getCookies(url: target);
        for (final c in cookies) {
          final k = c.name.trim();
          final v = c.value?.toString().trim() ?? '';
          if (k.isNotEmpty && v.isNotEmpty) {
            collected[k] = v;
          }
        }
      }
      if (!HupuAccount.hasAuthCookie(collected)) return;

      final header = collected.entries
          .map((e) => '${e.key}=${e.value}')
          .join('; ');
      final account = HupuAccount.parseFromCookieString(header);
      if (account == null) return;
      if (_handledLogin || !mounted) return;

      _handledLogin = true;
      await ref.read(hupuAccountProvider.notifier).saveAccount(account);
      unawaited(ref.read(hupuFavouriteBoardsProvider.notifier).syncRemote());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('虎扑登录成功')),
        );
        Navigator.of(context).pop(true);
      }
    } catch (_) {
    } finally {
      _capturingCookies = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('登录虎扑'),
        actions: [
          IconButton(
            tooltip: '在系统浏览器打开',
            onPressed: _openInExternalBrowser,
            icon: const Icon(Icons.open_in_new, size: 20),
          ),
          TextButton.icon(
            onPressed: _showImportDialog,
            icon: const Icon(Icons.cookie_outlined, size: 18),
            label: const Text('导入Cookie'),
          ),
        ],
      ),
      body: Column(
        children: [
          Material(
            color: colorScheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: SegmentedButton<HupuLoginMode>(
                      segments: const [
                        ButtonSegment<HupuLoginMode>(
                          value: HupuLoginMode.desktop,
                          icon: Icon(Icons.qr_code_scanner, size: 16),
                          label: Text('电脑版(密码/扫码)'),
                        ),
                        ButtonSegment<HupuLoginMode>(
                          value: HupuLoginMode.mobile,
                          icon: Icon(Icons.smartphone, size: 16),
                          label: Text('手机版(短信)'),
                        ),
                      ],
                      selected: {_mode},
                      showSelectedIcon: false,
                      onSelectionChanged: (selection) {
                        if (selection.isNotEmpty) {
                          _switchMode(selection.first);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _preparing
                ? const Center(child: CircularProgressIndicator())
                : Stack(
                    children: [
                      InAppWebView(
                        key: ValueKey(_mode),
                        initialUrlRequest: URLRequest(
                          url: WebUri.uri(_currentLoginUri),
                        ),
                        initialSettings: InAppWebViewSettings(
                          userAgent: _resolvedUserAgent,
                          preferredContentMode: _mode == HupuLoginMode.desktop
                              ? UserPreferredContentMode.DESKTOP
                              : UserPreferredContentMode.MOBILE,
                          javaScriptEnabled: true,
                          javaScriptCanOpenWindowsAutomatically: true,
                          domStorageEnabled: true,
                          databaseEnabled: true,
                          thirdPartyCookiesEnabled: true,
                          supportZoom: true,
                          builtInZoomControls: true,
                          displayZoomControls: false,
                          useWideViewPort: true,
                          loadWithOverviewMode: _mode == HupuLoginMode.desktop,
                          mixedContentMode:
                              MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
                          useHybridComposition: true,
                        ),
                        onWebViewCreated: (c) => _controller = c,
                        onLoadStop: (c, url) async {
                          if (mounted) setState(() => _loading = false);
                          await _tryCaptureHupuCookies(url);
                        },
                        onUpdateVisitedHistory: (c, url, isReload) async {
                          await _tryCaptureHupuCookies(url);
                        },
                      ),
                      if (_loading) const LinearProgressIndicator(),
                    ],
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Material(
          color: colorScheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _mode == HupuLoginMode.desktop
                        ? '推荐使用账号密码或虎扑 App 扫码登录；也可点右上角用系统浏览器登录后导入 Cookie'
                        : '若手机短信校验受限，可切回上方「电脑版(密码/扫码)」或导入 Cookie',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                IconButton(
                  tooltip: '刷新页面',
                  onPressed: () => _controller?.reload(),
                  icon: const Icon(Icons.refresh, size: 18),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
