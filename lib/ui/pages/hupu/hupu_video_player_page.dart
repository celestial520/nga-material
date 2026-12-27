import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/hupu/hupu_models.dart';
import '../../../data/hupu/hupu_repository.dart';

/// 轻量内置虎扑视频播放页（复用 `flutter_inappwebview`，零新增原生依赖）。
///
/// 对直链 `.mp4` / `.m3u8` / `.webm` / `.mov` 使用 HTML5 `<video controls autoplay playsinline>` 播放；
/// 对网页视频页携带虎扑 `Referer` 直接加载，并在顶栏/底栏提供系统浏览器打开兜底。
class HupuVideoPlayerPage extends StatefulWidget {
  const HupuVideoPlayerPage({
    super.key,
    required this.video,
    this.topicWebUrl,
  });

  final HupuVideoInfo video;
  final String? topicWebUrl;

  @override
  State<HupuVideoPlayerPage> createState() => _HupuVideoPlayerPageState();
}

class _HupuVideoPlayerPageState extends State<HupuVideoPlayerPage> {
  static const _escape = HtmlEscape(HtmlEscapeMode.attribute);
  bool _loading = true;
  bool _hasError = false;

  bool get _isDirectVideoStream {
    final lower = widget.video.url.toLowerCase();
    final path = Uri.tryParse(lower)?.path ?? lower;
    return path.endsWith('.mp4') ||
        path.endsWith('.m3u8') ||
        path.endsWith('.webm') ||
        path.endsWith('.mov') ||
        lower.contains('.mp4?') ||
        lower.contains('.m3u8?');
  }

  String _buildPlayerHtml() {
    final src = _escape.convert(widget.video.url);
    final cover = widget.video.coverUrl?.trim();
    final posterAttr = (cover != null && cover.isNotEmpty)
        ? ' poster="${_escape.convert(cover)}"'
        : '';
    return '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0">
<style>
  html, body {
    margin: 0;
    padding: 0;
    width: 100%;
    height: 100%;
    background: #000;
    display: flex;
    align-items: center;
    justify-content: center;
    overflow: hidden;
  }
  video {
    width: 100%;
    height: 100%;
    max-height: 100vh;
    background: #000;
  }
</style>
</head>
<body>
  <video controls autoplay playsinline webkit-playsinline$posterAttr src="$src"></video>
</body>
</html>
''';
  }

  Future<void> _openInBrowser(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = widget.video.title?.trim();
    final fallbackUrl = widget.topicWebUrl ?? widget.video.url;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          (title != null && title.isNotEmpty) ? title : '虎扑视频',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: '在浏览器打开',
            onPressed: () => _openInBrowser(widget.video.url),
            icon: const Icon(Icons.open_in_new),
          ),
        ],
      ),
      body: Stack(
        children: [
          InAppWebView(
            initialData: _isDirectVideoStream
                ? InAppWebViewInitialData(
                    data: _buildPlayerHtml(),
                    baseUrl: WebUri('https://bbs.hupu.com/'),
                    mimeType: 'text/html',
                    encoding: 'utf-8',
                  )
                : null,
            initialUrlRequest: _isDirectVideoStream
                ? null
                : URLRequest(
                    url: WebUri(widget.video.url),
                    headers: const {'Referer': 'https://bbs.hupu.com/'},
                  ),
            initialSettings: InAppWebViewSettings(
              userAgent: HupuRepository.mobileUserAgent,
              javaScriptEnabled: true,
              mediaPlaybackRequiresUserGesture: false,
              allowsInlineMediaPlayback: true,
              mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
              useHybridComposition: true,
            ),
            onLoadStop: (_, _) {
              if (mounted) setState(() => _loading = false);
            },
            onReceivedError: (_, _, _) {
              if (mounted) {
                setState(() {
                  _loading = false;
                  _hasError = true;
                });
              }
            },
          ),
          if (_loading)
            const Align(
              alignment: Alignment.topCenter,
              child: LinearProgressIndicator(minHeight: 2.5),
            ),
          if (_hasError)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.videocam_off_outlined,
                      size: 48,
                      color: scheme.onInverseSurface.withValues(alpha: 0.72),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '视频加载失败，可能是站方防盗链或格式受限',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () => _openInBrowser(fallbackUrl),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: const Text('在浏览器打开'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Material(
          color: const Color(0xFF141414),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 16,
                  color: Colors.white70,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '如遇黑屏或无法播放，可点右侧在浏览器打开原视频',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
                TextButton(
                  onPressed: () => _openInBrowser(fallbackUrl),
                  child: const Text('浏览器打开'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
