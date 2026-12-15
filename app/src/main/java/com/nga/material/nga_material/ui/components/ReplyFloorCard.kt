package com.nga.material.nga_material.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Reply
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.size.Size
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.core.nga.BbCodeParser
import com.nga.material.nga_material.core.nga.BbParseContext
import com.nga.material.nga_material.core.nga.NameUtils
import com.nga.material.nga_material.core.nga.NgaHttpClient
import com.nga.material.nga_material.data.Reply
import com.nga.material.nga_material.data.TopicUser
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.max

/**
 * Re:Source 极简分割线楼层组件（1:1 对齐 v1.1.22 reply_card.dart）：
 * - 38dp 圆角矩形头像（10dp 圆角） + 楼主/已关注/备注/热评徽章
 * - 注册年限 · 发帖数 / 用户组 + 相对时间 + #lou + 快速回复 + 更多菜单
 * - BbBlocksView 全特性正文渲染 + 防重附件展示 + 贴条头像叠层评论区
 */
@Composable
fun ReplyFloorCard(
    vm: AppViewModel,
    reply: Reply,
    user: TopicUser?,
    groupName: String?,
    topicAuthorId: Int?,
    tid: Int,
    users: Map<String, TopicUser> = emptyMap(),
    isHot: Boolean = false,
    highlighted: Boolean = false,
    isFilteringAuthor: Boolean = false,
    parseContext: BbParseContext = BbParseContext(
        authorId = reply.authorId,
        tid = tid,
        pid = reply.pid,
        postDateTimestamp = reply.postDateTimestamp,
    ),
    onOpenImage: (String) -> Unit,
    onOpenPid: (Int) -> Unit,
    onOpenTid: (Int) -> Unit = {},
    onOpenFid: (Int, Int) -> Unit = { _, _ -> },
    onOpenUser: (Int?, String?) -> Unit = { _, _ -> },
    onAvatarMenuOpenProfile: () -> Unit,
    onAvatarViewOriginal: () -> Unit,
    onToggleOnlyAuthor: () -> Unit,
    onSendMessage: (String) -> Unit,
    onToggleFollow: (String, String) -> Unit,
    onEditNote: (String, String) -> Unit,
    onBlockUser: (String) -> Unit,
    onLike: () -> Unit,
    onDislike: () -> Unit,
    onReply: () -> Unit,
    onComment: () -> Unit,
    onEdit: () -> Unit,
    onShareCard: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val scheme = MaterialTheme.colorScheme
    val contentFontScale = vm.settings.fontScale
    val lineHeight = vm.settings.lineHeight
    val uid = reply.authorId?.toString().orEmpty()
    val rawName = user?.username?.takeIf { it.isNotBlank() } ?: reply.authorName
    val authorName = if (rawName.isBlank()) "匿名用户" else NameUtils.formatDisplayName(rawName)
    val userNote = vm.settings.userNotes[uid]?.takeIf { it.isNotBlank() }
    val displayName = userNote?.let { "$authorName（$it）" } ?: authorName
    val followed = uid.isNotEmpty() && vm.settings.followedUsers.containsKey(uid)
    val isOp = topicAuthorId != null && reply.authorId != null && reply.authorId == topicAuthorId && (reply.lou ?: 0) != 0
    val floorLabel = if ((reply.lou ?: 0) == 0) "主楼" else "#${reply.lou}"
    val timeText = formatFloorTime(reply.postDateTimestamp, reply.postDate)
    val metaLine = remember(user, groupName) { buildUserMetaLine(user, groupName) }
    val avatarUrl = user?.avatarUrl ?: reply.authorAvatar

    val nonDuplicateAttachments = remember(reply.attachments, reply.content) {
        reply.attachments.filter { att ->
            val rawUrl = att.attachUrl.ifBlank { att.url }.trim()
            if (rawUrl.isEmpty()) return@filter false
            val fileNameToken = rawUrl.substringAfterLast('/')
            !reply.content.contains(rawUrl) && (fileNameToken.isEmpty() || !reply.content.contains(fileNameToken))
        }
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .background(if (highlighted) scheme.primaryContainer.copy(alpha = 0.24f) else Color.Transparent),
    ) {
        Column(modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp)) {
            // 1) 作者头部栏
            Row(verticalAlignment = Alignment.CenterVertically) {
                var avatarMenu by remember { mutableStateOf(false) }
                Box {
                    UserAvatar(
                        uid = uid,
                        name = authorName,
                        avatarUrl = avatarUrl,
                        size = 38,
                        cornerRadius = 10,
                    )
                    Box(
                        modifier = Modifier
                            .matchParentSize()
                            .clip(RoundedCornerShape(10.dp))
                            .clickable { avatarMenu = true },
                    )
                    DropdownMenu(expanded = avatarMenu, onDismissRequest = { avatarMenu = false }) {
                        DropdownMenuItem(
                            text = { Text("查看资料") },
                            onClick = { avatarMenu = false; onAvatarMenuOpenProfile() },
                        )
                        DropdownMenuItem(
                            text = { Text("查看头像原图") },
                            onClick = { avatarMenu = false; onAvatarViewOriginal() },
                        )
                        DropdownMenuItem(
                            text = { Text(if (isFilteringAuthor) "查看全部楼层" else "只看此人") },
                            onClick = { avatarMenu = false; onToggleOnlyAuthor() },
                        )
                        DropdownMenuItem(
                            text = { Text("发送私信") },
                            onClick = {
                                avatarMenu = false
                                if (uid.isNotEmpty()) onSendMessage(uid) else vm.emit("该楼层无用户信息")
                            },
                        )
                        DropdownMenuItem(
                            text = { Text(if (followed) "取消关注" else "关注此人") },
                            onClick = {
                                avatarMenu = false
                                if (uid.isNotEmpty()) onToggleFollow(uid, authorName) else vm.emit("该楼层无用户信息")
                            },
                        )
                        DropdownMenuItem(
                            text = { Text(if (userNote != null) "修改备注" else "添加备注") },
                            onClick = {
                                avatarMenu = false
                                if (uid.isNotEmpty()) onEditNote(uid, vm.settings.userNotes[uid] ?: "") else vm.emit("该楼层无用户信息")
                            },
                        )
                        DropdownMenuItem(
                            text = { Text("屏蔽此人") },
                            onClick = {
                                avatarMenu = false
                                if (uid.isNotEmpty()) onBlockUser(uid) else vm.emit("该楼层无用户信息")
                            },
                        )
                    }
                }

                Spacer(Modifier.width(10.dp))

                Column(modifier = Modifier.weight(1f)) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                    ) {
                        Text(
                            text = displayName,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 14.sp,
                            color = scheme.onSurface,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier
                                .weight(1f, fill = false)
                                .clickable { onAvatarMenuOpenProfile() },
                        )
                        if (isOp) {
                            FloorBadge("楼主", scheme.primaryContainer, scheme.onPrimaryContainer)
                        }
                        if (followed) {
                            FloorBadge("关注", scheme.secondaryContainer, scheme.onSecondaryContainer)
                        }
                        if (isHot) {
                            FloorBadge("热评", scheme.errorContainer, scheme.onErrorContainer)
                        }
                    }
                    if (metaLine.isNotEmpty()) {
                        Text(
                            text = metaLine,
                            fontSize = 11.5.sp,
                            color = scheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }

                Spacer(Modifier.width(6.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (timeText.isNotEmpty()) {
                        Text(
                            text = timeText,
                            fontSize = 11.5.sp,
                            color = scheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.width(6.dp))
                    }
                    Text(
                        text = floorLabel,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = scheme.onSurfaceVariant,
                    )
                    IconButton(
                        onClick = onReply,
                        modifier = Modifier.size(30.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Default.Reply,
                            contentDescription = "回复该楼层",
                            tint = scheme.onSurfaceVariant,
                            modifier = Modifier.size(17.dp),
                        )
                    }
                    var moreMenu by remember { mutableStateOf(false) }
                    Box {
                        IconButton(
                            onClick = { moreMenu = true },
                            modifier = Modifier.size(28.dp),
                        ) {
                            Icon(
                                imageVector = Icons.Default.MoreVert,
                                contentDescription = "更多操作",
                                tint = scheme.onSurfaceVariant,
                                modifier = Modifier.size(17.dp),
                            )
                        }
                        DropdownMenu(expanded = moreMenu, onDismissRequest = { moreMenu = false }) {
                            DropdownMenuItem(
                                text = { Text("赞同 (${reply.score})") },
                                onClick = { moreMenu = false; onLike() },
                            )
                            DropdownMenuItem(
                                text = { Text("反对 (${reply.score2})") },
                                onClick = { moreMenu = false; onDislike() },
                            )
                            DropdownMenuItem(
                                text = { Text("发贴条") },
                                onClick = { moreMenu = false; onComment() },
                            )
                            if (reply.authorId != null && reply.authorId.toString() == vm.defaultAccount?.uid) {
                                DropdownMenuItem(
                                    text = { Text("编辑此楼") },
                                    onClick = { moreMenu = false; onEdit() },
                                )
                            }
                            if (onShareCard != null) {
                                DropdownMenuItem(
                                    text = { Text("生成分享卡片") },
                                    onClick = { moreMenu = false; onShareCard() },
                                )
                            }
                            if (uid.isNotEmpty()) {
                                DropdownMenuItem(
                                    text = { Text("屏蔽用户") },
                                    onClick = { moreMenu = false; onBlockUser(uid) },
                                )
                            }
                        }
                    }
                }
            }

            // 2) 回帖小标题
            if ((reply.lou ?: 0) != 0 && reply.subject.isNotBlank()) {
                Spacer(Modifier.height(6.dp))
                Text(
                    text = reply.subject,
                    fontWeight = FontWeight.SemiBold,
                    fontSize = 15.sp,
                    color = scheme.onSurface,
                )
            }

            // 3) 正文 BBCode / HTML 渲染
            Spacer(Modifier.height(8.dp))
            BbBlocksView(
                raw = reply.content,
                fontScale = contentFontScale,
                lineHeightMult = lineHeight,
                onOpenImage = onOpenImage,
                onOpenPid = onOpenPid,
                onOpenTid = onOpenTid,
                onOpenFid = onOpenFid,
                onOpenUser = onOpenUser,
                parseContext = parseContext,
            )

            // 4) 防重附件展示
            if (nonDuplicateAttachments.isNotEmpty()) {
                Spacer(Modifier.height(8.dp))
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    for (att in nonDuplicateAttachments) {
                        val rawUrl = att.attachUrl.ifBlank { att.url }
                        val fullUrl = normalizeImageUrl(rawUrl)
                        val isImage = att.type == "img" ||
                            Regex("""^(?:png|jpe?g|gif|webp)$""", RegexOption.IGNORE_CASE).matches(att.ext) ||
                            Regex("""\.(?:png|jpe?g|gif|webp)(?:[?#].*)?$""", RegexOption.IGNORE_CASE).containsMatchIn(fullUrl)
                        if (isImage) {
                            val context = LocalContext.current
                            val request = remember(fullUrl) {
                                ImageRequest.Builder(context)
                                    .data(fullUrl)
                                    .size(Size.ORIGINAL)
                                    .addHeader("Referer", NgaHttpClient.IMAGE_REFERER)
                                    .addHeader("User-Agent", NgaHttpClient.USER_AGENT)
                                    .crossfade(true)
                                    .build()
                            }
                            AsyncImage(
                                model = request,
                                contentDescription = att.dscp.ifBlank { att.name },
                                contentScale = ContentScale.Fit,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(8.dp))
                                    .clickable { onOpenImage(fullUrl) },
                            )
                        } else {
                            Surface(
                                color = scheme.surfaceContainerHigh,
                                shape = RoundedCornerShape(8.dp),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable { onOpenImage(fullUrl) },
                            ) {
                                Text(
                                    text = "📎 ${att.name.ifBlank { "附件" }} (${att.ext})",
                                    fontSize = 12.5.sp,
                                    color = scheme.primary,
                                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                                )
                            }
                        }
                    }
                }
            }

            // 5) 修改痕迹提示
            if (!reply.alterInfo.isNullOrBlank()) {
                Spacer(Modifier.height(6.dp))
                Text(
                    text = reply.alterInfo,
                    fontSize = 11.sp,
                    fontStyle = FontStyle.Italic,
                    color = scheme.onSurfaceVariant,
                )
            }

            // 6) 赞同 / 反对计数药丸 + 贴条/回复/编辑快捷按钮
            Spacer(Modifier.height(10.dp))
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Surface(
                    shape = RoundedCornerShape(99.dp),
                    color = scheme.surfaceContainerHigh,
                    modifier = Modifier
                        .clip(RoundedCornerShape(99.dp))
                        .clickable(onClick = onLike),
                ) {
                    Text(
                        text = "▲ 赞同 ${reply.score}",
                        fontSize = 12.sp,
                        color = scheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                    )
                }
                if (reply.score2 > 0) {
                    Surface(
                        shape = RoundedCornerShape(99.dp),
                        color = scheme.surfaceContainerHigh,
                        modifier = Modifier
                            .clip(RoundedCornerShape(99.dp))
                            .clickable(onClick = onDislike),
                    ) {
                        Text(
                            text = "▼ ${reply.score2}",
                            fontSize = 12.sp,
                            color = scheme.onSurfaceVariant,
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                        )
                    }
                }
                Spacer(Modifier.weight(1f))
                Text(
                    text = "贴条",
                    fontSize = 12.sp,
                    color = scheme.primary,
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .clickable(onClick = onComment)
                        .padding(horizontal = 6.dp, vertical = 3.dp),
                )
                if (reply.authorId != null && reply.authorId.toString() == vm.defaultAccount?.uid) {
                    Text(
                        text = "编辑",
                        fontSize = 12.sp,
                        color = scheme.primary,
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .clickable(onClick = onEdit)
                            .padding(horizontal = 6.dp, vertical = 3.dp),
                    )
                }
            }

            // 7) 贴条评论区（1:1 Re:Source 扁平头像叠层 + 行内列表）
            if (reply.comments.isNotEmpty()) {
                Spacer(Modifier.height(10.dp))
                HorizontalDivider(thickness = 0.5.dp, color = scheme.outlineVariant.copy(alpha = 0.5f))
                Spacer(Modifier.height(8.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "评论 · ${reply.comments.size} 条",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = scheme.onSurfaceVariant,
                        modifier = Modifier.weight(1f),
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                        for (c in reply.comments.take(4)) {
                            val cUid = c.authorId?.toString().orEmpty()
                            val cUser = users[cUid]
                            val cName = cUser?.username?.takeIf { it.isNotBlank() }?.let { NameUtils.formatDisplayName(it) }
                                ?: c.authorName.ifBlank { "匿名" }
                            UserAvatar(
                                uid = cUid,
                                name = cName,
                                avatarUrl = cUser?.avatarUrl ?: c.authorAvatar,
                                size = 20,
                                cornerRadius = 4,
                            )
                        }
                    }
                }
                Spacer(Modifier.height(8.dp))
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    for (comment in reply.comments) {
                        val cUid = comment.authorId?.toString().orEmpty()
                        val cUser = users[cUid]
                        val cName = cUser?.username?.takeIf { it.isNotBlank() }?.let { NameUtils.formatDisplayName(it) }
                            ?: comment.authorName.ifBlank { "匿名" }
                        val cAvatar = cUser?.avatarUrl ?: comment.authorAvatar
                        Row(verticalAlignment = Alignment.Top) {
                            UserAvatar(
                                uid = cUid,
                                name = cName,
                                avatarUrl = cAvatar,
                                size = 30,
                                cornerRadius = 6,
                                modifier = Modifier.clickable(enabled = comment.authorId != null) {
                                    onOpenUser(comment.authorId, cName)
                                },
                            )
                            Spacer(Modifier.width(8.dp))
                            Column(modifier = Modifier.weight(1f)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text(
                                        text = cName,
                                        fontWeight = FontWeight.SemiBold,
                                        color = scheme.primary,
                                        fontSize = 12.5.sp,
                                        modifier = Modifier
                                            .weight(1f)
                                            .clickable(enabled = comment.authorId != null) {
                                                onOpenUser(comment.authorId, cName)
                                            },
                                    )
                                    val cDate = formatCommentDateText(comment.postDate)
                                    if (cDate.isNotEmpty()) {
                                        Text(
                                            text = cDate,
                                            fontSize = 10.5.sp,
                                            color = scheme.onSurfaceVariant,
                                        )
                                    }
                                }
                                Spacer(Modifier.height(2.dp))
                                BbBlocksView(
                                    raw = BbCodeParser.cleanCommentContent(comment.content),
                                    fontScale = contentFontScale * 0.88,
                                    lineHeightMult = lineHeight,
                                    onOpenImage = onOpenImage,
                                    onOpenPid = onOpenPid,
                                    onOpenTid = onOpenTid,
                                    onOpenFid = onOpenFid,
                                    onOpenUser = onOpenUser,
                                    compact = true,
                                )
                            }
                        }
                    }
                }
            }
        }
        HorizontalDivider(thickness = 0.5.dp, color = scheme.outlineVariant.copy(alpha = 0.45f))
    }
}

@Composable
private fun FloorBadge(text: String, bg: Color, fg: Color) {
    Text(
        text = text,
        fontSize = 10.sp,
        fontWeight = FontWeight.SemiBold,
        color = fg,
        modifier = Modifier
            .clip(RoundedCornerShape(5.dp))
            .background(bg)
            .padding(horizontal = 5.dp, vertical = 1.dp),
    )
}

private fun formatCountCompact(count: Int): String = when {
    count >= 10000 -> String.format(Locale.ROOT, "%.1fW", count / 10000.0)
    count >= 1000 -> String.format(Locale.ROOT, "%.1fK", count / 1000.0)
    else -> count.toString()
}

private fun buildUserMetaLine(user: TopicUser?, groupName: String?): String {
    val parts = ArrayList<String>()
    val regSec = user?.regDate?.toLongOrNull()
    if (regSec != null && regSec > 0L) {
        val nowMs = System.currentTimeMillis()
        val years = max(0, ((nowMs - regSec * 1000L) / (365L * 86400L * 1000L)).toInt())
        parts.add(if (years <= 0) "注册<1年" else "注册${years}年")
    }
    if (user != null && user.postCount > 0) {
        parts.add("发帖 ${formatCountCompact(user.postCount)}")
    } else if (!groupName.isNullOrBlank()) {
        parts.add(groupName)
    }
    return parts.joinToString(" · ")
}

private fun formatFloorTime(timestampSec: Long?, rawPostDate: String?): String {
    if (timestampSec != null && timestampSec > 0L) {
        return formatRelativeTime(timestampSec)
    }
    return formatPostDate(rawPostDate)
}

private fun formatCommentDateText(raw: String?): String {
    if (raw.isNullOrBlank()) return ""
    val m = Regex("""(\d{4})-(\d{1,2})-(\d{1,2})""").find(raw)
    if (m != null) {
        val y = m.groupValues[1]
        val mo = m.groupValues[2].toIntOrNull() ?: return raw
        val d = m.groupValues[3].toIntOrNull() ?: return raw
        return "${y}年${mo}月${d}日"
    }
    val ts = raw.trim().toLongOrNull()
    if (ts != null && ts > 1_000_000_000L) {
        return SimpleDateFormat("yyyy年M月d日", Locale.getDefault()).format(Date(ts * 1000L))
    }
    return raw.trim()
}
