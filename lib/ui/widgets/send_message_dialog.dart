import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers/app_providers.dart';

class SendMessageDialog extends ConsumerStatefulWidget {
  const SendMessageDialog({
    super.key,
    required this.recipientUid,
    required this.recipientName,
  });

  final String recipientUid;
  final String recipientName;

  @override
  ConsumerState<SendMessageDialog> createState() => _SendMessageDialogState();
}

class _SendMessageDialogState extends ConsumerState<SendMessageDialog> {
  final _subjectCtrl = TextEditingController();
  final _contentCtrl = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final subject = _subjectCtrl.text.trim();
    final content = _contentCtrl.text.trim();
    if (subject.isEmpty) {
      setState(() => _error = '请输入私信标题');
      return;
    }
    if (content.isEmpty) {
      setState(() => _error = '请输入私信内容');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final msg = await ref.read(messageRepositoryProvider).sendMessage(
            recipients: [widget.recipientUid],
            subject: subject,
            content: content,
          );
      if (mounted) {
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg ?? '私信已发送给 ${widget.recipientName}')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = '发送失败：$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('发送私信给 ${widget.recipientName}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '收信人 UID：${widget.recipientUid}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _subjectCtrl,
                decoration: const InputDecoration(
                  labelText: '标题',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _contentCtrl,
                maxLines: 5,
                minLines: 3,
                decoration: const InputDecoration(
                  labelText: '私信内容',
                  alignLabelWithHint: true,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          onPressed: _sending ? null : _send,
          icon: _sending
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.send_outlined, size: 18),
          label: const Text('发送'),
        ),
      ],
    );
  }
}
