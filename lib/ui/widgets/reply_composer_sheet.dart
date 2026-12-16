import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/bbcode_editor_utils.dart';
import '../../providers/app_providers.dart';
import 'emoticon_picker.dart';
import 'nga_html_view.dart';

/// 轻量回复面板持有的单层引用上下文（不直接塞进输入框）。
class ReplyQuoteContext {
  const ReplyQuoteContext({
    required this.pid,
    required this.tid,
    required this.authorName,
    required this.rawAuthorName,
    required this.snippet,
    this.authorId,
    this.lou,
  });

  final int pid;
  final int tid;
  final String authorName;
  final String rawAuthorName;
  final String snippet;
  final int? authorId;
  final int? lou;

  /// 用于展示在输入框上方单行引用条的紧凑摘要。
  String get summaryLine {
    final collapsed = snippet.trim().replaceAll(RegExp(r'\s+'), ' ');
    final floorPrefix = lou != null ? '#$lou ' : '';
    if (collapsed.isEmpty) {
      return '回复 $floorPrefix$authorName';
    }
    return '回复 $floorPrefix$authorName：$collapsed';
  }

  /// 发送时拼接到正文前的 NGA 标准引用 UBB。
  String buildQuotePrefix({bool includeBody = true}) {
    final uidPart = rawAuthorName.startsWith('#anony_')
        ? '[uid]$rawAuthorName[/uid][color=gray](${lou ?? 0}楼)[/color]'
        : authorId != null
        ? '[uid=$authorId]${rawAuthorName.isEmpty ? '$authorId' : rawAuthorName}[/uid]'
        : '[b]匿名用户[/b]';
    final cleanSnippet = snippet.trim();
    if (includeBody && cleanSnippet.isNotEmpty) {
      return '[quote][pid=$pid,$tid,1]Reply[/pid] [b]Post by $uidPart:[/b]\n$cleanSnippet[/quote]\n';
    }
    return '[b]Reply to [pid=$pid,$tid,1]Reply[/pid] Post by $uidPart[/b]\n';
  }
}

/// 弹出轻量贴底回复面板；发送成功返回 `true`。
Future<bool?> showReplyComposerSheet({
  required BuildContext context,
  required int fid,
  required int tid,
  ReplyQuoteContext? quote,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => ReplyComposerSheet(
      fid: fid,
      tid: tid,
      quote: quote,
    ),
  );
}

/// 轻量贴底回复面板：打开即可直接打字，引用展示为单行条，标题与高级选项默认收纳。
class ReplyComposerSheet extends ConsumerStatefulWidget {
  const ReplyComposerSheet({
    super.key,
    required this.fid,
    required this.tid,
    this.quote,
  });

  final int fid;
  final int tid;
  final ReplyQuoteContext? quote;

  @override
  ConsumerState<ReplyComposerSheet> createState() => _ReplyComposerSheetState();
}

class _ReplyComposerSheetState extends ConsumerState<ReplyComposerSheet> {
  final TextEditingController _contentCtrl = TextEditingController();
  final TextEditingController _subjectCtrl = TextEditingController();
  final FocusNode _contentFocus = FocusNode();

  ReplyQuoteContext? _activeQuote;
  bool _includeQuoteBody = true;
  bool _isAnonymous = false;
  bool _showAdvanced = false;
  bool _showEmoticons = false;
  bool _previewMode = false;
  bool _submitting = false;
  bool _uploading = false;
  String? _inlineError;

  final List<String> _attachments = [];
  final List<String> _attachmentsCheck = [];

  @override
  void initState() {
    super.initState();
    _activeQuote = widget.quote;
    _contentFocus.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _contentFocus.removeListener(_onFocusChange);
    _contentFocus.dispose();
    _contentCtrl.dispose();
    _subjectCtrl.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (_contentFocus.hasFocus && _showEmoticons) {
      setState(() => _showEmoticons = false);
    }
  }

  String _buildFinalContent() {
    final body = _contentCtrl.text.trim();
    final quote = _activeQuote;
    if (quote == null) return body;
    return '${quote.buildQuotePrefix(includeBody: _includeQuoteBody)}$body';
  }

  void _wrapTag(String openTag, String closeTag, {String placeholder = ''}) {
    _contentCtrl.value = wrapSelectionWithTag(
      _contentCtrl.value,
      openTag,
      closeTag,
      placeholder: placeholder,
    );
  }

  Future<void> _pickAndUploadImage() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    setState(() {
      _uploading = true;
      _inlineError = null;
    });
    try {
      final repo = ref.read(topicRepositoryProvider);
      final authCode = await repo.getAuthCode(
        widget.fid,
        widget.tid,
        'reply',
      );
      final res = await repo.uploadAttachment(widget.fid, authCode, file.path);
      final url = res['url']?.toString();
      final att = res['attachments']?.toString();
      final attCheck = res['attachments_check']?.toString();
      if (att != null && att.isNotEmpty) _attachments.add(att);
      if (attCheck != null && attCheck.isNotEmpty) {
        _attachmentsCheck.add(attCheck);
      }
      if (url != null && url.isNotEmpty) {
        _contentCtrl.value = insertSnippetAtCursor(
          _contentCtrl.value,
          '\n[img]./$url[/img]\n',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _inlineError = '图片上传失败: $e');
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _toggleEmoticons() {
    if (_showEmoticons) {
      setState(() => _showEmoticons = false);
      _contentFocus.requestFocus();
    } else {
      _contentFocus.unfocus();
      setState(() {
        _previewMode = false;
        _showEmoticons = true;
      });
    }
  }

  Future<void> _openCollapseDialog() async {
    final title = await showDialog<String>(
      context: context,
      builder: (_) => const _ReplyCollapseInputDialog(),
    );
    if (title == null || !mounted) return;
    _wrapTag(buildCollapseOpenTag(title), '[/collapse]');
  }

  Future<void> _openColorPicker() async {
    const options = <(String, String, Color)>[
      ('红', 'red', Colors.red),
      ('蓝', 'blue', Colors.blue),
      ('绿', 'green', Colors.green),
      ('橙', 'orange', Colors.orange),
      ('紫', 'purple', Colors.purple),
      ('灰', 'gray', Colors.grey),
    ];
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('文字颜色'),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, value, color) in options)
              OutlinedButton.icon(
                icon: Icon(Icons.circle, color: color, size: 16),
                label: Text(label),
                onPressed: () => Navigator.of(ctx).pop(value),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (code == null || !mounted) return;
    _wrapTag('[color=$code]', '[/color]');
  }

  Future<void> _openLinkDialog() async {
    final snippet = await showDialog<String>(
      context: context,
      builder: (_) => const _ReplyLinkInputDialog(),
    );
    if (snippet == null || !mounted) return;
    _contentCtrl.value = insertSnippetAtCursor(_contentCtrl.value, snippet);
  }

  Future<void> _submit() async {
    var account = ref.read(accountProvider).value?.activeUser;
    if (account == null) {
      try {
        account = (await ref.read(accountProvider.future)).activeUser;
      } catch (_) {}
    }
    if (!mounted) return;
    if (account == null) {
      setState(() => _inlineError = '请先登录后再发表回复');
      return;
    }
    if (_contentCtrl.text.trim().isEmpty) {
      setState(() => _inlineError = '请输入回复内容');
      return;
    }

    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    setState(() {
      _submitting = true;
      _inlineError = null;
    });
    try {
      final msg = await ref.read(topicRepositoryProvider).createReply(
            tid: widget.tid,
            fid: widget.fid,
            subject: _subjectCtrl.text.trim(),
            content: _buildFinalContent(),
            isAnonymous: _isAnonymous,
            attachments: _attachments.join('\t'),
            attachmentsCheck: _attachmentsCheck.join('\t'),
          );
      if (mounted) {
        navigator.pop(true);
      }
      messenger?.showSnackBar(
        SnackBar(content: Text(msg.isEmpty ? '回复成功' : msg)),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _inlineError = '提交失败: $e');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final hasTitle = _subjectCtrl.text.trim().isNotEmpty;
    final hasActiveAdvanced = _showAdvanced || _isAnonymous || hasTitle;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_activeQuote != null)
                _QuoteStrip(
                  summaryLine: _activeQuote!.summaryLine,
                  onClear: () => setState(() => _activeQuote = null),
                ),
              if (_previewMode)
                _buildPreviewCard(scheme, textTheme)
              else
                TextField(
                  controller: _contentCtrl,
                  focusNode: _contentFocus,
                  autofocus: true,
                  minLines: 2,
                  maxLines: 6,
                  keyboardType: TextInputType.multiline,
                  onChanged: (_) {
                    if (_inlineError != null) {
                      setState(() => _inlineError = null);
                    }
                  },
                  decoration: InputDecoration(
                    hintText: _activeQuote != null
                        ? '回复 ${_activeQuote!.authorName}...'
                        : '写下你的回复...',
                    filled: true,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
              if (_inlineError != null) ...[
                const SizedBox(height: 6),
                Text(
                  _inlineError!,
                  style: textTheme.bodySmall?.copyWith(color: scheme.error),
                ),
              ],
              if (_showAdvanced) ...[
                const SizedBox(height: 10),
                _buildAdvancedPanel(scheme),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  IconButton(
                    tooltip: '图片',
                    visualDensity: VisualDensity.compact,
                    onPressed: _uploading ? null : _pickAndUploadImage,
                    icon: _uploading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.image_outlined, size: 22),
                  ),
                  IconButton(
                    tooltip: '表情',
                    visualDensity: VisualDensity.compact,
                    onPressed: _toggleEmoticons,
                    icon: Icon(
                      Icons.emoji_emotions_outlined,
                      size: 22,
                      color: _showEmoticons ? scheme.primary : null,
                    ),
                  ),
                  IconButton(
                    tooltip: '标题与更多选项',
                    visualDensity: VisualDensity.compact,
                    onPressed: () =>
                        setState(() => _showAdvanced = !_showAdvanced),
                    icon: Icon(
                      _showAdvanced ? Icons.expand_less : Icons.tune_outlined,
                      size: 22,
                      color: hasActiveAdvanced ? scheme.primary : null,
                    ),
                  ),
                  if (!_showAdvanced && _isAnonymous) ...[
                    const SizedBox(width: 4),
                    _MiniStatusBadge(label: '匿名', scheme: scheme),
                  ],
                  if (!_showAdvanced && hasTitle) ...[
                    const SizedBox(width: 4),
                    _MiniStatusBadge(label: '含标题', scheme: scheme),
                  ],
                  const Spacer(),
                  FilledButton(
                    onPressed: _submitting ? null : _submit,
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('发送'),
                  ),
                ],
              ),
              if (_showEmoticons) ...[
                const SizedBox(height: 6),
                const Divider(height: 1),
                SizedBox(
                  height: 240,
                  child: EmoticonPickerSheet(
                    onSelected: (code) {
                      _contentCtrl.value = insertSnippetAtCursor(
                        _contentCtrl.value,
                        code,
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreviewCard(ColorScheme scheme, TextTheme textTheme) {
    final finalContent = _buildFinalContent();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.visibility_outlined,
                size: 16,
                color: scheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '预览效果',
                  style: textTheme.labelMedium?.copyWith(color: scheme.primary),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _previewMode = false),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('返回编辑'),
              ),
            ],
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
              child: finalContent.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(child: Text('暂无内容')),
                    )
                  : NgaHtmlContentView(content: finalContent),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdvancedPanel(ColorScheme scheme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _subjectCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: '回复标题（可选）',
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilterChip(
                label: const Text('匿名发布'),
                selected: _isAnonymous,
                visualDensity: VisualDensity.compact,
                onSelected: (v) => setState(() => _isAnonymous = v),
              ),
              if (_activeQuote != null && _activeQuote!.snippet.isNotEmpty)
                FilterChip(
                  label: const Text('引用原文'),
                  selected: _includeQuoteBody,
                  visualDensity: VisualDensity.compact,
                  onSelected: (v) => setState(() => _includeQuoteBody = v),
                ),
              FilterChip(
                label: const Text('预览'),
                selected: _previewMode,
                visualDensity: VisualDensity.compact,
                onSelected: (v) {
                  if (v) _contentFocus.unfocus();
                  setState(() {
                    _previewMode = v;
                    if (v) _showEmoticons = false;
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 40,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _bbIcon('加粗', Icons.format_bold, () => _wrapTag('[b]', '[/b]')),
                  _bbIcon(
                    '删除线',
                    Icons.strikethrough_s,
                    () => _wrapTag('[del]', '[/del]'),
                  ),
                  _bbIcon(
                    '引用',
                    Icons.format_quote,
                    () => _wrapTag('[quote]', '[/quote]'),
                  ),
                  _bbIcon('折叠', Icons.unfold_less, _openCollapseDialog),
                  _bbIcon(
                    '涂黑防剧透',
                    Icons.visibility_off_outlined,
                    () => _wrapTag('[h]', '[/h]'),
                  ),
                  _bbIcon(
                    '文字颜色',
                    Icons.format_color_text,
                    _openColorPicker,
                  ),
                  _bbIcon('超链接', Icons.link, _openLinkDialog),
                  _bbIcon(
                    '斜体',
                    Icons.format_italic,
                    () => _wrapTag('[i]', '[/i]'),
                  ),
                  _bbIcon(
                    '下划线',
                    Icons.format_underlined,
                    () => _wrapTag('[u]', '[/u]'),
                  ),
                  _bbIcon(
                    '代码块',
                    Icons.code,
                    () => _wrapTag('[code]', '[/code]'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bbIcon(String tooltip, IconData icon, VoidCallback onPressed) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
      icon: Icon(icon, size: 19),
    );
  }
}

class _QuoteStrip extends StatelessWidget {
  const _QuoteStrip({required this.summaryLine, required this.onClear});

  final String summaryLine;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: scheme.primary, width: 3)),
      ),
      child: Row(
        children: [
          Icon(Icons.format_quote, size: 15, color: scheme.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              summaryLine,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          IconButton(
            tooltip: '取消引用',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: onClear,
            icon: Icon(Icons.close, size: 16, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _MiniStatusBadge extends StatelessWidget {
  const _MiniStatusBadge({required this.label, required this.scheme});

  final String label;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: scheme.onPrimaryContainer,
          fontSize: 11,
        ),
      ),
    );
  }
}

class _ReplyCollapseInputDialog extends StatefulWidget {
  const _ReplyCollapseInputDialog();

  @override
  State<_ReplyCollapseInputDialog> createState() =>
      _ReplyCollapseInputDialogState();
}

class _ReplyCollapseInputDialogState extends State<_ReplyCollapseInputDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('插入折叠块'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(hintText: '折叠块标题（留空则无标题）'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _ReplyLinkInputDialog extends StatefulWidget {
  const _ReplyLinkInputDialog();

  @override
  State<_ReplyLinkInputDialog> createState() => _ReplyLinkInputDialogState();
}

class _ReplyLinkInputDialogState extends State<_ReplyLinkInputDialog> {
  final _urlCtrl = TextEditingController();
  final _labelCtrl = TextEditingController();

  @override
  void dispose() {
    _urlCtrl.dispose();
    _labelCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('插入超链接'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _urlCtrl,
            autofocus: true,
            decoration: const InputDecoration(hintText: '链接地址 https://...'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _labelCtrl,
            decoration: const InputDecoration(hintText: '显示文字（可选）'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final snippet = buildLinkBbCode(
              _urlCtrl.text,
              label: _labelCtrl.text,
            );
            if (snippet.isEmpty) return;
            Navigator.of(context).pop(snippet);
          },
          child: const Text('插入'),
        ),
      ],
    );
  }
}
