import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/name_utils.dart';
import '../../core/ui_motion.dart';
import '../../data/models/topic.dart';

/// 长按帖子弹出的操作项。
enum TopicAction { favourite, saveOffline, block, delete }

/// 帖子长按操作面板（收藏 / 保存整帖 / 屏蔽主题 / 可选删除）。
///
/// - [showFavourite]：在「收藏帖子」页中可设为 `false`，避免重复显示「收藏」。
/// - [deleteLabel]：传入文案（如 `'移出收藏夹'`、`'删除历史'`）时显示醒目的删除按钮。
Future<TopicAction?> showTopicActionSheet(
  BuildContext context,
  Topic topic, {
  bool showFavourite = true,
  String? deleteLabel,
}) {
  return showModalBottomSheet<TopicAction>(
    context: context,
    showDragHandle: true,
    sheetAnimationStyle: AppMotion.sheetAnimationStyle,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (_) => _TopicActionSheet(
      topic: topic,
      showFavourite: showFavourite,
      deleteLabel: deleteLabel,
    ),
  );
}

class _TopicActionSheet extends StatelessWidget {
  const _TopicActionSheet({
    required this.topic,
    required this.showFavourite,
    this.deleteLabel,
  });

  final Topic topic;
  final bool showFavourite;
  final String? deleteLabel;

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

    final actions = <Widget>[
      if (showFavourite)
        Expanded(
          child: _ActionButton(
            icon: Icons.star_outline,
            label: '收藏',
            onTap: () => Navigator.of(context).pop(TopicAction.favourite),
          ),
        ),
      if (deleteLabel != null && deleteLabel!.isNotEmpty)
        Expanded(
          child: _ActionButton(
            icon: Icons.delete_outline,
            label: deleteLabel!,
            destructive: true,
            onTap: () => Navigator.of(context).pop(TopicAction.delete),
          ),
        ),
      Expanded(
        child: _ActionButton(
          icon: Icons.download_outlined,
          label: '保存整帖',
          onTap: () => Navigator.of(context).pop(TopicAction.saveOffline),
        ),
      ),
      Expanded(
        child: _ActionButton(
          icon: Icons.visibility_off_outlined,
          label: '屏蔽主题',
          onTap: () => Navigator.of(context).pop(TopicAction.block),
        ),
      ),
    ];

    final spacedActions = <Widget>[];
    for (var i = 0; i < actions.length; i++) {
      if (i > 0) spacedActions.add(const SizedBox(width: 8));
      spacedActions.add(actions[i]);
    }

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
                    color: color.withValues(
                      alpha: Theme.of(context).brightness == Brightness.dark
                          ? 0.28
                          : 0.45,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    letter,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Color.lerp(color, Colors.white, 0.55)!
                          : Colors.black87,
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
            Row(children: spacedActions),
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
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bgColor = destructive
        ? scheme.errorContainer.withValues(alpha: 0.65)
        : scheme.primaryContainer.withValues(alpha: 0.45);
    final iconColor = destructive ? scheme.error : scheme.primary;
    final labelColor = destructive ? scheme.error : scheme.onSurfaceVariant;

    return PressScale(
      style: AppPress.pill,
      child: InkWell(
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
                color: bgColor,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, size: 22, color: iconColor),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelSmall?.copyWith(color: labelColor),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
