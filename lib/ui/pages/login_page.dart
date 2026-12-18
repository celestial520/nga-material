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
  bool _loading = true;
  bool _handledLogin = false;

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
            try {
              uname = code_utils.urlDecodeGbk(rawUname);
            } catch (_) {
              uname = rawUname;
            }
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
      await ref.read(accountProvider.notifier).saveLogin(
            map['uid'].toString(),
            map['token'].toString(),
            map['username'].toString(),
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
      body: Stack(
        children: [
          InAppWebView(
            initialUrlRequest: URLRequest(url: WebUri.uri(loginUrl)),
            initialSettings: InAppWebViewSettings(
              javaScriptEnabled: true,
              domStorageEnabled: true,
            ),
            onWebViewCreated: (c) => _controller = c,
            onLoadStop: (c, url) async {
              if (mounted) setState(() => _loading = false);
              await _tryCaptureWebCookies(url);
            },
            onConsoleMessage: (_, msg) => _handleConsoleLogin(msg.message),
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
                        '若网页登录遇到验证码或无法跳转，可直接点击右上角「导入 Cookies」',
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
