import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/dom.dart' as dom;
import 'package:material_ui/material_ui.dart';

import '../../core/name_utils.dart';
import '../../core/nga_crypt.dart';
import '../../parser/content_parser.dart';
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
  final NgaLinkHandler? onTapLink;
  final void Function(String? pid, String? tid)? onTapQuote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final html = isComment
        ? NgaContentParser.parseComment(
            content,
            authorId: authorId,
            tid: tid,
            pid: pid,
            postDateTimestamp: postDateTimestamp,
            baseUrl: settings.baseUrlPreset.url,
          )
        : NgaContentParser.parse(
            content,
            authorId: authorId,
            tid: tid,
            pid: pid,
            postDateTimestamp: postDateTimestamp,
            quoteBodyByPid: quoteBodyByPid,
            baseUrl: settings.baseUrlPreset.url,
          );

    return NgaHtml(
      html,
      textStyle: TextStyle(
        fontSize: (isComment ? 13.5 : 15.0) * settings.fontScale,
        height: settings.lineHeight,
        color: Theme.of(context).colorScheme.onSurface,
      ),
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
    this.onTapLink,
    this.onTapQuote,
  });

  final String html;
  final TextStyle? textStyle;
  final NgaLinkHandler? onTapLink;
  final void Function(String? pid, String? tid)? onTapQuote;

  static String _cssColor(Color color) {
    int ch(double v) => (v * 255).round().clamp(0, 255);
    return 'rgba(${ch(color.r)}, ${ch(color.g)}, ${ch(color.b)}, ${color.a.toStringAsFixed(3)})';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primaryCss = _cssColor(scheme.primary);
    final borderCss = '1px solid ${_cssColor(scheme.outlineVariant)}';

    return HtmlWidget(
      html,
      textStyle: textStyle,
      buildAsync: false,
      factoryBuilder: () => _NgaWidgetFactory(
        onTapQuote: onTapQuote,
        onTapImage: (url) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => PhotoPreviewPage(imageUrl: url)),
          );
        },
      ),
      customWidgetBuilder: _buildInlineCustomWidget,
      customStylesBuilder: (element) {
        switch (element.localName) {
          case 'a':
            return {'color': primaryCss};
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
  return InlineCustomWidget(
    child: _EmoticonBaseline(
      descent: descent,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: CachedNetworkImage(
          imageUrl: src,
          height: height,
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
  _NgaWidgetFactory({this.onTapQuote, required this.onTapImage});

  final void Function(String? pid, String? tid)? onTapQuote;
  final void Function(String url) onTapImage;

  @override
  void parse(BuildTree tree) {
    switch (tree.element.localName) {
      case 'nga_quote':
        tree.register(
          BuildOp(
            onRenderBlock: (tree, placeholder) => _QuoteCard(
              attributes: {
                for (final e in tree.element.attributes.entries)
                  '${e.key}': e.value,
              },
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

class _QuoteCard extends StatefulWidget {
  const _QuoteCard({
    required this.attributes,
    this.body,
    required this.onTap,
  });

  final Map<String, String> attributes;
  final Widget? body;
  final VoidCallback onTap;

  @override
  State<_QuoteCard> createState() => _QuoteCardState();
}

class _QuoteCardState extends State<_QuoteCard> {
  static const double _collapsedMaxHeight = 76.0;
  bool _expanded = false;
  double? _measuredHeight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rawAuthor = (widget.attributes['author'] ?? '').trim();
    final author = rawAuthor.startsWith('#anony_')
        ? getShowName(rawAuthor)
        : rawAuthor;
    final floor = widget.attributes['floor'];
    final date = (widget.attributes['date'] ?? '').trim();
    final needsCollapse =
        _measuredHeight != null && _measuredHeight! > _collapsedMaxHeight + 8;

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
          InkWell(
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                children: [
                  Icon(Icons.format_quote, size: 15, color: scheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '回复 ${author.isEmpty ? '' : author}${floor != null ? '($floor)' : ''}${date.isNotEmpty ? ' · $date' : ''}',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (widget.body != null) ...[
            Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.4)),
            InkWell(
              onTap: widget.onTap,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  12,
                  8,
                  12,
                  needsCollapse ? 4 : 10,
                ),
                child: Stack(
                  children: [
                    SizedBox(
                      height: (!_expanded && needsCollapse)
                          ? _collapsedMaxHeight
                          : null,
                      child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: _MeasureHeight(
                          onHeight: (h) {
                            if (_measuredHeight != h && mounted) {
                              setState(() => _measuredHeight = h);
                            }
                          },
                          child: widget.body!,
                        ),
                      ),
                    ),
                    if (!_expanded && needsCollapse)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 22,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  scheme.surfaceContainerHigh.withValues(alpha: 0),
                                  scheme.surfaceContainerHigh.withValues(alpha: 0.92),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (needsCollapse)
              InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 16,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _expanded ? '收起' : '展开',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _MeasureHeight extends SingleChildRenderObjectWidget {
  const _MeasureHeight({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasureHeight(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMeasureHeight renderObject,
  ) {
    renderObject.onHeight = onHeight;
  }
}

class _RenderMeasureHeight extends RenderProxyBox {
  _RenderMeasureHeight(this.onHeight);

  ValueChanged<double> onHeight;
  double? _lastHeight;

  @override
  void performLayout() {
    super.performLayout();
    final h = child?.size.height ?? size.height;
    if (_lastHeight != h) {
      _lastHeight = h;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onHeight(h);
      });
    }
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
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: widget.child,
            ),
            crossFadeState: _expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 220),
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
