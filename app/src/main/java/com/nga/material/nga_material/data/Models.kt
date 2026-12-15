package com.nga.material.nga_material.data

import kotlinx.serialization.Serializable

@Serializable
data class Forum(
    val fid: Int,
    val name: String,
    val type: Int = 0,
) {
    val key: String get() = "$type:$fid"
}

@Serializable
data class ForumCategory(
    val name: String,
    val forums: List<Forum> = emptyList(),
)

@Serializable
data class Topic(
    val tid: Int? = null,
    val fid: Int? = null,
    val subject: String = "",
    val author: String? = null,
    val authorId: Int? = null,
    val replyCount: Int? = null,
    val lastReplyDate: String? = null,
    val postDateSec: Long? = null,
    val lastPostSec: Long? = null,
    val titleFont: String? = null,
    val typeFlags: Int = 0,
    val hasAttachment: Boolean = false,
)

@Serializable
data class TopicUser(
    val uid: Int = 0,
    val username: String = "",
    val avatar: String = "",
    val reputation: Int = 0,
    val postCount: Int = 0,
    val regDate: String = "",
    val signature: String = "",
) {
    val avatarUrl: String?
        get() {
            val first = avatar.split('|').map { it.trim() }
                .firstOrNull { it.isNotEmpty() } ?: return null
            return if (first.startsWith("http")) first
            else "https://img4.nga.cn/ngabbs/nga_classic/avatar/$first"
        }
}

@Serializable
data class TopicDetailData(
    val tid: Int = 0,
    val fid: Int = 0,
    val subject: String = "",
    val authorId: Int? = null,
    val authorName: String = "",
    val replies: List<Reply> = emptyList(),
    val totalPage: Int = 1,
    val currentPage: Int = 1,
    val voteRaw: String? = null,
    val forumName: String? = null,
    val userList: Map<String, TopicUser> = emptyMap(),
    val hotReplies: List<Int> = emptyList(),
    val perPage: Int = 20,
)

@Serializable
data class Reply(
    val pid: Int? = null,
    val lou: Int? = null,
    val authorId: Int? = null,
    val authorName: String = "",
    val authorAvatar: String? = null,
    val content: String = "",
    val postDate: String? = null,
    val score: Int = 0,
    val score2: Int = 0,
    val tid: Int? = null,
    val comments: List<Comment> = emptyList(),
    val attachments: List<Attachment> = emptyList(),
    val subject: String = "",
    val type: Int? = null,
    val fid: Int? = null,
    val recommend: Int? = null,
    val alterInfo: String? = null,
    val postDateTimestamp: Long? = null,
    val voteRaw: String? = null,
)

@Serializable
data class Comment(
    val pid: Int? = null,
    val authorId: Int? = null,
    val authorName: String = "",
    val authorAvatar: String? = null,
    val content: String = "",
    val postDate: String? = null,
)

@Serializable
data class Attachment(
    val url: String = "",
    val name: String = "",
    val size: String = "",
    val attachUrl: String = "",
    val type: String = "",
    val dscp: String = "",
    val ext: String = "",
)

@Serializable
data class FavoriteFolder(
    val id: String,
    val name: String,
    val length: Int = 0,
    val isDefault: Boolean = false,
)

@Serializable
data class Account(
    val uid: String,
    val cid: String,
    val username: String = "",
    val isDefault: Boolean = false,
    val avatarUrl: String? = null,
)

/** 云端黑名单：用户 UID 列表 + 关键词列表（对照 v1.1.22 block.dart）。 */
data class BlockInfoData(
    val blockUserList: List<String> = emptyList(),
    val blockWordList: List<String> = emptyList(),
) {
    /** 序列化为 NGA 协议串："1\n<words>\n<users>"。 */
    fun toData(): String {
        val sb = StringBuilder()
        if (blockWordList.isNotEmpty() || blockUserList.isNotEmpty()) {
            sb.append("1\n")
            if (blockWordList.isNotEmpty()) sb.append(blockWordList.joinToString(" "))
            if (blockUserList.isNotEmpty()) {
                sb.append('\n').append(blockUserList.joinToString(" "))
            }
        }
        return sb.toString()
    }

    companion object {
        fun parse(raw: String): BlockInfoData {
            if (!raw.startsWith("1\n")) return BlockInfoData()
            val rest = raw.substring(2)
            val gap = rest.indexOf('\n')
            val words: List<String>
            val users: List<String>
            if (gap < 0) {
                words = rest.split(' ').filter { it.isNotEmpty() }
                users = emptyList()
            } else {
                words = rest.substring(0, gap).split(' ').filter { it.isNotEmpty() }
                users = rest.substring(gap + 1).split(' ').filter { it.isNotEmpty() }
            }
            return BlockInfoData(users, words)
        }
    }
}

@Serializable
data class BlockedTopicRule(
    val tid: Int,
    val subject: String = "",
    val mode: String = "collapse",
    val createdAtMs: Long = 0L,
    val expireAtMs: Long = 0L,
)

@Serializable
data class TopicHistory(
    val tid: Int,
    val fid: Int? = null,
    val subject: String = "",
    val author: String? = null,
    val time: Long = 0L,
)

@Serializable
data class SavedTopicRecord(
    val tid: Int,
    val fid: Int? = null,
    val subject: String = "",
    val author: String? = null,
    val savedPages: Int = 0,
    val totalPages: Int = 0,
    val capped: Boolean = false,
    val savedAt: Long = 0L,
    val pages: List<TopicDetailData> = emptyList(),
)

@Serializable
data class UserInfo(
    val uid: Int = 0,
    val username: String = "",
    val signature: String = "",
    val postCount: Int = 0,
    val regDate: String = "",
    val avatarUrl: String? = null,
)

@Serializable
data class NotificationItem(
    val id: String = "",
    val kind: String = "reply",
    val fromUid: Int = 0,
    val fromName: String = "",
    val time: Long = 0L,
    val aboutId: Int = 0,
    val aboutId2: Int = 0,
    val aboutId4: Int = 0,
    val text: String = "",
)

@Serializable
data class MessageConversation(
    val mid: Int = 0,
    val subject: String = "",
    val fromUid: Int = 0,
    val fromUsername: String = "",
    val postsNum: Int = 0,
    val lastModify: Long = 0L,
    val lastFromUsername: String = "",
)

@Serializable
data class MessageItem(
    val id: Int = 0,
    val subject: String = "",
    val content: String = "",
    val addTime: Long = 0L,
    val fromUid: Int = 0,
    val fromUsername: String = "",
)

data class NotificationData(
    val replies: List<NotificationItem> = emptyList(),
    val msgs: List<NotificationItem> = emptyList(),
    val sys: List<NotificationItem> = emptyList(),
    val unread: Int = 0,
    val checkedIn: Boolean = false,
) {
    val all: List<NotificationItem> get() = replies + msgs + sys
}

data class MessageListData(
    val conversations: List<MessageConversation> = emptyList(),
    val currentPage: Int = 1,
    val nextPage: Int = 0,
) {
    val hasMore: Boolean get() = nextPage > currentPage
}

data class MessageDetailData(
    val messages: List<MessageItem> = emptyList(),
    val currentPage: Int = 1,
    val nextPage: Int = 0,
) {
    val hasMore: Boolean get() = nextPage > currentPage
}

data class AppReleaseInfo(
    val tagName: String,
    val name: String,
    val body: String,
    val htmlUrl: String,
    val apkDownloadUrl: String?,
    val apkSize: Long?,
    val publishedAt: String?,
)
