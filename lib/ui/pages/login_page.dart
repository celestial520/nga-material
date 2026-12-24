import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/constant.dart';
import '../../core/nga_domains.dart';
import '../../providers/app_providers.dart';
import '../widgets/import_cookies_dialog.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  InAppWebViewController? _controller;
  bool _preparing = true;
  bool _loading = true;
  bool _handledLogin = false;

  @override
  void initState() {
    super.initState();
    _clearStaleNgaCookies();
  }

  /// 进入登录页前清理 WebView 中残留的旧 NGA Cookie，
  /// 避免「添加其他账号」时被旧登录态瞬间自动捕获并误报登录成功。
  Future<void> _clearStaleNgaCookies() async {
    try {
      final manager = CookieManager.instance();
      await manager.deleteAllCookies();
      for (final domain in const [
        'https://bbs.nga.cn',
        'https://ngabbs.com',
        'https://nga.178.com',
        'https://passport.nga.cn',
      ]) {
        await manager.deleteCookies(url: WebUri(domain));
      }
    } catch (_) {
      // 在单元测试等无原生 WebView 环境下安全忽略
    }
    if (mounted) {
      setState(() => _preparing = false);
    }
  }

  Future<void> _showImportCookies() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => ImportCookiesDialog(
        onImportCookies: (cookies) async {
          await ref.read(accountProvider.notifier).saveCookies(cookies);
        },
      ),
    );
    if (ok == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('登录成功')));
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _tryCaptureWebCookies(WebUri? url) async {
    if (_handledLogin || url == null || !isNgaHost(url.host)) return;
    try {
      final cookies = await CookieManager.instance().getCookies(url: url);
      String? uid;
      String? cid;
      String? uname;
      for (final c in cookies) {
        if (c.name == 'ngaPassportUid') uid = c.value?.toString();
        if (c.name == 'ngaPassportCid') cid = c.value?.toString();
        if (c.name == 'ngaPassportUrlencodedUname') {
          final rawUname = c.value?.toString() ?? '';
          if (rawUname.isNotEmpty) {
            uname = code_utils.decodeNgaUsername(rawUname);
          }
        }
      }
      if (uid != null && uid.isNotEmpty && cid != null && cid.isNotEmpty) {
        _handledLogin = true;
        await ref.read(accountProvider.notifier).saveLogin(
              uid,
              cid,
              (uname == null || uname.isEmpty) ? 'UID $uid' : uname,
            );
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('登录成功')));
          Navigator.of(context).pop(true);
        }
      }
    } catch (_) {}
  }

  Future<void> _handleConsoleLogin(String message) async {
    if (_handledLogin || !message.startsWith('loginSuccess :')) return;
    final currentUrl = await _controller?.getUrl();
    if (currentUrl == null || !isNgaHost(currentUrl.host)) return;
    _handledLogin = true;
    try {
      final raw = message.substring('loginSuccess : '.length);
      final map = json.decode(raw) as Map;
      final decodedName = code_utils.decodeNgaUsername(
        map['username']?.toString() ?? '',
      );
      await ref.read(accountProvider.notifier).saveLogin(
            map['uid'].toString(),
            map['token'].toString(),
            decodedName.isEmpty ? 'UID ${map['uid']}' : decodedName,
          );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('登录成功')));
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      _handledLogin = false;
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存登录状态失败: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseUrl = ref.watch(
      settingsProvider.select((s) => s.baseUrlPreset.url),
    );
    final loginUrl = Uri.parse(baseUrl).resolve(kLoginUrlPath);

    return Scaffold(
      appBar: AppBar(
        title: const Text('登录 NGA'),
        actions: [
          TextButton.icon(
            onPressed: _showImportCookies,
            icon: const Icon(Icons.cookie_outlined, size: 18),
            label: const Text('导入 Cookies'),
          ),
        ],
      ),
      body: _preparing
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                InAppWebView(
                  initialUrlRequest: URLRequest(url: WebUri.uri(loginUrl)),
                  initialSettings: InAppWebViewSettings(
                    javaScriptEnabled: true,
                    domStorageEnabled: true,
                    thirdPartyCookiesEnabled: true,
                    clearCache: true,
                  ),
                  onWebViewCreated: (c) => _controller = c,
                  onLoadStop: (c, url) async {
                    if (mounted) setState(() => _loading = false);
                    await _tryCaptureWebCookies(url);
                  },
                  onConsoleMessage: (_, msg) =>
                      _handleConsoleLogin(msg.message),
                ),
                if (_loading) const LinearProgressIndicator(),
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 18),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '已自动隔离旧账号 Cookie；若遇验证码异常，可点右上角「导入 Cookies」',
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
    );
  }
}
