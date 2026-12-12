import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/name_utils.dart';
import '../../data/models/topic.dart';

class TopicListTile extends StatelessWidget {
  const TopicListTile({
    super.key,
    required this.topic,
    required this.onTap,
    this.isSelected = false,
    this.isVisited = false,
    this.showForumName = true,
  });

  final Topic topic;
  final VoidCallback onTap;
  final bool isSelected;
  final bool isVisited;
  final bool showForumName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final subject = code_utils.unescapeHtml(topic.subject ?? '');
    final authorName = getShowName(topic.author);
    final timeStr = topic.lastPost != null
        ? code_utils.formatPostDate(topic.lastPost! * 1000)
        : (topic.postDate != null
              ? code_utils.formatPostDate(topic.postDate! * 1000)
              : '');

    final customColor = topic.subjectColor;
    final titleColor = isVisited
        ? scheme.onSurfaceVariant
        : (customColor ?? scheme.onSurface);

    return Card(
      color: isSelected
          ? scheme.secondaryContainer.withValues(alpha: 0.55)
          : scheme.surfaceContainerLow,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      subject,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(
                        color: titleColor,
                        fontWeight: topic.isBold
                            ? FontWeight.w700
                            : FontWeight.w500,
                        fontStyle: topic.isItalic
                            ? FontStyle.italic
                            : FontStyle.normal,
                        decoration: topic.isUnderline
                            ? TextDecoration.underline
                            : TextDecoration.none,
                        height: 1.35,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? scheme.primary
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${topic.replies ?? 0}',
                      style: textTheme.labelSmall?.copyWith(
                        color: isSelected
                            ? scheme.onPrimary
                            : scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.person_outline,
                        size: 14,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        authorName,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  if (timeStr.isNotEmpty)
                    Text(
                      timeStr,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  if (showForumName &&
                      topic.parent?.name != null &&
                      topic.parent!.name!.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.tertiaryContainer.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        topic.parent!.name!,
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                  if (topic.hasAttachment)
                    Icon(
                      Icons.image_outlined,
                      size: 14,
                      color: scheme.primary,
                    ),
                  if (topic.isLocked)
                    Icon(
                      Icons.lock_outline,
                      size: 14,
                      color: scheme.error,
                    ),
                  if (topic.isAssemble)
                    Icon(
                      Icons.collections_bookmark_outlined,
                      size: 14,
                      color: scheme.secondary,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
