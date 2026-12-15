import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_logger.dart';

/// Shared error state panel offering retry and one-tap diagnostic log copying.
class ErrorRetryView extends StatelessWidget {
  const ErrorRetryView({
    super.key,
    required this.error,
    required this.onRetry,
    this.contextLabel,
  });

  final Object error;
  final VoidCallback onRetry;
  final String? contextLabel;

  Future<void> _copyLogs(BuildContext context) async {
    final header = [
      if (contextLabel != null && contextLabel!.isNotEmpty) '页面/上下文: $contextLabel',
      '错误信息: $error',
      '时间: ${DateTime.now().toIso8601String()}',
    ].join('\n');
    final text = AppLogger.instance.formatAll(header: header);
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已复制诊断日志（共 ${AppLogger.instance.length} 条）'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 42, color: scheme.error),
            const SizedBox(height: 12),
            SelectableText(
              '$error',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton(
                  onPressed: onRetry,
                  child: const Text('重试'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _copyLogs(context),
                  icon: const Icon(Icons.copy_all_outlined, size: 18),
                  label: const Text('复制日志'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
