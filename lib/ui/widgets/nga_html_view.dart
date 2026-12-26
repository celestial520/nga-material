import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/dom.dart' as dom;
import 'package:material_ui/material_ui.dart';

import '../../core/name_utils.dart';
import '../../core/nga_crypt.dart';
import '../../core/page_transitions.dart';
import '../../parser/content_parser.dart';
import '../../parser/nga_html_cache.dart';
import '../../providers/app_providers.dart';
import '../../ui/pages/photo_preview_page.dart';

typedef NgaLinkHandler = void Function(String url);

class NgaHtmlContentView extends ConsumerWidget {
  const NgaHtmlContentView({
    super.key,
    required this.content,
    this.authorId,
    this.tid,
    this.pid,
    this.postDateTimestamp,
    this.quoteBodyByPid,
    this.isComment = false,
    this.expandQuotes = false,
    this.isShareCard = false,
    this.wrapSelectionArea = true,
    this.onTapLink,
    this.onTapQuote,
  });

  final String content;
  final int? authorId;
  final int? tid;
  final int? pid;
  final int? postDateTimestamp;
  final Map<int, String>? quoteBodyByPid;
  final bool isComment;
  final bool expandQuotes;
  final bool isShareCard;
  final bool wrapSelectionArea;
  final NgaLinkHandler? onTapLink;
  final void Function(String? pid, String? tid)? onTapQuote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 只关心影响排版的三个设置，避免切换图标/下载源等无关设置重建所有楼层。
    final settings = ref.watch(
      settingsProvider.select(
        (s) => (s.fontScale, s.lineHeight, s.baseUrlPreset),
      ),
    );
    final baseUrl = settings.$3.url;
    final html = ngaHtmlCache.fetch(
      NgaHtmlCache.buildKey(
        isComment: isComment,
        baseUrl: baseUrl,
        authorId: authorId,
        tid: tid,
        pid: pid,
        postDateTimestamp: postDateTimestamp,
        quoteBodyByPid: quoteBodyByPid,
        content: content,
      ),
      () => isComment
          ? NgaContentParser.parseComment(
              content,
              authorId: authorId,
              tid: tid,
              pid: pid,
              postDateTimestamp: postDateTimestamp,
              baseUrl: baseUrl,
            )
          : NgaContentParser.parse(
              content,
              authorId: authorId,
              tid: tid,
              pid: pid,
              postDateTimestamp: postDateTimestamp,
              quoteBodyByPid: quoteBodyByPid,
              baseUrl: baseUrl,
            ),
    );

    return NgaHtml(
      html,
      textStyle: TextStyle(
        fontSize: (isComment ? 13.5 : 15.0) * settings.$1,
        height: settings.$2,
        color: Theme.of(context).colorScheme.onSurface,
      ),
      expandQuotes: expandQuotes,
      isShareCard: isShareCard,
      wrapSelectionArea: wrapSelectionArea,
      onTapLink: onTapLink,
      onTapQuote: onTapQuote,
    );
  }
}

class NgaHtml extends StatelessWidget {
  const NgaHtml(
    this.html, {
    super.key,
    this.textStyle,
    this.expandQuotes = false,
    this.isShareCard = false,
    this.wrapSelectionArea = true,
    this.onTapLink,
    this.onTapQuote,
  });

  final String html;
  final TextStyle? textStyle;
  final bool expandQuotes;
  final bool isShareCard;
  final bool wrapSelectionArea;
  final NgaLinkHandler? onTapLink;
  final void Function(String? pid, String? tid)? onTapQuote;

  static String _cssColor(Color color) {
    int ch(double v) => (v * 255).round().clamp(0, 255);
    return 'rgba(${ch(color.r)}, ${ch(color.g)}, ${ch(color.b)}, ${color.a.toStringAsFixed(3)})';
  }

  @override
  Widget build(BuildContext context) {
    // 纯文本快路径：不含任何标签或 HTML 实体时跳过 HtmlWidget / DOM 构建。
    if (!html.contains('<') && !html.contains('&')) {
      final plain = Text(html, style: textStyle);
      if (isShareCard || !wrapSelectionArea) return plain;
      return SelectionArea(child: plain);
    }

    final scheme = Theme.of(context).colorScheme;
    final primaryCss = _cssColor(scheme.primary);
    final borderCss = '1px solid ${_cssColor(scheme.outlineVariant)}';

    // 引用面板统一字号：跟随阅读字号缩放（0.92 倍），折叠态/展开态/短引用共用。
    final quoteFontSize = (textStyle?.fontSize ?? 15.0) * 0.92;
    final quoteLineHeight = textStyle?.height ?? 1.45;
    final quoteBodyStyle = TextStyle(
      fontSize: quoteFontSize,
      height: quoteLineHeight,
      color: scheme.onSurfaceVariant,
    );

    final widget = HtmlWidget(
      html,
      textStyle: textStyle,
      buildAsync: false,
      factoryBuilder: () => _NgaWidgetFactory(
        quoteBodyStyle: quoteBodyStyle,
        expandQuotes: expandQuotes,
        isShareCard: isShareCard,
        onTapQuote: onTapQuote,
        onTapImage: (url) {
          Navigator.of(context).push(
            SpringOptionPageRoute<void>(
              builder: (_) => PhotoPreviewPage(imageUrl: url),
            ),
          );
        },
      ),
      customWidgetBuilder: _buildInlineCustomWidget,
      customStylesBuilder: (element) {
        switch (element.localName) {
          case 'a':
            return {'color': primaryCss};
          case 'nga_quote':
            return {
              'font-size': '${quoteFontSize.toStringAsFixed(1)}px',
              'line-height': '$quoteLineHeight',
              'color': _cssColor(scheme.onSurfaceVariant),
            };
          case 'nga_dict':
            return {
              'color': primaryCss,
              'text-decoration-line': 'underline',
              'text-decoration-style': 'dotted',
            };
          case 'hr':
            return {
              'margin': '8px 0',
              'border-top': borderCss,
            };
          case 'pre':
            return {
              'margin': '8px 0',
              'padding': '10px',
              'background-color': _cssColor(scheme.surfaceContainerHigh),
              'font-family': 'monospace',
              'white-space': 'pre',
            };
          case 'blockquote':
            return {
              'margin': '6px 0',
              'padding': '8px 12px',
              'background-color': _cssColor(scheme.surfaceContainerHigh),
            };
          case 'table':
            final noBorder = element.classes.contains('noborder');
            return {
              'margin': '6px 0',
              if (!noBorder) 'border': borderCss,
              'border-collapse': 'collapse',
            };
          case 'td':
            return {
              'padding': '6px 8px',
              'border': borderCss,
            };
          case 'tr' when element.classes.contains('th'):
            return {'font-weight': 'bold'};
        }
        return null;
      },
      onTapUrl: (url) {
        onTapLink?.call(url);
        return true;
      },
    );
    if (isShareCard || !wrapSelectionArea) return widget;
    return SelectionArea(child: widget);
  }
}

Widget? _buildInlineCustomWidget(dom.Element element) {
  if (element.localName != 'nga_emoticon') return null;
  final src = element.attributes['src'];
  if (src == null || src.isEmpty) {
    return const InlineCustomWidget(child: Text('[表情]'));
  }
  final height = double.tryParse(element.attributes['height'] ?? '');
  final descent = double.tryParse(element.attributes['descent'] ?? '') ?? 0;
  final cacheHeight = ((height ?? 28) * 3).round().clamp(32, 240);
  return InlineCustomWidget(
    child: _EmoticonBaseline(
      descent: descent,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: CachedNetworkImage(
          imageUrl: src,
          height: height,
          memCacheHeight: cacheHeight,
          fadeInDuration: Duration.zero,
          fadeOutDuration: Duration.zero,
          placeholder: (_, _) => SizedBox.square(dimension: height ?? 20),
          errorWidget: (_, _, _) => const Text('[表情]'),
        ),
      ),
    ),
  );
}

class _EmoticonBaseline extends SingleChildRenderObjectWidget {
  const _EmoticonBaseline({required this.descent, required super.child});
  final double descent;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEmoticonBaseline(descent);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderEmoticonBaseline renderObject,
  ) {
    renderObject.descent = descent;
  }
}

class _RenderEmoticonBaseline extends RenderProxyBox {
  _RenderEmoticonBaseline(this._descent);
  double _descent;

  set descent(double value) {
    if (value == _descent) return;
    _descent = value;
    markNeedsLayout();
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      child?.getDistanceToActualBaseline(baseline) ?? size.height - _descent;

  @override
  double? computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) =>
      child?.getDryBaseline(constraints, baseline) ??
      getDryLayout(constraints).height - _descent;
}

class _NgaWidgetFactory extends WidgetFactory {
  _NgaWidgetFactory({
    required this.quoteBodyStyle,
    this.expandQuotes = false,
    this.isShareCard = false,
    this.onTapQuote,
    required this.onTapImage,
  });

  /// 引用正文统一样式（折叠态测量、折叠态文本、短引用正文共用）。
  final TextStyle quoteBodyStyle;
  final bool expandQuotes;
  final bool isShareCard;

  /// 正文内嵌图片解码目标宽度。看大图走 [PhotoPreviewPage]，那里仍是原图。
  static const int inlineImageDecodeWidth = 1080;

  final void Function(String? pid, String? tid)? onTapQuote;
  final void Function(String url) onTapImage;

  /// 正文图片默认走 `NetworkImage`（无磁盘缓存、按原图全尺寸解码）。
  /// 这里换成「磁盘缓存 + 1080 宽解码」：屏幕尺寸内清晰度不变，显存与解码耗时显著下降。
  @override
  ImageProvider? imageProviderFromNetwork(String url) {
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return super.imageProviderFromNetwork(url);
    }
    return ResizeImage(
      CachedNetworkImageProvider(url),
      width: inlineImageDecodeWidth,
      allowUpscaling: false,
      policy: ResizeImagePolicy.fit,
    );
  }

  @override
  void parse(BuildTree tree) {
    switch (tree.element.localName) {
      case 'nga_quote':
        tree.register(
          BuildOp(
            onRenderBlock: (tree, placeholder) => _QuoteCard(
              quoteBodyStyle: quoteBodyStyle,
              expandByDefault: expandQuotes,
              isShareCard: isShareCard,
              attributes: {
                for (final e in tree.element.attributes.entries)
                  '${e.key}': e.value,
              },
              previewText: _extractQuotePreviewText(tree.element),
              hasMedia:
                  tree.element.querySelector('img, nga_emoticon') != null,
              body: placeholder.isEmpty ? null : placeholder,
              onTap: () => onTapQuote?.call(
                tree.element.attributes['pid'],
                tree.element.attributes['tid'],
              ),
            ),
          ),
        );
      case 'collapse':
        tree.register(
          BuildOp(
            onRenderBlock: (tree, placeholder) => _CollapseCard(
              title: tree.element.attributes['title'],
              child: placeholder,
            ),
          ),
        );
      case 'album':
        tree.register(
          BuildOp(
            onRenderBlock: (tree, placeholder) => _AlbumCard(
              title: tree.element.attributes['title'],
              body: placeholder,
            ),
          ),
        );
      case 'nga_headline':
        tree.register(
          BuildOp(
            onRenderBlock: (tree, placeholder) =>
                _HeadlineCard(body: placeholder),
          ),
        );
      case 'nga_crypt':
        tree.register(
          BuildOp(
            onRenderBlock: (tree, _) {
              final attrs = tree.element.attributes;
              return _CryptCard(
                cipher: NgaCrypt.fromHex(attrs['data'] ?? ''),
                authorId: int.tryParse(attrs['author'] ?? ''),
                tid: int.tryParse(attrs['tid'] ?? ''),
                pid: int.tryParse(attrs['pid'] ?? ''),
                postDateTimestamp: int.tryParse(attrs['date'] ?? ''),
              );
            },
          ),
        );
      case 'nga_dict':
        tree.register(
          BuildOp.inline(
            onRenderInlineBlock: (tree, child) {
              final term = (tree.element.attributes['term'] ?? '').trim();
              final def = (tree.element.attributes['definition'] ?? '').trim();
              if (term.isEmpty || def.isEmpty) return child;
              return _DictionaryChip(term: term, definition: def, child: child);
            },
          ),
        );
    }
    super.parse(tree);
  }

  @override
  Widget? buildImage(BuildTree tree, ImageMetadata data) {
    final built = super.buildImage(tree, data);
    final url = data.sources.isEmpty ? null : data.sources.first.url;
    if (built == null || url == null || url.isEmpty) return built;
    return GestureDetector(
      onTap: () => onTapImage(url),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: built,
        ),
      ),
    );
  }
}

String _extractQuotePreviewText(dom.Element element) {
  final buf = StringBuffer();
  void walk(dom.Node node) {
    if (node is dom.Text) {
      buf.write(node.text);
      return;
    }
    if (node is dom.Element) {
      switch (node.localName) {
        case 'br':
          buf.write('\n');
          return;
        case 'nga_emoticon':
          buf.write('[表情]');
          return;
        case 'img':
          buf.write('[图片]');
          return;
        case 'p':
        case 'div':
        case 'li':
          if (buf.isNotEmpty && !buf.toString().endsWith('\n')) {
            buf.write('\n');
          }
          for (final c in node.nodes) {
            walk(c);
          }
          if (!buf.toString().endsWith('\n')) buf.write('\n');
          return;
      }
      for (final c in node.nodes) {
        walk(c);
      }
    }
  }

  for (final child in element.nodes) {
    walk(child);
  }
  return buf.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

class _QuoteCard extends StatefulWidget {
  const _QuoteCard({
    required this.quoteBodyStyle,
    required this.attributes,
    required this.previewText,
    required this.hasMedia,
    this.expandByDefault = false,
    this.isShareCard = false,
    this.body,
    required this.onTap,
  });

  final TextStyle quoteBodyStyle;
  final Map<String, String> attributes;
  final String previewText;
  final bool hasMedia;
  final bool expandByDefault;
  final bool isShareCard;
  final Widget? body;
  final VoidCallback onTap;

  @override
  State<_QuoteCard> createState() => _QuoteCardState();
}

class _QuoteCardState extends State<_QuoteCard> {
  static const int _collapsedMaxLines = 3;
  bool _expanded = false;
  (String, TextStyle, double, TextScaler)? _measureKey;
  bool _cachedExceeds = false;

  bool _exceedsCollapsedLines(
    String text,
    TextStyle style,
    double maxWidth,
    TextScaler textScaler,
  ) {
    if (text.isEmpty || maxWidth <= 0) return false;
    final key = (text, style, maxWidth, textScaler);
    if (_measureKey == key) return _cachedExceeds;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: _collapsedMaxLines,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);
    final exceeds = painter.didExceedMaxLines;
    painter.dispose();
    _measureKey = key;
    _cachedExceeds = exceeds;
    return exceeds;
  }

  @override
  Widget build(BuildContext context) {
    // 纯文本快路径：不含任何标签或 HTML 实体时跳过 HtmlWidget / DOM 构建。
    if (!html.contains('<') && !html.contains('&')) {
      final plain = Text(html, style: textStyle);
      if (isShareCard || !wrapSelectionArea) return plain;
      return SelectionArea(child: plain);
    }

    final scheme = Theme.of(context).colorScheme;
    final rawAuthor = (widget.attributes['author'] ?? '').trim();
    final author = rawAuthor.startsWith('#anony_')
        ? getShowName(rawAuthor)
        : rawAuthor;
    final floor = widget.attributes['floor'];
    final date = (widget.attributes['date'] ?? '').trim();
    final baseBodyStyle = widget.quoteBodyStyle;
    final headerText =
        '回复 ${author.isEmpty ? '' : author}${floor != null ? '($floor)' : ''}${date.isNotEmpty ? ' · $date' : ''}';

    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth =
            (constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0) - 27;
        final needsCollapse =
            !widget.expandByDefault &&
            widget.body != null &&
            _exceedsCollapsedLines(
              widget.previewText,
              baseBodyStyle,
              contentWidth,
              MediaQuery.textScalerOf(context),
            );

        final headerContent = Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
          child: Row(
            children: [
              Icon(
                Icons.format_quote,
                size: 15,
                color: scheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  headerText,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );

        final bodyWidget = widget.body == null
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: (!_expanded && needsCollapse)
                    ? Text(
                        widget.previewText,
                        maxLines: _collapsedMaxLines,
                        overflow: TextOverflow.ellipsis,
                        style: baseBodyStyle,
                      )
                    : widget.body!,
              );

        return Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(10),
            border: Border(
              left: BorderSide(color: scheme.primary, width: 3),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: widget.isShareCard
                        ? headerContent
                        : InkWell(
                            onTap: widget.onTap,
                            child: headerContent,
                          ),
                  ),
                  if (needsCollapse)
                    InkWell(
                      onTap: () => setState(() => _expanded = !_expanded),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        child: Text(
                          _expanded ? '收起' : '展开',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    )
                  else if (!widget.isShareCard)
                    InkWell(
                      onTap: widget.onTap,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 7, 10, 7),
                        child: Icon(
                          Icons.chevron_right,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
              if (bodyWidget != null)
                widget.isShareCard
                    ? bodyWidget
                    : InkWell(
                        onTap: widget.onTap,
                        child: bodyWidget,
                      ),
            ],
          ),
        );
      },
    );
  }
}

class _CollapseCard extends StatefulWidget {
  const _CollapseCard({this.title, required this.child});
  final String? title;
  final Widget child;

  @override
  State<_CollapseCard> createState() => _CollapseCardState();
}

class _CollapseCardState extends State<_CollapseCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    // 纯文本快路径：不含任何标签或 HTML 实体时跳过 HtmlWidget / DOM 构建。
    if (!html.contains('<') && !html.contains('&')) {
      final plain = Text(html, style: textStyle);
      if (isShareCard || !wrapSelectionArea) return plain;
      return SelectionArea(child: plain);
    }

    final scheme = Theme.of(context).colorScheme;
    final title = widget.title?.trim() ?? '';
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title.isEmpty
                          ? (_expanded ? '点击收起折叠内容' : '点击展开折叠内容')
                          : '${_expanded ? '收起' : '展开'}：$title',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: widget.child,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({this.title, required this.body});
  final String? title;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    // 纯文本快路径：不含任何标签或 HTML 实体时跳过 HtmlWidget / DOM 构建。
    if (!html.contains('<') && !html.contains('&')) {
      final plain = Text(html, style: textStyle);
      if (isShareCard || !wrapSelectionArea) return plain;
      return SelectionArea(child: plain);
    }

    final scheme = Theme.of(context).colorScheme;
    final text = (title ?? '').trim();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.photo_library_outlined, size: 16, color: scheme.primary),
              const SizedBox(width: 6),
              Text(
                text.isEmpty ? '相册' : text,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ],
          ),
          const SizedBox(height: 8),
          body,
        ],
      ),
    );
  }
}

class _HeadlineCard extends StatelessWidget {
  const _HeadlineCard({required this.body});
  final Widget body;

  @override
  Widget build(BuildContext context) {
    // 纯文本快路径：不含任何标签或 HTML 实体时跳过 HtmlWidget / DOM 构建。
    if (!html.contains('<') && !html.contains('&')) {
      final plain = Text(html, style: textStyle);
      if (isShareCard || !wrapSelectionArea) return plain;
      return SelectionArea(child: plain);
    }

    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.newspaper, size: 16, color: scheme.primary),
              const SizedBox(width: 6),
              Text('头条', style: Theme.of(context).textTheme.labelMedium),
            ],
          ),
          const SizedBox(height: 8),
          body,
        ],
      ),
    );
  }
}

class _CryptCard extends StatefulWidget {
  const _CryptCard({
    required this.cipher,
    this.authorId,
    this.tid,
    this.pid,
    this.postDateTimestamp,
  });

  final String? cipher;
  final int? authorId;
  final int? tid;
  final int? pid;
  final int? postDateTimestamp;

  @override
  State<_CryptCard> createState() => _CryptCardState();
}

class _CryptCardState extends State<_CryptCard> {
  final _ctrl = TextEditingController();
  String? _decryptedHtml;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _decrypt() {
    if (widget.cipher == null) return;
    final plain = NgaCrypt.decrypt(_ctrl.text, widget.cipher!);
    if (plain == null) return;
    setState(() {
      _decryptedHtml = NgaContentParser.parse(
        plain,
        authorId: widget.authorId,
        tid: widget.tid,
        pid: widget.pid,
        postDateTimestamp: widget.postDateTimestamp,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    // 纯文本快路径：不含任何标签或 HTML 实体时跳过 HtmlWidget / DOM 构建。
    if (!html.contains('<') && !html.contains('&')) {
      final plain = Text(html, style: textStyle);
      if (isShareCard || !wrapSelectionArea) return plain;
      return SelectionArea(child: plain);
    }

    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: widget.cipher == null
          ? const Text('无法识别的加密内容')
          : _decryptedHtml != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NgaHtml(_decryptedHtml!),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => setState(() => _decryptedHtml = null),
                    child: const Text('重新输入密码'),
                  ),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: '输入密码查看加密内容',
                      prefixIcon: Icon(Icons.lock_outline, size: 18),
                    ),
                    onSubmitted: (_) => _decrypt(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _decrypt,
                  child: const Text('解密'),
                ),
              ],
            ),
    );
  }
}

class _DictionaryChip extends StatelessWidget {
  const _DictionaryChip({
    required this.term,
    required this.definition,
    required this.child,
  });

  final String term;
  final String definition;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(term),
            content: SingleChildScrollView(child: NgaHtml(definition)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('关闭'),
              ),
            ],
          ),
        );
      },
      child: child,
    );
  }
}
