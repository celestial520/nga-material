import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/name_utils.dart';
import '../../data/models/topic.dart';

/// 长按帖子弹出的操作项。
enum TopicAction { favourite, saveOffline, block }

/// 帖子长按操作面板（收藏 / 保存整帖 / 屏蔽主题）。
Future<TopicAction?> showTopicActionSheet(
  BuildContext context,
  Topic topic,
) {
  return showModalBottomSheet<TopicAction>(
    context: context,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (_) => _TopicActionSheet(topic: topic),
  );
}

class _TopicActionSheet extends StatelessWidget {
  const _TopicActionSheet({required this.topic});

  final Topic topic;

  static const _avatarColors = [
    Color(0xFF90CAF9),
    Color(0xFFA5D6A7),
    Color(0xFFCE93D8),
    Color(0xFFFFCC80),
    Color(0xFF80CBC4),
    Color(0xFFF48FB1),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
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
            Row(
              children: [
                Expanded(
                  child: _ActionButton(
                    icon: Icons.star_outline,
                    label: '收藏',
                    onTap: () => Navigator.of(context).pop(TopicAction.favourite),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ActionButton(
                    icon: Icons.download_outlined,
                    label: '保存整帖',
                    onTap: () =>
                        Navigator.of(context).pop(TopicAction.saveOffline),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ActionButton(
                    icon: Icons.visibility_off_outlined,
                    label: '屏蔽主题',
                    onTap: () => Navigator.of(context).pop(TopicAction.block),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            Container(
              width: 52,
              height: 46,
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, size: 22, color: scheme.primary),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
