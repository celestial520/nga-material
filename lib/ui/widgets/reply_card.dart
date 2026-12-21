import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/name_utils.dart';
import '../../core/nga_domains.dart';
import '../../core/page_transitions.dart';
import '../../data/models/topic_detail.dart';
import '../../data/models/user.dart';
import '../../data/models/vote.dart';
import '../../providers/app_providers.dart';
import 'nga_html_view.dart';
import 'poll_card.dart';
import 'spring_popup_menu.dart';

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
    this.users = const {},
    this.onTapCommentUser,
    this.compactTreeChild = false,
    this.treeGutterAttached = false,
    this.showDivider = true,
    this.contentOverride,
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

  /// 楼层用户表（`uid -> User`），用于贴条作者昵称与头像。
  final Map<String, User> users;
  final void Function(int uid, String? username)? onTapCommentUser;

  /// RE 脉络视图子回复紧凑模式：小头像、隐藏注册/发帖副标题、收紧内边距。
  final bool compactTreeChild;

  /// 左侧已由 [ThreadedTreeTile] 提供脉络缩进空间时收窄左内边距。
  final bool treeGutterAttached;

  /// 是否显示底部分隔线（脉络树内部节点隐藏，仅在树末尾显示）。
  final bool showDivider;

  /// 覆盖正文渲染内容（脉络子回复剥离指向父楼层的重复引用后传入）。
  final String? contentOverride;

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

  String _formatUserMeta(String? ipLoc) {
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
    if (ipLoc != null && ipLoc.isNotEmpty) {
      parts.add('IP $ipLoc');
    }
    return parts.join(' · ');
  }

  Future<void> _queryIpLocation(
    BuildContext context,
    WidgetRef ref,
    String uidKey,
    String displayName,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final loc = await ref
          .read(userIpLocationCacheProvider.notifier)
          .lookup(uidKey);
      if (messenger == null) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            loc != null && loc.isNotEmpty
                ? '$displayName · IP 属地：$loc'
                : '未查到 $displayName 的 IP 属地（可能未公开或未登录）',
          ),
        ),
      );
    } catch (e) {
      if (messenger == null) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text('查询 IP 属地失败：$e')),
      );
    }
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
    String displayName,
    String? effectiveIpLoc,
    bool showFloorIpLocation,
    bool isFollowed,
    bool hasNote,
    int followCount,
    int noteCount,
  ) async {
    final action = await showSpringMenu<String>(
      context: anchorContext,
      anchorRect: captureWidgetRect(anchorContext),
      items: [
        if (onViewProfile != null)
          const SpringPopupMenuItem(
            value: 'profile',
            label: '查看资料',
            icon: Icons.person_outline,
          ),
        if (uidKey.isNotEmpty && effectiveIpLoc == null)
          const SpringPopupMenuItem(
            value: 'query_ip',
            label: '查 IP 属地',
            icon: Icons.location_on_outlined,
          ),
        if (uidKey.isNotEmpty &&
            effectiveIpLoc != null &&
            !showFloorIpLocation)
          SpringPopupMenuItem(
            value: 'show_ip',
            label: 'IP 属地：$effectiveIpLoc',
            icon: Icons.location_on_outlined,
          ),
        if (onOnlyThisAuthor != null)
          SpringPopupMenuItem(
            value: 'only_author',
            label: isFilteringAuthor ? '查看全部楼层' : '只看此人',
            icon: isFilteringAuthor
                ? Icons.filter_alt_off
                : Icons.manage_search,
          ),
        if (onSendMessage != null && uidKey.isNotEmpty)
          const SpringPopupMenuItem(
            value: 'pm',
            label: '发送私信',
            icon: Icons.mail_outline,
          ),
        if (onToggleFollow != null && uidKey.isNotEmpty)
          SpringPopupMenuItem(
            value: 'follow',
            label: isFollowed ? '取消关注' : '关注此人',
            icon: isFollowed
                ? Icons.person_remove_outlined
                : Icons.person_add_alt_1_outlined,
            trailingText: '$followCount',
          ),
        if (onEditNote != null && uidKey.isNotEmpty)
          SpringPopupMenuItem(
            value: 'note',
            label: hasNote ? '修改备注' : '添加备注',
            icon: Icons.sell_outlined,
            trailingText: '$noteCount',
          ),
        if (onBlockUser != null)
          const SpringPopupMenuItem(
            value: 'block',
            label: '屏蔽此人',
            icon: Icons.block,
            destructive: true,
          ),
      ],
    );

    switch (action) {
      case 'profile':
        onViewProfile?.call();
      case 'query_ip':
        if (anchorContext.mounted) {
          await _queryIpLocation(anchorContext, ref, uidKey, displayName);
        }
      case 'show_ip':
        if (anchorContext.mounted && effectiveIpLoc != null) {
          final messenger = ScaffoldMessenger.maybeOf(anchorContext);
          messenger?.hideCurrentSnackBar();
          messenger?.showSnackBar(
            SnackBar(content: Text('$displayName · IP 属地：$effectiveIpLoc')),
          );
        }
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
    final uidKey = reply.authorId != null ? '${reply.authorId}' : '';
    final (isFollowed, userNote, showFloorIpLocation) = ref.watch(
      settingsProvider.select(
        (s) => uidKey.isEmpty
            ? (false, null, s.showFloorIpLocation)
            : (
                s.followedUsers.containsKey(uidKey),
                s.userNotes[uidKey],
                s.showFloorIpLocation,
              ),
      ),
    );
    final cachedIpLoc = uidKey.isEmpty
        ? null
        : ref.watch(userIpLocationCacheProvider.select((m) => m[uidKey]));
    final userIpLoc = user?.ipLoc?.trim();
    final effectiveIpLoc = (userIpLoc != null && userIpLoc.isNotEmpty)
        ? userIpLoc
        : (cachedIpLoc != null && cachedIpLoc.trim().isNotEmpty
              ? cachedIpLoc.trim()
              : null);
    final displayedIpLoc = showFloorIpLocation ? effectiveIpLoc : null;

    final rawName = user?.username ?? '${reply.authorId ?? ''}';
    final displayName = getShowName(rawName);
    final isOp =
        topicAuthorId != null &&
        reply.authorId != null &&
        '$topicAuthorId' == '${reply.authorId}';
    final avatarUrl = user?.avatar != null && user!.avatar!.isNotEmpty
        ? normalizeNgaImageUrl(user!.avatar!)
        : null;
    final floorLabel = '#${reply.lou ?? 0}';
    final metaLine = _formatUserMeta(displayedIpLoc);
    final timeStr = _formatRelativeTime();
    final fallbackColor =
        _avatarColors[(reply.authorId ?? 0).abs() % _avatarColors.length];
    final showVotes = reply.score != 0 || (reply.score2 ?? 0) > 0;
    final vote = reply.lou == 0 ? VoteParser.parse(reply.voteRaw) : null;

    return Container(
      color: isHighlighted
          ? scheme.primaryContainer.withValues(alpha: 0.25)
          : (isHot ? scheme.tertiaryContainer.withValues(alpha: 0.14) : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: compactTreeChild
                ? const EdgeInsets.fromLTRB(4, 6, 10, 10)
                : (treeGutterAttached
                      ? const EdgeInsets.fromLTRB(4, 14, 10, 10)
                      : const EdgeInsets.fromLTRB(16, 14, 10, 12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Builder(
                      builder: (avatarCtx) => InkWell(
                        borderRadius: BorderRadius.circular(
                          compactTreeChild ? 6 : 10,
                        ),
                        onTap: () {
                          final s = ref.read(settingsProvider);
                          _showAvatarMenu(
                            avatarCtx,
                            ref,
                            uidKey,
                            displayName,
                            effectiveIpLoc,
                            showFloorIpLocation,
                            isFollowed,
                            userNote != null && userNote.isNotEmpty,
                            s.followedUsers.length,
                            s.userNotes.length,
                          );
                        },
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            compactTreeChild ? 6 : 10,
                          ),
                          child: avatarUrl != null &&
                                  avatarUrl.startsWith('http')
                              ? CachedNetworkImage(
                                  imageUrl: avatarUrl,
                                  width: compactTreeChild ? 24 : 38,
                                  height: compactTreeChild ? 24 : 38,
                                  memCacheWidth: 120,
                                  memCacheHeight: 120,
                                  fit: BoxFit.cover,
                                  errorWidget: (_, _, _) => _AvatarInitialBox(
                                    letter: displayName.isEmpty
                                        ? '?'
                                        : displayName.characters.first,
                                    color: fallbackColor,
                                    size: compactTreeChild ? 24 : 38,
                                  ),
                                )
                              : _AvatarInitialBox(
                                  letter: displayName.isEmpty
                                      ? '?'
                                      : displayName.characters.first,
                                  color: fallbackColor,
                                  size: compactTreeChild ? 24 : 38,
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
                              if (compactTreeChild &&
                                  displayedIpLoc != null)
                                Text(
                                  'IP $displayedIpLoc',
                                  style: textTheme.labelSmall?.copyWith(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                          if (!compactTreeChild && metaLine.isNotEmpty)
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
                    SpringPopupMenuButton<String>(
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
                        if (v == 'query_ip') {
                          _queryIpLocation(context, ref, uidKey, displayName);
                        }
                        if (v == 'show_ip' && effectiveIpLoc != null) {
                          final messenger = ScaffoldMessenger.maybeOf(context);
                          messenger?.hideCurrentSnackBar();
                          messenger?.showSnackBar(
                            SnackBar(
                              content: Text(
                                '$displayName · IP 属地：$effectiveIpLoc',
                              ),
                            ),
                          );
                        }
                        if (v == 'card') onGenerateCard?.call();
                        if (v == 'block') onBlockUser?.call();
                      },
                      itemBuilder: (_) => [
                        SpringPopupMenuItem(
                          value: 'like',
                          icon: Icons.thumb_up_outlined,
                          label: '赞同 (${reply.score})',
                        ),
                        SpringPopupMenuItem(
                          value: 'dislike',
                          icon: Icons.thumb_down_outlined,
                          label: '反对 (${reply.score2 ?? 0})',
                        ),
                        if (uidKey.isNotEmpty && effectiveIpLoc == null)
                          const SpringPopupMenuItem(
                            value: 'query_ip',
                            icon: Icons.location_on_outlined,
                            label: '查 IP 属地',
                          ),
                        if (uidKey.isNotEmpty &&
                            effectiveIpLoc != null &&
                            !showFloorIpLocation)
                          SpringPopupMenuItem(
                            value: 'show_ip',
                            icon: Icons.location_on_outlined,
                            label: 'IP 属地：$effectiveIpLoc',
                          ),
                        if (onGenerateCard != null)
                          const SpringPopupMenuItem(
                            value: 'card',
                            icon: Icons.share_outlined,
                            label: '生成卡片',
                          ),
                        if (onBlockUser != null)
                          const SpringPopupMenuItem(
                            value: 'block',
                            icon: Icons.block,
                            label: '屏蔽此人',
                            destructive: true,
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
                SizedBox(height: compactTreeChild ? 6 : 8),
                NgaHtmlContentView(
                  content: contentOverride ?? reply.content,
                  authorId: reply.authorId,
                  tid: reply.tid,
                  pid: reply.pid,
                  postDateTimestamp: reply.postDateTimestamp,
                  quoteBodyByPid: quoteBodyByPid,
                  onTapLink: onTapLink,
                  onTapQuote: onTapQuote,
                ),
                if (vote != null) ...[
                  const SizedBox(height: 6),
                  PollCard(reply: reply, vote: vote),
                ],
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
                if (showVotes) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _VotePill(
                        icon: Icons.thumb_up_outlined,
                        label: '${reply.score}',
                        tooltip: '赞同',
                        onTap: onLike,
                      ),
                      const SizedBox(width: 8),
                      _VotePill(
                        icon: Icons.thumb_down_outlined,
                        label: (reply.score2 ?? 0) > 0 ? '${reply.score2}' : null,
                        tooltip: '反对',
                        onTap: onDislike,
                      ),
                    ],
                  ),
                ],
                if (reply.commentList.isNotEmpty) ...[
                  if (showVotes) ...[
                    const SizedBox(height: 6),
                    Divider(
                      height: 16,
                      thickness: 0.6,
                      color: scheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ] else
                    const SizedBox(height: 8),
                  _CommentSection(
                    comments: reply.commentList,
                    users: users,
                    onTapCommentUser: onTapCommentUser,
                    onTapLink: onTapLink,
                  ),
                ],
              ],
            ),
          ),
          if (showDivider)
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
  const _AvatarInitialBox({
    required this.letter,
    required this.color,
    this.size = 38,
  });

  final String letter;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      color: color.withValues(alpha: 0.45),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: size <= 26 ? 12 : 16,
          color: Colors.black87,
        ),
      ),
    );
  }
}

/// 赞同 / 反对的圆角浅灰胶囊。
class _VotePill extends StatelessWidget {
  const _VotePill({
    required this.icon,
    required this.onTap,
    this.label,
    this.tooltip,
  });

  final IconData icon;
  final String? label;
  final String? tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.onSurfaceVariant),
          if (label != null) ...[
            const SizedBox(width: 4),
            Text(
              label!,
              style: textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
    return Tooltip(
      message: tooltip ?? '',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: pill,
      ),
    );
  }
}

/// 首字彩色方形头像（无头像时使用）。
class _CommentAvatar extends StatelessWidget {
  const _CommentAvatar({
    required this.size,
    required this.radius,
    required this.name,
    required this.color,
    this.avatarUrl,
  });

  final double size;
  final double radius;
  final String name;
  final Color color;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final letter = name.isEmpty ? '?' : name.characters.first;
    final fallback = Container(
      color: color.withValues(alpha: 0.45),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: size * 0.44,
          color: Colors.black87,
        ),
      ),
    );
    final url = avatarUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: url == null
            ? fallback
            : CachedNetworkImage(
                imageUrl: url,
                width: size,
                height: size,
                memCacheWidth: 120,
                memCacheHeight: 120,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

/// 贴条（评论）区：Re:Source 极简平铺风格，全部展开。
class _CommentSection extends StatelessWidget {
  const _CommentSection({
    required this.comments,
    required this.users,
    this.onTapCommentUser,
    this.onTapLink,
  });

  final List<Reply> comments;
  final Map<String, User> users;
  final void Function(int uid, String? username)? onTapCommentUser;
  final NgaLinkHandler? onTapLink;

  /// 柔和马卡龙色板，按 uid / 昵称稳定哈希取色。
  static const _palette = [
    Color(0xFF90CAF9),
    Color(0xFFA5D6A7),
    Color(0xFFCE93D8),
    Color(0xFFFFCC80),
    Color(0xFF80CBC4),
    Color(0xFFF48FB1),
    Color(0xFFB0BEC5),
    Color(0xFFFFAB91),
  ];

  static final _richRegex = RegExp(r'\[/?[a-zA-Z]|<[a-zA-Z]');

  bool _hasRichMarkup(String content) => _richRegex.hasMatch(content);

  User? _userOf(Reply c) {
    final key = c.authorId?.toString() ?? '';
    if (key.isEmpty) return null;
    return users[key];
  }

  String _displayName(Reply c) {
    final raw = _userOf(c)?.username?.trim() ?? '';
    if (raw.isNotEmpty) return getShowName(raw);
    return c.authorId != null ? 'UID ${c.authorId}' : '匿名用户';
  }

  String? _avatarOf(Reply c) {
    final raw = _userOf(c)?.avatar?.trim() ?? '';
    if (raw.isEmpty) return null;
    final url = normalizeNgaImageUrl(raw);
    return url.startsWith('http') ? url : null;
  }

  Color _colorOf(Reply c) {
    final seed = '${c.authorId ?? ''}|${_displayName(c)}';
    var hash = 0;
    for (final unit in seed.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return _palette[hash % _palette.length];
  }

  void _openUser(Reply c) {
    final uid = c.authorId;
    final handler = onTapCommentUser;
    if (uid == null || handler == null) return;
    handler(uid, _userOf(c)?.username);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    // 标题右侧迷你头像：按贴条作者去重，最多 5 个。
    final seen = <String>{};
    final previews = <Reply>[];
    for (final c in comments) {
      final key = c.authorId?.toString() ?? 'name:${_displayName(c)}';
      if (!seen.add(key)) continue;
      previews.add(c);
      if (previews.length >= 5) break;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 2,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '评论',
              style: textTheme.labelMedium?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              ' · ${comments.length} 条',
              style: textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 2),
            for (final c in previews)
              _CommentAvatar(
                size: 20,
                radius: 4,
                name: _displayName(c),
                color: _colorOf(c),
                avatarUrl: _avatarOf(c),
              ),
          ],
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < comments.length; i++)
          Padding(
            padding: EdgeInsets.only(
              bottom: i == comments.length - 1 ? 0 : 10,
            ),
            child: _buildItem(context, comments[i]),
          ),
      ],
    );
  }

  Widget _buildItem(BuildContext context, Reply c) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final name = _displayName(c);
    final dateText = code_utils.formatCommentDate(
      c.postDateTimestamp,
      c.postDate,
    );
    final bodyStyle =
        textTheme.bodyMedium?.copyWith(
          fontSize: 13.5,
          height: 1.4,
          color: scheme.onSurface,
        ) ??
        TextStyle(fontSize: 13.5, height: 1.4, color: scheme.onSurface);
    final nameStyle = textTheme.labelMedium?.copyWith(
      color: scheme.primary,
      fontWeight: FontWeight.w600,
    );
    final plain = !_hasRichMarkup(c.content);

    final Widget body;
    if (plain) {
      body = Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: name,
              style: nameStyle,
              recognizer: TapGestureRecognizer()..onTap = () => _openUser(c),
            ),
            const TextSpan(text: '  '),
            TextSpan(text: c.content.trim(), style: bodyStyle),
          ],
        ),
        style: bodyStyle,
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => _openUser(c),
            child: Text(name, style: nameStyle),
          ),
          const SizedBox(height: 2),
          NgaHtmlContentView(
            content: c.content,
            authorId: c.authorId,
            tid: c.tid,
            pid: c.pid,
            postDateTimestamp: c.postDateTimestamp,
            isComment: true,
            onTapLink: onTapLink,
          ),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: () => _openUser(c),
          child: _CommentAvatar(
            size: 30,
            radius: 6,
            name: name,
            color: _colorOf(c),
            avatarUrl: _avatarOf(c),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: body),
        if (dateText.isNotEmpty) ...[
          const SizedBox(width: 6),
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text(
              dateText,
              style: TextStyle(
                fontSize: 11.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
