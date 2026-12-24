import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/name_utils.dart';
import '../../core/page_transitions.dart';
import '../../core/ui_motion.dart';
import '../../data/sources/forum_source.dart';
import '../../providers/app_providers.dart';

/// 跨站聚合搜索结果卡片：统一展示来源标签（NGA / 虎扑）、标题、作者、版块与互动数。
class UnifiedTopicTile extends ConsumerWidget {
  const UnifiedTopicTile({
    super.key,
    required this.item,
    required this.onTap,
    this.onTapWithRect,
    this.onLongPress,
    this.isSelected = false,
    this.isVisited = false,
  });

  final UnifiedTopic item;
  final VoidCallback onTap;
  final ValueChanged<Rect?>? onTapWithRect;
  final VoidCallback? onLongPress;
  final bool isSelected;
  final bool isVisited;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final listScale = ref.watch(
      settingsProvider.select((s) => s.listFontScale),
    );
    final baseTitleSize = textTheme.titleSmall?.fontSize ?? 14.0;
    final baseMetaSize = textTheme.bodySmall?.fontSize ?? 12.0;

    final isHupu = item.source == ForumSource.hupu;
    final badgeBg = isHupu ? scheme.errorContainer : scheme.primaryContainer;
    final badgeFg = isHupu
        ? scheme.onErrorContainer
        : scheme.onPrimaryContainer;

    final title = code_utils.unescapeHtml(item.title);
    final authorName = item.source == ForumSource.nga
        ? getShowName(item.author)
        : item.author;
    final timeLabel = item.sortTimestamp > 0
        ? code_utils.formatPostDate(item.sortTimestamp * 1000)
        : (item.timeText ?? '');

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
                          title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            fontSize: baseTitleSize * listScale,
                            color: isVisited
                                ? scheme.onSurface.withValues(alpha: 0.42)
                                : scheme.onSurface,
                            fontWeight: FontWeight.w500,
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
                          '${item.replies}',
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
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.source.shortLabel,
                          style: textTheme.labelSmall?.copyWith(
                            color: badgeFg,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (authorName.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.person_outline,
                              size: 14 * listScale.clamp(0.9, 1.25),
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              authorName,
                              style: textTheme.bodySmall?.copyWith(
                                fontSize:
                                    baseMetaSize * listScale.clamp(0.9, 1.25),
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      if (timeLabel.isNotEmpty)
                        Text(
                          timeLabel,
                          style: textTheme.bodySmall?.copyWith(
                            fontSize: baseMetaSize * listScale.clamp(0.9, 1.25),
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      if (item.boardName != null &&
                          item.boardName!.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.boardName!,
                            style: textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      if (item.hasImage)
                        Icon(
                          Icons.image_outlined,
                          size: 14,
                          color: scheme.primary,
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
