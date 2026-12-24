import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/hupu/hupu_models.dart';
import '../../../providers/app_providers.dart';

/// 弹窗手动导入虎扑 Cookies（与 NGA Cookies 完全隔离，仅向 `*.hupu.com` 发送）。
Future<bool?> showImportHupuCookiesDialog(
  BuildContext context,
  WidgetRef ref,
) {
  final cookieCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  String? errorText;

  return showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('导入虎扑 Cookies'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '在浏览器登录 m.hupu.com 或 bbs.hupu.com 后，复制请求头中的 Cookie 字符串粘贴到下方。虎扑凭证与 NGA 严格隔离，不会上传或导出到配置备份。',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: '昵称备注（可选）',
                  hintText: '例如：虎扑主号',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: cookieCtrl,
                maxLines: 4,
                minLines: 3,
                decoration: InputDecoration(
                  labelText: '虎扑 Cookie 字符串',
                  hintText: 'u=...; us=...; _dacevid3=...',
                  border: const OutlineInputBorder(),
                  errorText: errorText,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                await ref
                    .read(hupuAccountProvider.notifier)
                    .saveCookieString(
                      cookieCtrl.text,
                      username: nameCtrl.text.trim(),
                    );
                if (ctx.mounted) {
                  Navigator.of(ctx).pop(true);
                }
              } catch (e) {
                setState(() {
                  errorText = e is FormatException ? e.message : '导入失败：$e';
                });
              }
            },
            child: const Text('保存并启用'),
          ),
        ],
      ),
    ),
  );
}

/// 虎扑网页登录页（使用 InAppWebView 加载虎扑移动登录页，自动捕获 `*.hupu.com` 登录 Cookie）。
class HupuLoginPage extends ConsumerStatefulWidget {
  const HupuLoginPage({super.key});

  @override
  ConsumerState<HupuLoginPage> createState() => _HupuLoginPageState();
}

class _HupuLoginPageState extends ConsumerState<HupuLoginPage> {
  static final Uri _loginUri = Uri.parse(
    'https://passport.hupu.com/m/2?jumpurl=https%3A%2F%2Fm.hupu.com%2Fbbs',
  );

  InAppWebViewController? _controller;
  bool _loading = true;
  bool _handledLogin = false;

  Future<void> _showImportDialog() async {
    final ok = await showImportHupuCookiesDialog(context, ref);
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('虎扑登录成功')),
      );
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _tryCaptureHupuCookies(WebUri? url) async {
    if (_handledLogin || url == null || !isHupuHost(url.host)) return;
    try {
      final cookieManager = CookieManager.instance();
      final collected = <String, String>{};
      for (final target in [
        url,
        WebUri('https://m.hupu.com'),
        WebUri('https://bbs.hupu.com'),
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

      _handledLogin = true;
      await ref.read(hupuAccountProvider.notifier).saveAccount(account);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('虎扑登录成功')),
        );
        Navigator.of(context).pop(true);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('登录虎扑'),
        actions: [
          TextButton.icon(
            onPressed: _showImportDialog,
            icon: const Icon(Icons.cookie_outlined, size: 18),
            label: const Text('导入 Cookies'),
          ),
        ],
      ),
      body: Stack(
        children: [
          InAppWebView(
            initialUrlRequest: URLRequest(url: WebUri.uri(_loginUri)),
            initialSettings: InAppWebViewSettings(
              javaScriptEnabled: true,
              domStorageEnabled: true,
            ),
            onWebViewCreated: (c) => _controller = c,
            onLoadStop: (c, url) async {
              if (mounted) setState(() => _loading = false);
              await _tryCaptureHupuCookies(url);
            },
          ),
          if (_loading) const LinearProgressIndicator(),
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: Card(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, size: 18),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '登录完成后将自动捕获虎扑凭证；若遇验证码异常，可点击右上角「导入 Cookies」',
                        style: TextStyle(fontSize: 12),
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
        ],
      ),
    );
  }
}
