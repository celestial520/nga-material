import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_logger.dart';
import '../../core/code_utils.dart' as code_utils;

/// In-app diagnostic log viewer backed by [AppLogger]'s bounded ring buffer.
class LogsPage extends StatelessWidget {
  const LogsPage({super.key});

  Future<void> _copyText(
    BuildContext context,
    String text,
    String feedback,
  ) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(feedback)));
  }

  @override
  Widget build(BuildContext context) {
    final logger = AppLogger.instance;
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: logger,
      builder: (context, _) {
        final entries = logger.entries.reversed.toList();
        return Scaffold(
          appBar: AppBar(
            title: const Text('诊断日志'),
            actions: [
              IconButton(
                tooltip: '复制全部日志',
                onPressed: entries.isEmpty
                    ? null
                    : () => _copyText(
                        context,
                        logger.formatAll(),
                        '已复制全部 ${entries.length} 条日志',
                      ),
                icon: const Icon(Icons.copy_all_outlined),
              ),
              IconButton(
                tooltip: '清空日志',
                onPressed: entries.isEmpty ? null : logger.clear,
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
            ],
          ),
          body: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                child: Text(
                  '仅驻留内存的环形缓冲：当前 ${logger.length}/${logger.maxEntries} 条'
                  '（约 ${code_utils.formatSize(logger.totalChars * 2)}），'
                  '超出上限自动淘汰旧记录，已自动脱敏 Cookie。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: entries.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              size: 44,
                              color: scheme.outline,
                            ),
                            const SizedBox(height: 10),
                            const Text('暂无异常日志，出现报错后可在此或报错页直接复制'),
                          ],
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          final (bg, fg) = switch (entry.level) {
                            AppLogLevel.error => (
                              scheme.errorContainer,
                              scheme.onErrorContainer,
                            ),
                            AppLogLevel.warn => (
                              scheme.tertiaryContainer,
                              scheme.onTertiaryContainer,
                            ),
                            AppLogLevel.info => (
                              scheme.secondaryContainer,
                              scheme.onSecondaryContainer,
                            ),
                          };
                          return Card(
                            margin: EdgeInsets.zero,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: bg,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          entry.level.label,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: fg,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${entry.tag} · ${entry.timestamp.hour.toString().padLeft(2, '0')}:${entry.timestamp.minute.toString().padLeft(2, '0')}:${entry.timestamp.second.toString().padLeft(2, '0')}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelMedium
                                              ?.copyWith(
                                                color: scheme.onSurfaceVariant,
                                              ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: '复制此条',
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(
                                          Icons.content_copy,
                                          size: 17,
                                        ),
                                        onPressed: () => _copyText(
                                          context,
                                          entry.formatText(),
                                          '已复制本条日志',
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  SelectableText(
                                    entry.message,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.w500),
                                  ),
                                  if (entry.detail != null &&
                                      entry.detail!.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: scheme.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: SelectableText(
                                        entry.detail!,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(fontFamily: 'monospace'),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
