import 'package:material_ui/material_ui.dart';

class ImportCookiesDialog extends StatefulWidget {
  const ImportCookiesDialog({super.key, required this.onImportCookies});

  final Future<void> Function(String cookies) onImportCookies;

  @override
  State<ImportCookiesDialog> createState() => _ImportCookiesDialogState();
}

class _ImportCookiesDialogState extends State<ImportCookiesDialog> {
  final _cookieCtrl = TextEditingController();
  final _uidCtrl = TextEditingController();
  final _cidCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  bool _manualMode = false;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _cookieCtrl.dispose();
    _uidCtrl.dispose();
    _cidCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      String cookies;
      if (_manualMode) {
        final uid = _uidCtrl.text.trim();
        final cid = _cidCtrl.text.trim();
        final name = _nameCtrl.text.trim();
        if (uid.isEmpty || cid.isEmpty) {
          throw const FormatException('UID 和 CID 不能为空');
        }
        cookies =
            'ngaPassportUid=$uid; ngaPassportCid=$cid; ngaPassportUrlencodedUname=${Uri.encodeQueryComponent(name.isEmpty ? 'UID $uid' : name)}';
      } else {
        cookies = _cookieCtrl.text.trim();
        if (cookies.isEmpty) {
          throw const FormatException('请粘贴完整的 NGA Cookie 字符串');
        }
      }
      await widget.onImportCookies(cookies);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('FormatException: ', '');
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('导入 NGA Cookies'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('粘贴整段 Cookie')),
                  ButtonSegment(value: true, label: Text('手动填写 UID/CID')),
                ],
                selected: {_manualMode},
                onSelectionChanged: (s) => setState(() => _manualMode = s.first),
              ),
              const SizedBox(height: 14),
              if (!_manualMode)
                TextField(
                  controller: _cookieCtrl,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    hintText:
                        '包含 ngaPassportUid=...; ngaPassportCid=...; ngaPassportUrlencodedUname=...',
                  ),
                )
              else ...[
                TextField(
                  controller: _uidCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ngaPassportUid (数字 UID)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _cidCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ngaPassportCid (Token)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: '用户名（可选）',
                  ),
                ),
              ],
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
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('导入并登录'),
        ),
      ],
    );
  }
}
