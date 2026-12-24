import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/hupu/hupu_models.dart';
import '../../../data/hupu/hupu_parser.dart';
import '../../../providers/app_providers.dart';
import '../../widgets/error_retry_view.dart';
import '../../widgets/nga_html_view.dart';

/// 虎扑帖子详情页（免登录只读浏览：主贴 + 亮评区 + 回复分页 + 长按选字与一键复制）。
class HupuTopicDetailPage extends ConsumerStatefulWidget {
  const HupuTopicDetailPage({
    super.key,
    required this.tid,
    this.initialTitle,
    this.boardName,
    this.embedded = false,
    this.onClose,
  });

  final String tid;
  final String? initialTitle;
  final String? boardName;
  final bool embedded;
  final VoidCallback? onClose;

  @override
  ConsumerState<HupuTopicDetailPage> createState() =>
      _HupuTopicDetailPageState();
}

class _HupuTopicDetailPageState extends ConsumerState<HupuTopicDetailPage> {
  final ScrollController _scrollCtrl = ScrollController();

  HupuTopicDetail? _detail;
  List<HupuReply> _replies = const [];
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  Object? _loadMoreError;
  int _page = 1;
  int _maxPage = 1;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _load(page: 1, reset: true);
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loading || _loadingMore || _loadMoreError != null) return;
    if (_page >= _maxPage) return;
    if (!_scrollCtrl.hasClients) return;
    if (_scrollCtrl.position.extentAfter < 360) {
      _load(page: _page + 1, reset: false);
    }
  }

  Future<void> _load({required int page, required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _loadMoreError = null;
      });
    } else {
      setState(() {
        _loadingMore = true;
        _loadMoreError = null;
      });
    }

    try {
      final data = await ref
          .read(hupuRepositoryProvider)
          .fetchTopicDetail(widget.tid, page: page);
      if (!mounted) return;
      setState(() {
        if (reset || _detail == null) {
          _detail = data;
          _replies = List<HupuReply>.of(data.replies);
        } else {
          final seen = {for (final r in _replies) r.pid};
          final appended = [
            ..._replies,
            for (final r in data.replies)
              if (seen.add(r.pid)) r,
          ];
          _replies = appended;
        }
        _page = page;
        _maxPage = data.maxPage < page ? page : data.maxPage;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (reset) {
          _error = e;
          _loading = false;
        } else {
          _loadMoreError = e;
          _loadingMore = false;
        }
      });
    }
  }

  Future<void> _copyText(String text, {String label = '已复制内容'}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('没有可复制的文本内容')),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: trimmed));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(label)),
    );
  }

  Future<void> _openExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final fontSettings = ref.watch(
      settingsProvider.select((s) => (s.fontScale, s.lineHeight)),
    );
    final title = _detail?.title ?? widget.initialTitle ?? '虎扑帖子';
    final boardName = _detail?.boardName ?? widget.boardName;

    return Scaffold(
      appBar: AppBar(
        leading: widget.embedded && widget.onClose != null
            ? IconButton(
                tooltip: '关闭详情',
                onPressed: widget.onClose,
                icon: const Icon(Icons.close),
              )
            : null,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              boardName != null && boardName.isNotEmpty
                  ? '虎扑 · $boardName'
                  : '虎扑帖子',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (_detail != null)
              Text(
                '${_detail!.repliesCount} 回复 · 第 $_page/$_maxPage 页',
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        actions: [
          if (_detail != null)
            IconButton(
              tooltip: '复制主贴正文',
              onPressed: () {
                final plain = HupuParser.extractPlainText(_detail!.contentHtml);
                final full = plain.isEmpty
                    ? _detail!.title
                    : '${_detail!.title}\n\n$plain';
                _copyText(full, label: '已复制主贴正文');
              },
              icon: const Icon(Icons.copy_outlined),
            ),
          IconButton(
            tooltip: '在浏览器中打开',
            onPressed: () => _openExternalUrl(
              _detail?.resolvedWebUrl ??
                  'https://bbs.hupu.com/${widget.tid}.html',
            ),
            icon: const Icon(Icons.open_in_new),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _detail == null
          ? ErrorRetryView(
              error: _error!,
              onRetry: () => _load(page: 1, reset: true),
            )
          : RefreshIndicator(
              onRefresh: () => _load(page: 1, reset: true),
              child: CustomScrollView(
                controller: _scrollCtrl,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  // 主贴卡片
                  SliverToBoxAdapter(
                    child: _buildOpCard(
                      context,
                      _detail!,
                      title: title,
                      fontScale: fontSettings.$1,
                      lineHeight: fontSettings.$2,
                    ),
                  ),

                  // 亮评区
                  if (_detail!.lights.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                        child: Row(
                          children: [
                            Icon(
                              Icons.lightbulb_outline,
                              size: 18,
                              color: scheme.tertiary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '亮了 (${_detail!.lights.length})',
                              style: textTheme.titleSmall?.copyWith(
                                color: scheme.tertiary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverList.builder(
                      itemCount: _detail!.lights.length,
                      itemBuilder: (context, index) => _HupuReplyCard(
                        reply: _detail!.lights[index],
                        isLight: true,
                        fontScale: fontSettings.$1,
                        lineHeight: fontSettings.$2,
                        onCopy: (text) =>
                            _copyText(text, label: '已复制亮评内容'),
                        onTapLink: _openExternalUrl,
                      ),
                    ),
                  ],

                  // 全部回复区
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                      child: Text(
                        '全部回复 (${_replies.length})',
                        style: textTheme.titleSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  if (_replies.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: Center(
                          child: Text(
                            '暂无更多回复',
                            style: textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    SliverList.builder(
                      itemCount: _replies.length,
                      itemBuilder: (context, index) => _HupuReplyCard(
                        reply: _replies[index],
                        isLight: false,
                        fontScale: fontSettings.$1,
                        lineHeight: fontSettings.$2,
                        onCopy: (text) =>
                            _copyText(text, label: '已复制楼层内容'),
                        onTapLink: _openExternalUrl,
                      ),
                    ),

                  // 底部加载更多状态
                  SliverToBoxAdapter(
                    child: _buildFooter(scheme),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildOpCard(
    BuildContext context,
    HupuTopicDetail detail, {
    required String title,
    required double fontScale,
    required double lineHeight,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              title,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _HupuAvatar(url: detail.authorAvatar, name: detail.author),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              detail.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '楼主',
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (detail.timeText != null &&
                              detail.timeText!.isNotEmpty)
                            detail.timeText!,
                          if (detail.ipLocation != null &&
                              detail.ipLocation!.isNotEmpty)
                            'IP 属地：${detail.ipLocation}',
                        ].join(' · '),
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (detail.contentHtml.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1),
              ),
              NgaHtml(
                detail.contentHtml,
                textStyle: TextStyle(
                  fontSize: 15.0 * fontScale,
                  height: lineHeight,
                  color: scheme.onSurface,
                ),
                onTapLink: _openExternalUrl,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(ColorScheme scheme) {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }
    if (_loadMoreError != null) {
      return InkWell(
        onTap: () => _load(page: _page + 1, reset: false),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: Text(
              '加载下一页失败，点击重试',
              style: TextStyle(color: scheme.error, fontSize: 13),
            ),
          ),
        ),
      );
    }
    if (_page < _maxPage) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: FilledButton.tonal(
            onPressed: () => _load(page: _page + 1, reset: false),
            child: Text('加载第 ${_page + 1} 页'),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Text(
          '已经到底啦',
          style: TextStyle(color: scheme.outline, fontSize: 12),
        ),
      ),
    );
  }
}

class _HupuReplyCard extends StatelessWidget {
  const _HupuReplyCard({
    required this.reply,
    required this.isLight,
    required this.fontScale,
    required this.lineHeight,
    required this.onCopy,
    required this.onTapLink,
  });

  final HupuReply reply;
  final bool isLight;
  final double fontScale;
  final double lineHeight;
  final ValueChanged<String> onCopy;
  final ValueChanged<String> onTapLink;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      color: isLight
          ? scheme.tertiaryContainer.withValues(alpha: 0.25)
          : scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _HupuAvatar(url: reply.authorAvatar, name: reply.author),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              reply.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (reply.isOp) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                '楼主',
                                style: textTheme.labelSmall?.copyWith(
                                  fontSize: 10.5,
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Text(
                        [
                          if (reply.floor != null) '#${reply.floor}',
                          if (reply.timeText != null &&
                              reply.timeText!.isNotEmpty)
                            reply.timeText!,
                          if (reply.ipLocation != null &&
                              reply.ipLocation!.isNotEmpty)
                            reply.ipLocation!,
                        ].join(' · '),
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (reply.lights > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isLight
                          ? scheme.tertiaryContainer
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.lightbulb_outline,
                          size: 13,
                          color: isLight
                              ? scheme.onTertiaryContainer
                              : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '${reply.lights}',
                          style: textTheme.labelSmall?.copyWith(
                            color: isLight
                                ? scheme.onTertiaryContainer
                                : scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                PopupMenuButton<String>(
                  tooltip: '更多操作',
                  icon: Icon(
                    Icons.more_vert,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                  onSelected: (value) {
                    if (value == 'copy') {
                      onCopy(HupuParser.extractPlainText(reply.contentHtml));
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'copy',
                      child: Row(
                        children: [
                          Icon(Icons.copy_outlined, size: 18),
                          SizedBox(width: 10),
                          Text('复制内容'),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (reply.quoteContentHtml != null &&
                reply.quoteContentHtml!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                  border: Border(
                    left: BorderSide(color: scheme.primary, width: 3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (reply.quoteAuthor != null &&
                        reply.quoteAuthor!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '引用 ${reply.quoteAuthor}：',
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    NgaHtml(
                      reply.quoteContentHtml!,
                      textStyle: TextStyle(
                        fontSize: 13.0 * fontScale,
                        height: lineHeight,
                        color: scheme.onSurfaceVariant,
                      ),
                      onTapLink: onTapLink,
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: NgaHtml(
                reply.contentHtml,
                textStyle: TextStyle(
                  fontSize: 14.5 * fontScale,
                  height: lineHeight,
                  color: scheme.onSurface,
                ),
                onTapLink: onTapLink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HupuAvatar extends StatelessWidget {
  const _HupuAvatar({required this.url, required this.name});

  final String? url;
  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = name.trim().isNotEmpty ? name.trim().substring(0, 1) : '虎';
    if (url == null || url!.isEmpty) {
      return CircleAvatar(
        radius: 16,
        backgroundColor: scheme.secondaryContainer,
        child: Text(
          initial,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: scheme.onSecondaryContainer,
          ),
        ),
      );
    }
    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: url!,
        width: 32,
        height: 32,
        fit: BoxFit.cover,
        errorWidget: (_, _, _) => CircleAvatar(
          radius: 16,
          backgroundColor: scheme.secondaryContainer,
          child: Text(
            initial,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.onSecondaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}
