import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/name_utils.dart';
import '../../data/models/block.dart';
import '../../data/models/topic.dart';
import '../../data/sources/forum_source.dart';

/// 屏蔽时长预设。
class _BlockDuration {
  const _BlockDuration(this.label, this.hours);

  final String label;

  /// `null` 表示永久。
  final int? hours;
}

const _durations = <_BlockDuration>[
  _BlockDuration('1 小时', 1),
  _BlockDuration('1 天', 24),
  _BlockDuration('7 天', 168),
  _BlockDuration('30 天', 720),
  _BlockDuration('永久', null),
];

/// 弹出「屏蔽主题」配置面板，确认后返回规则；取消返回 `null`。
Future<BlockedTopicRule?> showBlockTopicSheet(
  BuildContext context,
  Topic topic, {
  ForumSource source = ForumSource.nga,
}) {
  return showModalBottomSheet<BlockedTopicRule>(
    context: context,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (_) => _BlockTopicSheet(topic: topic, source: source),
  );
}

class _BlockTopicSheet extends StatefulWidget {
  const _BlockTopicSheet({required this.topic, required this.source});

  final Topic topic;
  final ForumSource source;

  @override
  State<_BlockTopicSheet> createState() => _BlockTopicSheetState();
}

class _BlockTopicSheetState extends State<_BlockTopicSheet> {
  static const _avatarColors = [
    Color(0xFF90CAF9),
    Color(0xFFA5D6A7),
    Color(0xFFCE93D8),
    Color(0xFFFFCC80),
    Color(0xFF80CBC4),
    Color(0xFFF48FB1),
  ];

  BlockedTopicMode _mode = BlockedTopicMode.collapse;
  int _durationIndex = 0;

  int? _expireAtMs() {
    final hours = _durations[_durationIndex].hours;
    if (hours == null) return null;
    return DateTime.now()
        .add(Duration(hours: hours))
        .millisecondsSinceEpoch;
  }

  void _submit() {
    final tid = widget.topic.tid;
    if (tid == null) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pop(
      BlockedTopicRule(
        tid: tid,
        subject: code_utils.unescapeHtml(widget.topic.subject ?? ''),
        mode: _mode,
        expireAtMs: _expireAtMs(),
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
        source: widget.source,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final topic = widget.topic;
    final subject = code_utils.unescapeHtml(topic.subject ?? '');
    final author = getShowName(topic.author ?? '');
    final timeStr = topic.lastPost != null
        ? code_utils.formatPostDate(topic.lastPost! * 1000)
        : (topic.postDate != null
              ? code_utils.formatPostDate(topic.postDate! * 1000)
              : '');
    final letter = author.isEmpty ? '?' : author.characters.first;
    final seed = int.tryParse('${topic.authorId ?? ''}') ?? 0;
    final color = _avatarColors[seed.abs() % _avatarColors.length];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    letter,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                      color: Colors.black87,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        subject,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (author.isNotEmpty) author,
                          if (timeStr.isNotEmpty) timeStr,
                        ].join(' · '),
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(
              height: 1,
              thickness: 0.6,
              color: scheme.outlineVariant.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 14),
            Text(
              '屏蔽方式',
              style: textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final mode in BlockedTopicMode.values) ...[
                  _ModeChip(
                    label: mode.label,
                    selected: _mode == mode,
                    onTap: () => setState(() => _mode = mode),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
            const SizedBox(height: 16),
            Text(
              '屏蔽时长',
              style: textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _durations.length; i++)
                  _ModeChip(
                    label: _durations[i].label,
                    selected: _durationIndex == i,
                    onTap: () => setState(() => _durationIndex = i),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(
                  Icons.schedule,
                  size: 15,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    formatBlockExpiryHint(_expireAtMs()),
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text('屏蔽主题'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primaryContainer
              : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? scheme.primary : Colors.transparent,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: textTheme.labelMedium?.copyWith(
            color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
