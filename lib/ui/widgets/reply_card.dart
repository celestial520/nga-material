import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/name_utils.dart';
import '../../core/nga_domains.dart';
import '../../data/models/topic_detail.dart';
import '../../data/models/user.dart';
import '../../providers/app_providers.dart';
import 'nga_html_view.dart';

class ReplyCard extends ConsumerWidget {
  const ReplyCard({
    super.key,
    required this.reply,
    this.user,
    this.groupName,
    this.topicAuthorId,
    this.quoteBodyByPid,
    this.isHot = false,
    this.isHighlighted = false,
    this.isFilteringAuthor = false,
    required this.onReply,
    required this.onLike,
    required this.onDislike,
    this.onTapLink,
    this.onTapQuote,
    this.onViewProfile,
    this.onOnlyThisAuthor,
    this.onSendMessage,
    this.onToggleFollow,
    this.onEditNote,
    this.onBlockUser,
    this.onGenerateCard,
  });

  final Reply reply;
  final User? user;
  final String? groupName;
  final dynamic topicAuthorId;
  final Map<int, String>? quoteBodyByPid;
  final bool isHot;
  final bool isHighlighted;
  final bool isFilteringAuthor;
  final VoidCallback onReply;
  final VoidCallback onLike;
  final VoidCallback onDislike;
  final NgaLinkHandler? onTapLink;
  final void Function(String? pid, String? tid)? onTapQuote;
  final VoidCallback? onViewProfile;
  final VoidCallback? onOnlyThisAuthor;
  final VoidCallback? onSendMessage;
  final VoidCallback? onToggleFollow;
  final VoidCallback? onEditNote;
  final VoidCallback? onBlockUser;
  final VoidCallback? onGenerateCard;

  static const _avatarColors = [
    Color(0xFF90CAF9),
    Color(0xFFA5D6A7),
    Color(0xFFCE93D8),
    Color(0xFFFFCC80),
    Color(0xFF80CBC4),
    Color(0xFFF48FB1),
  ];

  String _formatCount(int count) {
    if (count >= 10000) {
      return '${(count / 10000).toStringAsFixed(1)}W';
    }
    if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}K';
    }
    return '$count';
  }

  String _formatUserMeta() {
    final parts = <String>[];
    if (user?.regDate != null && user!.regDate! > 0) {
      final reg = DateTime.fromMillisecondsSinceEpoch(user!.regDate! * 1000);
      final years = DateTime.now().difference(reg).inDays ~/ 365;
      parts.add(years <= 0 ? '注册<1年' : '注册$years年');
    }
    if (user?.postNum != null) {
      parts.add('发帖 ${_formatCount(user!.postNum!)}');
    } else if (groupName != null && groupName!.isNotEmpty) {
      parts.add(groupName!);
    }
    if (parts.isEmpty && user != null) {
      parts.add('威望 ${user!.displayReputation}');
    }
    return parts.join(' · ');
  }

  String _formatRelativeTime() {
    if (reply.postDateTimestamp != null && reply.postDateTimestamp! > 0) {
      return code_utils.formatPostDate(reply.postDateTimestamp! * 1000);
    }
    return reply.postDate ?? '';
  }

  Future<void> _showAvatarMenu(
    BuildContext anchorContext,
    WidgetRef ref,
    String uidKey,
    bool isFollowed,
    bool hasNote,
    int followCount,
    int noteCount,
  ) async {
    final box = anchorContext.findRenderObject() as RenderBox?;
    if (box == null) return;
    final overlay =
        Navigator.of(anchorContext).overlay?.context.findRenderObject()
            as RenderBox?;
    if (overlay == null) return;

    final topLeft = box.localToGlobal(
      Offset(0, box.size.height + 6),
      ancestor: overlay,
    );
    final position = RelativeRect.fromLTRB(
      topLeft.dx,
      topLeft.dy,
      overlay.size.width - topLeft.dx - 240,
      overlay.size.height - topLeft.dy,
    );
    final errorColor = Theme.of(anchorContext).colorScheme.error;

    final action = await showMenu<String>(
      context: anchorContext,
      position: position,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      items: [
        if (onViewProfile != null)
          const PopupMenuItem(
            value: 'profile',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.person_outline, size: 20),
              title: Text('查看资料'),
            ),
          ),
        if (onOnlyThisAuthor != null)
          PopupMenuItem(
            value: 'only_author',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                isFilteringAuthor ? Icons.filter_alt_off : Icons.manage_search,
                size: 20,
              ),
              title: Text(isFilteringAuthor ? '查看全部楼层' : '只看此人'),
            ),
          ),
        if (onSendMessage != null && uidKey.isNotEmpty)
          const PopupMenuItem(
            value: 'pm',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.mail_outline, size: 20),
              title: Text('发送私信'),
            ),
          ),
        if (onToggleFollow != null && uidKey.isNotEmpty)
          PopupMenuItem(
            value: 'follow',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                isFollowed
                    ? Icons.person_remove_outlined
                    : Icons.person_add_alt_1_outlined,
                size: 20,
              ),
              title: Row(
                children: [
                  Expanded(child: Text(isFollowed ? '取消关注' : '关注此人')),
                  Text(
                    '$followCount',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(anchorContext)
                          .colorScheme
                          .onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (onEditNote != null && uidKey.isNotEmpty)
          PopupMenuItem(
            value: 'note',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.sell_outlined, size: 20),
              title: Row(
                children: [
                  Expanded(child: Text(hasNote ? '修改备注' : '添加备注')),
                  Text(
                    '$noteCount',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(anchorContext)
                          .colorScheme
                          .onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (onBlockUser != null) ...[
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 'block',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.person_off_outlined,
                size: 20,
                color: errorColor,
              ),
              title: Text('屏蔽此人', style: TextStyle(color: errorColor)),
            ),
          ),
        ],
      ],
    );

    switch (action) {
      case 'profile':
        onViewProfile?.call();
      case 'only_author':
        onOnlyThisAuthor?.call();
      case 'pm':
        onSendMessage?.call();
      case 'follow':
        onToggleFollow?.call();
      case 'note':
        onEditNote?.call();
      case 'block':
        onBlockUser?.call();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final settings = ref.watch(settingsProvider);

    final rawName = user?.username ?? '${reply.authorId ?? ''}';
    final displayName = getShowName(rawName);
    final uidKey = reply.authorId != null ? '${reply.authorId}' : '';
    final isFollowed =
        uidKey.isNotEmpty && settings.followedUsers.containsKey(uidKey);
    final userNote = uidKey.isNotEmpty ? settings.userNotes[uidKey] : null;
    final isOp =
        topicAuthorId != null &&
        reply.authorId != null &&
        '$topicAuthorId' == '${reply.authorId}';
    final avatarUrl = user?.avatar != null && user!.avatar!.isNotEmpty
        ? normalizeNgaImageUrl(user!.avatar!)
        : null;
    final floorLabel = '#${reply.lou ?? 0}';
    final metaLine = _formatUserMeta();
    final timeStr = _formatRelativeTime();
    final fallbackColor =
        _avatarColors[(reply.authorId ?? 0).abs() % _avatarColors.length];

    return Container(
      color: isHighlighted
          ? scheme.primaryContainer.withValues(alpha: 0.25)
          : (isHot ? scheme.tertiaryContainer.withValues(alpha: 0.14) : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Builder(
                      builder: (avatarCtx) => InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _showAvatarMenu(
                          avatarCtx,
                          ref,
                          uidKey,
                          isFollowed,
                          userNote != null && userNote.isNotEmpty,
                          settings.followedUsers.length,
                          settings.userNotes.length,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: avatarUrl != null &&
                                  avatarUrl.startsWith('http')
                              ? CachedNetworkImage(
                                  imageUrl: avatarUrl,
                                  width: 38,
                                  height: 38,
                                  memCacheWidth: 120,
                                  memCacheHeight: 120,
                                  fit: BoxFit.cover,
                                  errorWidget: (_, _, _) => _AvatarInitialBox(
                                    letter: displayName.isEmpty
                                        ? '?'
                                        : displayName.characters.first,
                                    color: fallbackColor,
                                  ),
                                )
                              : _AvatarInitialBox(
                                  letter: displayName.isEmpty
                                      ? '?'
                                      : displayName.characters.first,
                                  color: fallbackColor,
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                displayName,
                                style: textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (isOp)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: scheme.outlineVariant,
                                    ),
                                  ),
                                  child: Text(
                                    '楼主',
                                    style: textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              if (isFollowed)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.primaryContainer,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    '已关注',
                                    style: textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                      color: scheme.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                              if (userNote != null && userNote.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.secondaryContainer,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    userNote,
                                    style: textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                      color: scheme.onSecondaryContainer,
                                    ),
                                  ),
                                ),
                              if (isHot)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.errorContainer,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    '热评',
                                    style: textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                      color: scheme.onErrorContainer,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (metaLine.isNotEmpty)
                            Text(
                              metaLine,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontSize: 12,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    if (timeStr.isNotEmpty)
                      Text(
                        timeStr,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    const SizedBox(width: 6),
                    Text(
                      floorLabel,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    IconButton(
                      tooltip: '回复该楼层',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      onPressed: onReply,
                      icon: Icon(
                        Icons.reply_outlined,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: '更多操作',
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.more_vert,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                      onSelected: (v) {
                        if (v == 'like') onLike();
                        if (v == 'dislike') onDislike();
                        if (v == 'card') onGenerateCard?.call();
                        if (v == 'block') onBlockUser?.call();
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'like',
                          child: Text('赞同 (${reply.score})'),
                        ),
                        PopupMenuItem(
                          value: 'dislike',
                          child: Text('反对 (${reply.score2 ?? 0})'),
                        ),
                        if (onGenerateCard != null)
                          const PopupMenuItem(
                            value: 'card',
                            child: Text('生成卡片'),
                          ),
                        if (onBlockUser != null)
                          const PopupMenuItem(
                            value: 'block',
                            child: Text('屏蔽此人'),
                          ),
                      ],
                    ),
                  ],
                ),
                if (reply.alterInfo != null &&
                    reply.alterInfo!.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        Icons.edit_note,
                        size: 15,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          reply.alterInfo!.trim(),
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontStyle: FontStyle.italic,
                            fontSize: 12,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
                if (reply.subject != null &&
                    reply.subject!.trim().isNotEmpty &&
                    reply.lou != 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    code_utils.unescapeHtml(reply.subject!),
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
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
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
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
                if (reply.commentList.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(10),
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
                if (reply.score != 0 || (reply.score2 ?? 0) != 0) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: onLike,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.thumb_up_outlined,
                                size: 14,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '${reply.score}',
                                style: textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: onDislike,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.thumb_down_outlined,
                                size: 14,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '${reply.score2 ?? 0}',
                                style: textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 0.6,
            color: scheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ],
      ),
    );
  }
}

class _AvatarInitialBox extends StatelessWidget {
  const _AvatarInitialBox({required this.letter, required this.color});

  final String letter;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      color: color.withValues(alpha: 0.45),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 16,
          color: Colors.black87,
        ),
      ),
    );
  }
}
