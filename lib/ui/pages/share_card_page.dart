import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/share_card_metrics.dart';
import '../widgets/nga_html_view.dart';

/// 卡片中的一层楼。
class ShareCardEntry {
  const ShareCardEntry({
    required this.author,
    required this.lou,
    required this.timeText,
    required this.content,
    this.authorId,
    this.tid,
    this.pid,
    this.postDateTimestamp,
    this.quoteBodyByPid,
    this.likeCount = 0,
    this.isHot = false,
    this.isRawHtml = false,
  });

  final String author;
  final int lou;
  final String timeText;
  final String content;
  final int? authorId;
  final int? tid;
  final int? pid;
  final int? postDateTimestamp;
  final Map<int, String>? quoteBodyByPid;
  final int likeCount;
  final bool isHot;
  final bool isRawHtml;
}

/// 楼层长图预览 / 导出页。
///
/// 白卡渲染在浅灰画布上，用 [RepaintBoundary] 截图为 PNG：
/// 分享走原生 `com.nga.material/share`（FileProvider + 系统分享面板），
/// 保存相册复用 `gal`。
class ShareCardPage extends StatefulWidget {
  const ShareCardPage({super.key, required this.subject, required this.entries});

  final String subject;
  final List<ShareCardEntry> entries;

  @override
  State<ShareCardPage> createState() => _ShareCardPageState();
}

class _ShareCardPageState extends State<ShareCardPage> {
  static const MethodChannel _shareChannel = MethodChannel(
    'com.nga.material/share',
  );
  static const Color _canvasColor = Color(0xFFF1F2F4);
  static const Color _inkColor = Color(0xFF1B1B1F);
  static const Color _subInkColor = Color(0xFF8A8A8E);
  static const Color _hairlineColor = Color(0xFFEDEDED);
  static const double _cardMaxWidth = 400;

  /// 卡片固定浅色主题：深色模式下导出的图片也必须保持白底黑字。
  static final ThemeData _cardTheme = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF4A5B70),
      brightness: Brightness.light,
    ),
  );

  final GlobalKey _cardKey = GlobalKey();
  bool _busy = false;

  bool get _isMulti => widget.entries.length > 1;

  Future<Uint8List?> _capturePng() async {
    final renderObject = _cardKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) return null;
    final ratio = shareCardPixelRatio(renderObject.size.height);
    final image = await renderObject.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  }

  Future<void> _shareCard() async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final bytes = await _capturePng();
      if (bytes == null) throw StateError('卡片渲染失败');
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/nga_card_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(bytes, flush: true);
      final ok = await _shareChannel.invokeMethod<bool>('shareImage', {
        'path': file.path,
      });
      if (ok != true) throw StateError('未能调起分享面板');
    } on MissingPluginException {
      messenger.showSnackBar(
        const SnackBar(content: Text('当前平台不支持系统分享')),
      );
    } on PlatformException catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('分享失败: ${e.message ?? e.code}')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('分享失败: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveToGallery() async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      if (!await Gal.hasPermission()) {
        final granted = await Gal.requestPermission();
        if (!granted) throw Exception('未获得相册写入权限');
      }
      final bytes = await _capturePng();
      if (bytes == null) throw StateError('卡片渲染失败');
      await Gal.putImageBytes(
        bytes,
        name: 'nga_card_${DateTime.now().millisecondsSinceEpoch}',
      );
      messenger.showSnackBar(const SnackBar(content: Text('卡片已保存到相册')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('保存失败: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: _canvasColor,
      appBar: AppBar(
        backgroundColor: _canvasColor,
        foregroundColor: _inkColor,
        elevation: 0,
        title: const Text('生成卡片'),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: Center(child: _buildCard(context)),
            ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          SafeArea(
            top: false,
            child: Container(
              color: scheme.surface,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _shareCard,
                      icon: const Icon(Icons.ios_share, size: 18),
                      label: const Text('分享图片'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _busy ? null : _saveToGallery,
                      icon: const Icon(Icons.download_outlined, size: 18),
                      label: const Text('保存到相册'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final cardWidth = (screenWidth - 32).clamp(240.0, _cardMaxWidth).toDouble();
    return RepaintBoundary(
      key: _cardKey,
      child: Container(
        width: cardWidth,
        color: _canvasColor,
        padding: const EdgeInsets.all(12),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.07),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
          child: Theme(
            data: _cardTheme,
            child: Builder(builder: _buildCardBody),
          ),
        ),
      ),
    );
  }

  Widget _buildCardBody(BuildContext context) {
    final title = widget.subject.trim();
    final children = <Widget>[];
    if (title.isNotEmpty) {
      children
        ..add(
          Text(
            title,
            style: const TextStyle(
              fontSize: 17,
              height: 1.35,
              fontWeight: FontWeight.w700,
              color: _inkColor,
            ),
          ),
        )
        ..add(const SizedBox(height: 12))
        ..add(Container(height: 1, color: _hairlineColor))
        ..add(const SizedBox(height: 16));
    }

    if (_isMulti) {
      for (var i = 0; i < widget.entries.length; i++) {
        final entry = widget.entries[i];
        if (i > 0) {
          children
            ..add(const SizedBox(height: 14))
            ..add(Container(height: 0.8, color: _hairlineColor))
            ..add(const SizedBox(height: 14));
        }
        children
          ..add(_buildEntryHeader(entry))
          ..add(const SizedBox(height: 8))
          ..add(_buildEntryContent(entry));
      }
    } else {
      final entry = widget.entries.first;
      children
        ..add(_buildEntryContent(entry))
        ..add(const SizedBox(height: 16))
        ..add(
          Container(
            width: 32,
            height: 2,
            decoration: BoxDecoration(
              color: const Color(0xFFD6D6DA),
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        )
        ..add(const SizedBox(height: 10))
        ..add(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  entry.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _inkColor,
                  ),
                ),
              ),
              if (entry.isHot) ...[
                const SizedBox(width: 6),
                _buildHotBadge(),
              ],
            ],
          ),
        )
        ..add(const SizedBox(height: 3))
        ..add(_buildEntryMeta(entry));
    }

    children
      ..add(const SizedBox(height: 16))
      ..add(
        const Align(
          alignment: Alignment.centerRight,
          child: Text(
            'NGA Material',
            style: TextStyle(
              fontSize: 10,
              color: _subInkColor,
              letterSpacing: 0.4,
            ),
          ),
        ),
      );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  Widget _buildEntryHeader(ShareCardEntry entry) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(
          child: Text(
            entry.author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: _inkColor,
            ),
          ),
        ),
        if (entry.isHot) ...[
          const SizedBox(width: 6),
          _buildHotBadge(),
        ],
        const SizedBox(width: 8),
        _buildEntryMeta(entry),
      ],
    );
  }

  Widget _buildHotBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xFFFFEFE5),
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Text(
        '热评',
        style: TextStyle(
          fontSize: 10,
          height: 1.2,
          fontWeight: FontWeight.w600,
          color: Color(0xFFD8561A),
        ),
      ),
    );
  }

  Widget _buildEntryMeta(ShareCardEntry entry) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '#${entry.lou} · ${entry.timeText}',
          style: const TextStyle(fontSize: 11, color: _subInkColor),
        ),
        if (entry.likeCount > 0) ...[
          const Text(
            ' · ',
            style: TextStyle(fontSize: 11, color: _subInkColor),
          ),
          const Icon(Icons.thumb_up_outlined, size: 12, color: _subInkColor),
          const SizedBox(width: 3),
          Text(
            '${entry.likeCount}',
            style: const TextStyle(fontSize: 11, color: _subInkColor),
          ),
        ],
      ],
    );
  }

  Widget _buildEntryContent(ShareCardEntry entry) {
    if (entry.isRawHtml) {
      return NgaHtml(
        entry.content,
        isShareCard: true,
        textStyle: const TextStyle(
          fontSize: 14.5,
          height: 1.6,
          color: _inkColor,
        ),
      );
    }
    return NgaHtmlContentView(
      content: entry.content,
      authorId: entry.authorId,
      tid: entry.tid,
      pid: entry.pid,
      postDateTimestamp: entry.postDateTimestamp,
      quoteBodyByPid: entry.quoteBodyByPid,
      expandQuotes: true,
      isShareCard: true,
    );
  }
}
