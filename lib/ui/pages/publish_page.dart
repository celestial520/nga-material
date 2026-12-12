import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers/app_providers.dart';
import '../widgets/emoticon_picker.dart';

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isReply ? '发表回复' : '发布新主题'),
        actions: [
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
      body: Column(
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
          Material(
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '插入表情',
                    onPressed: _openEmoticons,
                    icon: const Icon(Icons.emoji_emotions_outlined),
                  ),
                  IconButton(
                    tooltip: '上传图片',
                    onPressed: _uploading ? null : _pickAndUploadImage,
                    icon: _uploading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add_photo_alternate_outlined),
                  ),
                  ActionChip(
                    label: const Text('加粗'),
                    onPressed: () => _insertText('[b][/b]', cursorBack: 4),
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    label: const Text('删除线'),
                    onPressed: () => _insertText('[del][/del]', cursorBack: 6),
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    label: const Text('折叠'),
                    onPressed: () => _insertText(
                      '[collapse=标题][/collapse]',
                      cursorBack: 11,
                    ),
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    label: const Text('引用'),
                    onPressed: () =>
                        _insertText('[quote][/quote]', cursorBack: 8),
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    label: const Text('骰子'),
                    onPressed: () =>
                        _insertText('[dice]d100[/dice]', cursorBack: 7),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
