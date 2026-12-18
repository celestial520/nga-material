import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/name_utils.dart';
import '../../core/page_transitions.dart';
import '../../core/ui_motion.dart';
import '../../data/models/topic.dart';
import '../../providers/app_providers.dart';

class TopicListTile extends ConsumerWidget {
  const TopicListTile({
    super.key,
    required this.topic,
    required this.onTap,
    this.onTapWithRect,
    this.onLongPress,
    this.isSelected = false,
    this.isVisited = false,
    this.showForumName = true,
  });

  final Topic topic;
  final VoidCallback onTap;

  /// 携带条目自身屏幕矩形打开帖子（用于「从哪来，回哪去」转场）。
  final ValueChanged<Rect?>? onTapWithRect;

  /// 长按弹出帖子操作面板（收藏 / 离线保存 / 屏蔽主题）。
  final VoidCallback? onLongPress;
  final bool isSelected;
  final bool isVisited;
  final bool showForumName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final listScale = ref.watch(
      settingsProvider.select((s) => s.listFontScale),
    );
    final userNotes = ref.watch(
      settingsProvider.select((s) => s.userNotes),
    );
    final authorUidKey = topic.authorId != null ? '${topic.authorId}' : '';
    final authorNote = authorUidKey.isNotEmpty ? userNotes[authorUidKey] : null;

    final subject = code_utils.unescapeHtml(topic.subject ?? '');
    final authorName = getShowName(topic.author);
    final timeStr = topic.lastPost != null
        ? code_utils.formatPostDate(topic.lastPost! * 1000)
        : (topic.postDate != null
              ? code_utils.formatPostDate(topic.postDate! * 1000)
              : '');

    final customColor = topic.subjectColor;
    final titleColor = isVisited
        ? scheme.onSurface.withValues(alpha: 0.42)
        : (customColor ?? scheme.onSurface);
    final baseTitleSize = textTheme.titleSmall?.fontSize ?? 14.0;
    final baseMetaSize = textTheme.bodySmall?.fontSize ?? 12.0;

    return RepaintBoundary(
      child: PressScale(
        style: AppPress.row,
        child: Card(
        color: isSelected
            ? scheme.secondaryContainer.withValues(alpha: 0.55)
            : scheme.surfaceContainerLow,
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            if (onTapWithRect != null) {
              onTapWithRect!(captureWidgetRect(context));
            } else {
              onTap();
            }
          },
          onLongPress: onLongPress,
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
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(
                          fontSize: baseTitleSize * listScale,
                          color: titleColor,
                          fontWeight: isVisited
                              ? (topic.isBold ? FontWeight.w500 : FontWeight.w400)
                              : (topic.isBold ? FontWeight.w700 : FontWeight.w500),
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
                          fontSize: 11 * listScale.clamp(0.9, 1.25),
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
                          size: 14 * listScale.clamp(0.9, 1.25),
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          authorNote != null && authorNote.isNotEmpty
                              ? '$authorName ($authorNote)'
                              : authorName,
                          style: textTheme.bodySmall?.copyWith(
                            fontSize: baseMetaSize * listScale.clamp(0.9, 1.25),
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    if (timeStr.isNotEmpty)
                      Text(
                        timeStr,
                        style: textTheme.bodySmall?.copyWith(
                          fontSize: baseMetaSize * listScale.clamp(0.9, 1.25),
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
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          topic.parent!.name!,
                          style: textTheme.labelSmall?.copyWith(
                            fontSize: 11 * listScale.clamp(0.9, 1.25),
                            color: scheme.onSurfaceVariant,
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
      ),
      ),
    );
  }
}
