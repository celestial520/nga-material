import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/bbcode_editor_utils.dart';
import '../../providers/app_providers.dart';
import '../widgets/emoticon_picker.dart';
import '../widgets/nga_html_view.dart';

class PublishPage extends ConsumerStatefulWidget {
  const PublishPage({
    super.key,
    required this.fid,
    this.tid,
    this.initialContent = '',
    this.initialSubject = '',
  });

  final int fid;
  final int? tid;
  final String initialContent;
  final String initialSubject;

  bool get isReply => tid != null;

  @override
  ConsumerState<PublishPage> createState() => _PublishPageState();
}

class _PublishPageState extends ConsumerState<PublishPage> {
  late final TextEditingController _subjectCtrl;
  late final TextEditingController _contentCtrl;
  bool _isAnonymous = false;
  bool _submitting = false;
  bool _uploading = false;
  bool _previewMode = false;
  final List<String> _attachments = [];
  final List<String> _attachmentsCheck = [];

  @override
  void initState() {
    super.initState();
    _subjectCtrl = TextEditingController(text: widget.initialSubject);
    _contentCtrl = TextEditingController(text: widget.initialContent);
  }

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  void _insertText(String snippet, {int? cursorBack}) {
    final text = _contentCtrl.text;
    final sel = _contentCtrl.selection;
    final start = sel.start >= 0 ? sel.start : text.length;
    final end = sel.end >= 0 ? sel.end : text.length;
    final nextText = text.replaceRange(start, end, snippet);
    final nextOffset =
        start + snippet.length - (cursorBack ?? 0).clamp(0, snippet.length);
    _contentCtrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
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
    if (file == null) return;
    setState(() => _uploading = true);
    try {
      final repo = ref.read(topicRepositoryProvider);
      final authCode = await repo.getAuthCode(
        widget.fid,
        widget.tid,
        widget.isReply ? 'reply' : 'new',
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
        _insertText('\n[img]./$url[/img]\n');
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('图片上传成功')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('图片上传失败: $e')));
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _openEmoticons() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => EmoticonPickerSheet(
        onSelected: (code) {
          _insertText(code);
          Navigator.of(ctx).pop();
        },
      ),
    );
  }

  void _openCollapseDialog() {
    final ctrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('插入折叠块'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '折叠块标题（留空则无标题）'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _wrapTag(buildCollapseOpenTag(ctrl.text), '[/collapse]');
            },
            child: const Text('确定'),
          ),
        ],
      ),
    ).whenComplete(ctrl.dispose);
  }

  void _openColorPicker() {
    const options = <(String, String, Color)>[
      ('红', 'red', Colors.red),
      ('蓝', 'blue', Colors.blue),
      ('绿', 'green', Colors.green),
      ('橙', 'orange', Colors.orange),
      ('紫', 'purple', Colors.purple),
      ('灰', 'gray', Colors.grey),
    ];
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('文字颜色', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, code, color) in options)
                    OutlinedButton.icon(
                      icon: Icon(Icons.circle, color: color, size: 18),
                      label: Text(label),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _wrapTag('[color=$code]', '[/color]');
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openLinkDialog() {
    final urlCtrl = TextEditingController();
    final labelCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('插入超链接'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              autofocus: true,
              decoration: const InputDecoration(hintText: '链接地址 https://...'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: labelCtrl,
              decoration: const InputDecoration(hintText: '显示文字（可选）'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final snippet = buildLinkBbCode(
                urlCtrl.text,
                label: labelCtrl.text,
              );
              if (snippet.isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('请输入链接地址')),
                );
                return;
              }
              Navigator.of(ctx).pop();
              _contentCtrl.value = insertSnippetAtCursor(
                _contentCtrl.value,
                snippet,
              );
            },
            child: const Text('插入'),
          ),
        ],
      ),
    ).whenComplete(() {
      urlCtrl.dispose();
      labelCtrl.dispose();
    });
  }

  Future<void> _submit() async {
    final account = ref.read(accountProvider).value?.activeUser;
    if (account == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先登录后再发帖或回复')));
      return;
    }
    final subject = _subjectCtrl.text.trim();
    final content = _contentCtrl.text.trim();
    if (!widget.isReply && subject.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入主题标题')));
      return;
    }
    if (content.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入正文内容')));
      return;
    }

    setState(() => _submitting = true);
    try {
      final repo = ref.read(topicRepositoryProvider);
      final attStr = _attachments.join('\t');
      final checkStr = _attachmentsCheck.join('\t');
      final msg = widget.isReply
          ? await repo.createReply(
              tid: widget.tid!,
              fid: widget.fid,
              subject: subject,
              content: content,
              isAnonymous: _isAnonymous,
              attachments: attStr,
              attachmentsCheck: checkStr,
            )
          : await repo.createTopic(
              fid: widget.fid,
              subject: subject,
              content: content,
              isAnonymous: _isAnonymous,
              attachments: attStr,
              attachmentsCheck: checkStr,
            );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(msg.isEmpty ? '发布成功' : msg)));
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('提交失败: $e')));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _buildPreview() {
    final hasSubject = _subjectCtrl.text.trim().isNotEmpty;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(Icons.visibility_outlined, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '以下为实时渲染预览效果，点右上角铅笔返回编辑',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (hasSubject) ...[
            Text(
              _subjectCtrl.text.trim(),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const Divider(height: 20),
          ],
          if (_contentCtrl.text.trim().isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: Text('暂无正文内容')),
            )
          else
            NgaHtmlContentView(content: _contentCtrl.text),
        ],
      ),
    );
  }

  Widget _toolIconButton({
    required String tooltip,
    required IconData icon,
    VoidCallback? onPressed,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
    );
  }

  Widget _buildToolbar() {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Divider(height: 1),
            SizedBox(
              height: 48,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: '图片',
                      onPressed: _uploading ? null : _pickAndUploadImage,
                      icon: _uploading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.image_outlined),
                    ),
                    _toolIconButton(
                      tooltip: '表情',
                      icon: Icons.emoji_emotions_outlined,
                      onPressed: _openEmoticons,
                    ),
                    _toolIconButton(
                      tooltip: '加粗',
                      icon: Icons.format_bold,
                      onPressed: () => _wrapTag('[b]', '[/b]'),
                    ),
                    _toolIconButton(
                      tooltip: '删除线',
                      icon: Icons.strikethrough_s,
                      onPressed: () => _wrapTag('[del]', '[/del]'),
                    ),
                    _toolIconButton(
                      tooltip: '引用',
                      icon: Icons.format_quote,
                      onPressed: () => _wrapTag('[quote]', '[/quote]'),
                    ),
                    _toolIconButton(
                      tooltip: '折叠',
                      icon: Icons.unfold_less,
                      onPressed: _openCollapseDialog,
                    ),
                    _toolIconButton(
                      tooltip: '涂黑防剧透',
                      icon: Icons.visibility_off_outlined,
                      onPressed: () => _wrapTag('[h]', '[/h]'),
                    ),
                    _toolIconButton(
                      tooltip: '文字颜色',
                      icon: Icons.format_color_text,
                      onPressed: _openColorPicker,
                    ),
                    _toolIconButton(
                      tooltip: '超链接',
                      icon: Icons.link,
                      onPressed: _openLinkDialog,
                    ),
                    _toolIconButton(
                      tooltip: '斜体',
                      icon: Icons.format_italic,
                      onPressed: () => _wrapTag('[i]', '[/i]'),
                    ),
                    _toolIconButton(
                      tooltip: '下划线',
                      icon: Icons.format_underlined,
                      onPressed: () => _wrapTag('[u]', '[/u]'),
                    ),
                    _toolIconButton(
                      tooltip: '代码块',
                      icon: Icons.code,
                      onPressed: () => _wrapTag('[code]', '[/code]'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: Text(widget.isReply ? '发表回复' : '发布新主题'),
        actions: [
          IconButton(
            tooltip: _previewMode ? '返回编辑' : '实时预览',
            icon: Icon(
              _previewMode ? Icons.edit_outlined : Icons.visibility_outlined,
            ),
            onPressed: () {
              FocusScope.of(context).unfocus();
              setState(() => _previewMode = !_previewMode);
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              onPressed: _submitting ? null : _submit,
              icon: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_outlined, size: 18),
              label: const Text('发送'),
            ),
          ),
        ],
      ),
      body: _previewMode
          ? _buildPreview()
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      TextField(
                        controller: _subjectCtrl,
                        decoration: InputDecoration(
                          labelText: widget.isReply ? '回复标题（可选）' : '主题标题',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _contentCtrl,
                        maxLines: 14,
                        minLines: 8,
                        decoration: const InputDecoration(
                          labelText: '正文内容（支持 NGA UBB 标签）',
                          alignLabelWithHint: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        title: const Text('匿名发布'),
                        subtitle: const Text('仅在支持匿名的版块生效'),
                        value: _isAnonymous,
                        onChanged: (v) => setState(() => _isAnonymous = v),
                      ),
                    ],
                  ),
                ),
                _buildToolbar(),
              ],
            ),
    );
  }
}
