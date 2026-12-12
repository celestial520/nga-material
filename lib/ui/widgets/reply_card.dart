import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/name_utils.dart';
import '../../core/nga_domains.dart';
import '../../data/models/topic_detail.dart';
import '../../data/models/user.dart';
import 'nga_html_view.dart';

class ReplyCard extends StatelessWidget {
  const ReplyCard({
    super.key,
    required this.reply,
    this.user,
    this.groupName,
    this.topicAuthorId,
    this.quoteBodyByPid,
    this.isHot = false,
    required this.onReply,
    required this.onLike,
    required this.onDislike,
    this.onTapUser,
    this.onTapLink,
    this.onTapQuote,
    this.onBlockUser,
  });

  final Reply reply;
  final User? user;
  final String? groupName;
  final dynamic topicAuthorId;
  final Map<int, String>? quoteBodyByPid;
  final bool isHot;
  final VoidCallback onReply;
  final VoidCallback onLike;
  final VoidCallback onDislike;
  final VoidCallback? onTapUser;
  final NgaLinkHandler? onTapLink;
  final void Function(String? pid, String? tid)? onTapQuote;
  final VoidCallback? onBlockUser;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final rawName = user?.username ?? '${reply.authorId ?? ''}';
    final displayName = getShowName(rawName);
    final isOp =
        topicAuthorId != null &&
        reply.authorId != null &&
        '$topicAuthorId' == '${reply.authorId}';
    final avatarUrl = user?.avatar != null && user!.avatar!.isNotEmpty
        ? normalizeNgaImageUrl(user!.avatar!)
        : null;
    final floorLabel = reply.lou == 0 ? '主楼' : '#${reply.lou ?? '?'}';

    return Card(
      color: isHot
          ? scheme.tertiaryContainer.withValues(alpha: 0.25)
          : scheme.surfaceContainerLow,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GestureDetector(
                  onTap: onTapUser,
                  child: CircleAvatar(
                    radius: 19,
                    backgroundColor: scheme.primaryContainer,
                    backgroundImage: avatarUrl != null &&
                            avatarUrl.startsWith('http')
                        ? CachedNetworkImageProvider(avatarUrl)
                        : null,
                    child: avatarUrl == null || !avatarUrl.startsWith('http')
                        ? Text(
                            displayName.isEmpty
                                ? '?'
                                : displayName.characters.first,
                            style: TextStyle(
                              color: scheme.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GestureDetector(
                    onTap: onTapUser,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (isOp) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '楼主',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: scheme.onPrimary,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                            ],
                            if (isHot) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.errorContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '热评',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: scheme.onErrorContainer,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (groupName != null && groupName!.isNotEmpty)
                              groupName!,
                            if (user != null) '威望 ${user!.displayReputation}',
                            if (reply.postDate != null) reply.postDate!,
                          ].join(' · '),
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    floorLabel,
                    style: textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (onBlockUser != null)
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, size: 18),
                    onSelected: (v) {
                      if (v == 'block') onBlockUser!();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'block', child: Text('屏蔽此用户')),
                    ],
                  ),
              ],
            ),
            if (reply.subject != null &&
                reply.subject!.trim().isNotEmpty &&
                reply.lou != 0) ...[
              const SizedBox(height: 10),
              Text(
                code_utils.unescapeHtml(reply.subject!),
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 10),
            NgaHtmlContentView(
              content: reply.content,
              authorId: reply.authorId,
              tid: reply.tid,
              pid: reply.pid,
              postDateTimestamp: reply.postDateTimestamp,
              quoteBodyByPid: quoteBodyByPid,
              onTapLink: onTapLink,
              onTapQuote: onTapQuote,
            ),
            if (reply.attachmentList.isNotEmpty &&
                reply.content.trim().isEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final att in reply.attachmentList)
                    if (att.attachUrl != null)
                      Text(
                        '附件: ${att.name ?? att.attachUrl}',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.primary,
                        ),
                      ),
                ],
              ),
            ],
            if (reply.alterInfo != null &&
                reply.alterInfo!.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                reply.alterInfo!.trim(),
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
            if (reply.commentList.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '贴条 (${reply.commentList.length})',
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final c in reply.commentList) ...[
                      NgaHtmlContentView(
                        content: c.content,
                        authorId: c.authorId,
                        tid: c.tid,
                        pid: c.pid,
                        postDateTimestamp: c.postDateTimestamp,
                        isComment: true,
                        onTapLink: onTapLink,
                      ),
                      if (c != reply.commentList.last)
                        const Divider(height: 10),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                ActionChip(
                  avatar: const Icon(Icons.thumb_up_outlined, size: 15),
                  label: Text('${reply.score}'),
                  visualDensity: VisualDensity.compact,
                  onPressed: onLike,
                ),
                const SizedBox(width: 6),
                ActionChip(
                  avatar: const Icon(Icons.thumb_down_outlined, size: 15),
                  label: Text('${reply.score2 ?? 0}'),
                  visualDensity: VisualDensity.compact,
                  onPressed: onDislike,
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: onReply,
                  icon: const Icon(Icons.reply_outlined, size: 17),
                  label: const Text('回复'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
