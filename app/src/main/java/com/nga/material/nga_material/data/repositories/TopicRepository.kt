package com.nga.material.nga_material.data.repositories

import com.nga.material.nga_material.core.nga.NameUtils
import com.nga.material.nga_material.core.nga.NgaAppSigner
import com.nga.material.nga_material.core.nga.NgaHtmlTopicParser
import com.nga.material.nga_material.core.nga.NgaHttpClient
import com.nga.material.nga_material.data.Account
import com.nga.material.nga_material.data.Attachment
import com.nga.material.nga_material.data.Comment
import com.nga.material.nga_material.data.FavoriteFolder
import com.nga.material.nga_material.data.Forum
import com.nga.material.nga_material.data.Reply
import com.nga.material.nga_material.data.Topic
import com.nga.material.nga_material.data.TopicDetailData
import com.nga.material.nga_material.data.bool
import com.nga.material.nga_material.data.int
import com.nga.material.nga_material.data.intOrNull
import com.nga.material.nga_material.data.longOrNull
import com.nga.material.nga_material.data.obj
import com.nga.material.nga_material.data.parseJsonObject
import com.nga.material.nga_material.data.str
import com.nga.material.nga_material.data.strOrNull
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.File
import java.net.URLEncoder

data class TopicListData(
    val forumName: String = "",
    val subForums: List<Forum> = emptyList(),
    val topics: List<Topic> = emptyList(),
    val rows: Int = 0,
    val topicRows: Int = 35,
) {
    val maxPage: Int
        get() = if (rows <= 0 || topicRows <= 0) 1 else ((rows + topicRows - 1) / topicRows).coerceAtLeast(1)
}

data class PostResult(val isError: Boolean, val message: String)

data class UploadResult(
    val url: String = "",
    val attachUrl: String = "",
    val name: String = "",
    val check: String = "",
    val raw: String = "",
)

class TopicRepository(
    private val client: NgaHttpClient,
    private val accountProvider: () -> Account? = { client.currentAccount() },
) {
    private val gbk get() = client.gbk

    private fun encode(value: String, charset: java.nio.charset.Charset = Charsets.UTF_8): String =
        URLEncoder.encode(value, charset.name())

    private fun signedFields(
        params: Map<String, String>,
        output: String,
        signParams: String = "",
    ): Map<String, String> {
        val acc = accountProvider()
        return NgaAppSigner.buildSignedFields(
            params = params,
            accessUid = acc?.uid ?: "",
            accessToken = acc?.cid ?: "",
            signParams = signParams,
            output = output,
        )
    }

    suspend fun getTopicList(
        fid: Int? = null,
        type: Int = 0,
        authorId: Int? = null,
        page: Int = 1,
        recommend: Boolean = false,
        searchPost: Boolean = false,
    ): TopicListData {
        val path = buildString {
            append("thread.php?__output=8")
            if (searchPost) append("&searchpost=1")
            if (fid != null) append(if (type == 1) "&stid=$fid" else "&fid=$fid")
            if (authorId != null) append("&authorid=$authorId")
            if (page > 1) append("&page=$page")
            if (recommend) append("&recommend=1&order_by=postdatedesc")
        }
        val raw = client.getText(path, gbk = true)
        return parseTopicList(raw, fid)
    }

    suspend fun searchTopics(keyword: String, fid: Int? = null, page: Int = 1, content: Boolean = false): TopicListData {
        val path = buildString {
            append("thread.php?key=").append(encode(keyword, gbk))
            if (fid != null) append("&fid=$fid")
            append("&page=$page")
            if (content) append("&content=1")
            append("&__output=8")
        }
        val raw = client.getText(path, gbk = true)
        return parseTopicList(raw, fid)
    }

    fun parseTopicList(raw: String, fallbackFid: Int?): TopicListData {
        val root = parseJsonObject(raw) ?: return TopicListData()
        val data = root.obj("data") ?: root
        val forumObj = data.obj("__F") ?: root.obj("__F") ?: JsonObject(emptyMap())
        val forumName = NgaHtmlTopicParser.unescapeHtml(forumObj.str("name"))
        val subForums = parseSubForums(forumObj, fallbackFid)
        val topicContainer = data["__T"] ?: root["__T"]
        val topics = ArrayList<Topic>()
        when (topicContainer) {
            is JsonArray -> {
                for (item in topicContainer) {
                    val obj = item as? JsonObject ?: continue
                    parseTopic(obj, null, fallbackFid)?.let { topics.add(it) }
                }
            }
            is JsonObject -> {
                for ((key, value) in topicContainer) {
                    val obj = value as? JsonObject ?: continue
                    parseTopic(obj, key.toIntOrNull(), fallbackFid)?.let { topics.add(it) }
                }
            }
            else -> Unit
        }
        val rows = data.intOrNull("__ROWS") ?: root.intOrNull("__ROWS") ?: 0
        val topicRows = data.intOrNull("__T__ROWS_PAGE") ?: root.intOrNull("__T__ROWS_PAGE")
            ?: root.intOrNull("__T__ROWS") ?: 35
        return TopicListData(
            forumName = forumName,
            subForums = subForums,
            topics = topics,
            rows = rows,
            topicRows = topicRows,
        )
    }

    private fun parseTopic(obj: JsonObject, fallbackTid: Int?, fallbackFid: Int?): Topic? {
        val tid = obj.intOrNull("tid") ?: fallbackTid ?: return null
        val subject = NgaHtmlTopicParser.unescapeHtml(obj.str("subject"))
        if (subject.isEmpty() && obj.intOrNull("tid") == null) return null
        return Topic(
            tid = tid,
            fid = obj.intOrNull("fid") ?: fallbackFid,
            subject = subject,
            author = obj.strOrNull("author")?.let {
                NameUtils.formatDisplayName(NgaHtmlTopicParser.unescapeHtml(it))
            },
            authorId = obj.intOrNull("authorid"),
            replyCount = obj.intOrNull("replies"),
            lastReplyDate = obj.strOrNull("lastposter") ?: obj.strOrNull("last_postdate"),
            postDateSec = obj.longOrNull("postdate"),
            lastPostSec = obj.longOrNull("lastpost"),
            titleFont = obj.strOrNull("titlefont"),
            typeFlags = obj.intOrNull("type") ?: 0,
            hasAttachment = obj.intOrNull("attachs")?.let { it != 0 }
                ?: obj.strOrNull("attachs")?.let { it.isNotBlank() && it != "0" }
                ?: (obj["attachs"] as? kotlinx.serialization.json.JsonArray)?.isNotEmpty()
                ?: false,
        )
    }

    private fun parseSubForums(forumObj: JsonObject, fallbackFid: Int?): List<Forum> {
        val raw = forumObj["sub_forum"] ?: forumObj["__SUB_FORUM"] ?: return emptyList()
        val list = ArrayList<Forum>()
        when (raw) {
            is JsonObject -> raw.entries.forEach { (key, value) ->
                val obj = value as? JsonObject ?: return@forEach
                val fid = obj.intOrNull("stid") ?: obj.intOrNull("fid") ?: key.toIntOrNull() ?: return@forEach
                val name = obj.str("name")
                if (name.isNotEmpty()) list.add(Forum(fid, name, 1))
            }
            is JsonArray -> raw.forEach { value ->
                val obj = value as? JsonObject ?: return@forEach
                val fid = obj.intOrNull("stid") ?: obj.intOrNull("fid") ?: return@forEach
                val name = obj.str("name")
                if (name.isNotEmpty()) list.add(Forum(fid, name, 1))
            }
            else -> Unit
        }
        return list.distinctBy { it.key }
    }

    suspend fun getFavouriteTopicList(page: Int, folderId: String? = null): TopicListData {
        val folder = if (folderId.isNullOrEmpty()) "" else "&folder=$folderId"
        val raw = client.getText("thread.php?favor=1$folder&__output=8&page=$page", gbk = true)
        return parseTopicList(raw, null)
    }

    suspend fun getTopicDetail(
        tid: Int,
        page: Int = 1,
        pid: Int? = null,
        authorId: Int? = null,
        fid: Int? = null,
    ): TopicDetailData {
        // 优先网页 JSON 通道：数据完整（贴条、真实头像、发帖时间、赞踩与投票）
        val raw = runCatching {
            client.getText(
                "read.php?__output=8&tid=$tid&page=$page" +
                    (authorId?.let { "&authorid=$it" } ?: "") +
                    (pid?.let { "&pid=$it" } ?: ""),
                gbk = true,
            )
        }.getOrDefault("")
        if (raw.isNotBlank()) {
            val parsed = parseTopicDetailJson(raw, tid, fid, page)
            if (parsed != null && parsed.replies.isNotEmpty()) return parsed
        }
        // 降级：官方 App 签名 __output=17 + HTML 解析
        val signed = runCatching {
            val fields = signedFields(
                params = mapOf(
                    "tid" to tid.toString(),
                    "pid" to (pid?.toString() ?: ""),
                    "topid" to "",
                    "authorid" to (authorId?.toString() ?: ""),
                    "opt" to "",
                    "page" to page.toString(),
                    "__localres" to "1",
                ),
                output = "17",
            )
            client.postSigned("${NgaAppSigner.APP_API_BASE_URL}/read.php", fields)
        }.getOrDefault("")
        val signedMap = parseJsonObject(signed)
        val html = signedMap?.str("html", "") ?: ""
        if (html.isNotEmpty()) {
            val parsed = NgaHtmlTopicParser.parseTopicHtml(html, tid, page)
            if (parsed != null) {
                return parsed.copy(tid = tid, fid = fid ?: parsed.fid, currentPage = page)
            }
        }
        throw IllegalStateException("帖子详情加载失败，请检查网络或稍后重试")
    }

    fun parseTopicDetailJson(raw: String, tid: Int, fid: Int?, page: Int): TopicDetailData? {
        val root = parseJsonObject(raw) ?: return null
        val data = root.obj("data") ?: root
        val topicObj = data.obj("__T") ?: root.obj("__T") ?: JsonObject(emptyMap())
        val users = parseUsers(data.obj("__U") ?: root.obj("__U"))
        val replyContainer = data["__R"] ?: root["__R"]
        val replies = ArrayList<Reply>()
        when (replyContainer) {
            is JsonObject -> replyContainer.entries.forEach { (_, value) ->
                val obj = value as? JsonObject ?: return@forEach
                parseReply(obj, users, tid)?.let { replies.add(it) }
            }
            is JsonArray -> replyContainer.forEach { value ->
                val obj = value as? JsonObject ?: return@forEach
                parseReply(obj, users, tid)?.let { replies.add(it) }
            }
            else -> Unit
        }
        if (replies.isEmpty()) return null
        val sorted = replies.sortedBy { it.lou ?: Int.MAX_VALUE }
        val rows = data.intOrNull("__ROWS") ?: root.intOrNull("__ROWS") ?: sorted.size
        val pageRows = data.intOrNull("__R__ROWS_PAGE") ?: root.intOrNull("__R__ROWS_PAGE") ?: 20
        val totalPage = if (pageRows <= 0) 1 else ((rows + pageRows - 1) / pageRows).coerceAtLeast(1)
        val main = sorted.firstOrNull { it.lou == 0 }
        val voteRaw = main?.let { extractVoteRaw(data, it.pid) } ?: data.obj("__T")?.strOrNull("vote")
        return TopicDetailData(
            tid = tid,
            fid = fid ?: topicObj.intOrNull("fid") ?: 0,
            subject = NgaHtmlTopicParser.unescapeHtml(topicObj.str("subject")).ifEmpty { "帖子 #$tid" },
            authorId = main?.authorId ?: topicObj.intOrNull("authorid"),
            authorName = main?.authorName ?: topicObj.str("author"),
            replies = sorted,
            totalPage = totalPage,
            currentPage = page,
            voteRaw = voteRaw,
        )
    }

    private fun extractVoteRaw(data: JsonObject, mainPid: Int?): String? {
        val replyContainer = data["__R"] ?: return null
        if (replyContainer is JsonObject) {
            for ((_, value) in replyContainer) {
                val obj = value as? JsonObject ?: continue
                if (mainPid != null && obj.intOrNull("pid") != mainPid) continue
                val vote = obj.strOrNull("vote")
                if (!vote.isNullOrEmpty()) return vote
            }
        }
        return null
    }

    private data class ParsedUser(val username: String, val avatarUrl: String?)

    private fun parseUsers(container: JsonObject?): Map<Int, ParsedUser> {
        val result = HashMap<Int, ParsedUser>()
        if (container == null) return result
        for ((key, value) in container) {
            val uid = key.toIntOrNull() ?: continue
            val obj = value as? JsonObject ?: continue
            val name = NameUtils.formatDisplayName(
                NgaHtmlTopicParser.unescapeHtml(obj.str("username").ifEmpty { "UID $uid" })
            )
            result[uid] = ParsedUser(name, parseUserAvatar(obj["avatar"]))
        }
        return result
    }

    /** 头像可为字符串或数组；支持 "a|b" 多段格式与相对路径补全。 */
    private fun parseUserAvatar(element: kotlinx.serialization.json.JsonElement?): String? {
        fun normalize(value: String): String? {
            val first = value.split('|').map { it.trim() }
                .firstOrNull { it.isNotEmpty() && (it.contains('.') || it.startsWith("http")) }
                ?: return null
            return if (first.startsWith("http")) first
            else "https://img4.nga.cn/ngabbs/nga_classic/avatar/$first"
        }
        return when (element) {
            is JsonPrimitive -> normalize(element.content)
            is JsonArray -> element.mapNotNull { (it as? JsonPrimitive)?.content }
                .asSequence().mapNotNull { normalize(it) }.firstOrNull()
            else -> null
        }
    }

    private fun parseReply(obj: JsonObject, users: Map<Int, ParsedUser>, tid: Int): Reply? {
        val pid = obj.intOrNull("pid") ?: return null
        val authorId = obj.intOrNull("authorid")
        val comments = ArrayList<Comment>()
        val commentEl = obj["comment"]
        val commentObjs: List<JsonObject> = when (commentEl) {
            is JsonArray -> commentEl.filterIsInstance<JsonObject>()
            is JsonObject -> commentEl.values.filterIsInstance<JsonObject>()
            else -> emptyList()
        }
        for (c in commentObjs) {
            val cUid = c.intOrNull("authorid")
            comments.add(
                Comment(
                    pid = c.intOrNull("pid"),
                    authorId = cUid,
                    authorName = NameUtils.formatDisplayName(
                        NgaHtmlTopicParser.unescapeHtml(c.str("author").ifEmpty { users[cUid]?.username ?: "" })
                    ),
                    authorAvatar = cUid?.let { users[it]?.avatarUrl },
                    content = NgaHtmlTopicParser.unescapeHtml(c.str("content")),
                    postDate = c.strOrNull("postdate"),
                )
            )
        }
        val attachments = ArrayList<Attachment>()
        val attachEl = obj["attachs"]
        val attachObjs: List<JsonObject> = when (attachEl) {
            is JsonArray -> attachEl.filterIsInstance<JsonObject>()
            is JsonObject -> attachEl.values.filterIsInstance<JsonObject>()
            else -> emptyList()
        }
        for (a in attachObjs) {
            val url = a.str("attachurl").ifEmpty { a.str("url") }
            if (url.isNotEmpty()) {
                attachments.add(Attachment(url = url, name = a.str("name"), size = a.str("size")))
            }
        }
        return Reply(
            pid = pid,
            lou = obj.intOrNull("lou"),
            authorId = authorId,
            authorName = NameUtils.formatDisplayName(
                NgaHtmlTopicParser.unescapeHtml(obj.str("author").ifEmpty { authorId?.let { users[it]?.username } ?: "" })
            ),
            authorAvatar = authorId?.let { users[it]?.avatarUrl },
            content = obj.str("content"),
            postDate = obj.strOrNull("postdate"),
            score = obj.int("score"),
            score2 = obj.int("score_2"),
            tid = obj.intOrNull("tid") ?: tid,
            comments = comments,
            attachments = attachments,
        )
    }

    // ---------------- 收藏夹 CRUD ----------------

    private suspend fun postFolderApi(act: String, params: Map<String, String>, output: String): JsonObject {
        val fields = signedFields(params = params, output = output)
        val body = client.postSigned("${NgaAppSigner.APP_API_BASE_URL}/nuke.php?__lib=topic_favor_v2&__act=$act", fields)
        val parsed = parseJsonObject(body)
        if (parsed != null) return parsed
        return JsonObject(mapOf("0" to JsonPrimitive(body)))
    }

    suspend fun getFavoriteFolders(uid: String): List<FavoriteFolder> {
        val map = runCatching {
            postFolderApi("list_folder", mapOf("uid" to uid, "page" to "1"), "12")
        }.getOrNull()
        val folders = ArrayList<FavoriteFolder>()
        val result = map?.get("result") ?: map?.get("0") ?: map
        when (result) {
            is JsonArray -> result.filterIsInstance<JsonObject>().forEach { parseFolder(it)?.let { f -> folders.add(f) } }
            is JsonObject -> result.values.filterIsInstance<JsonObject>().forEach { parseFolder(it)?.let { f -> folders.add(f) } }
            else -> Unit
        }
        if (folders.isEmpty()) {
            return listOf(FavoriteFolder("0", "默认收藏夹", 0, true))
        }
        return folders
    }

    private fun parseFolder(obj: JsonObject): FavoriteFolder? {
        val id = obj.str("id").ifEmpty { obj.str("folder_id") }.ifEmpty { return null }
        val name = obj.str("name").ifEmpty { "收藏夹 $id" }
        val length = obj.intOrNull("length") ?: obj.intOrNull("count") ?: 0
        val isDefault = obj.int("default") == 1 || obj.bool("is_default") || obj.str("default") == "1"
        return FavoriteFolder(id, name, length, isDefault)
    }

    suspend fun createFavoriteFolder(name: String, setDefault: Boolean = false): String? {
        val map = postFolderApi("new_folder", mapOf("name" to name, "opt" to if (setDefault) "0" else "1"), "14")
        return map.strOrNull("0") ?: map.strOrNull("result")
    }

    suspend fun renameFavoriteFolder(folderId: String, newName: String, isDefault: Boolean = false): String? {
        val map = postFolderApi(
            "modify_folder",
            mapOf("id" to folderId, "name" to newName, "opt" to if (isDefault) "0" else "1"),
            "14",
        )
        return map.strOrNull("0") ?: map.strOrNull("result")
    }

    suspend fun deleteFavoriteFolder(folderId: String): String? {
        val map = postFolderApi("del_folder", mapOf("id" to folderId), "14")
        return map.strOrNull("0") ?: map.strOrNull("result")
    }

    suspend fun addFavoriteTopic(tid: Int, folderId: String = "0") {
        client.getText(
            "nuke.php?__lib=topic_favor&__output=8&__act=topic_favor&action=add&tid=$tid&folder=$folderId",
            gbk = true,
        )
    }

    suspend fun removeFavoriteTopic(tid: Int) {
        client.postForm(
            "nuke.php",
            mapOf(
                "__output" to "8",
                "__lib" to "topic_favor",
                "__act" to "topic_favor",
                "action" to "del",
                "page" to "1",
                "tidarray" to tid.toString(),
            ),
            charset = gbk,
            decodeCharset = gbk,
        )
    }

    // ---------------- 发帖 / 回复 / 上传 ----------------

    suspend fun getAuthCode(fid: Int?, tid: Int?, action: String): String? {
        val path = "post.php?__output=8&fid=${fid ?: 0}${tid?.let { "&tid=$it" } ?: ""}&action=$action"
        val raw = client.getText(path, gbk = true)
        return parseJsonObject(raw)?.strOrNull("auth")
    }

    suspend fun uploadAttachment(fid: Int?, file: File): UploadResult {
        val auth = runCatching { getAuthCode(fid, null, "new") }.getOrNull() ?: ""
        val bytes = file.readBytes()
        val fields = mapOf(
            "fid" to (fid?.toString() ?: "0"),
            "auth" to auth,
            "func" to "upload",
            "__output" to "11",
            "attachment_file1_url_utf8_name" to file.name,
            "attachment_file1_auto_size" to "",
            "attachment_file1_watermark" to "",
            "attachment_file1_dscp" to "",
            "attachment_file1_img" to "1",
            "origin_domain" to "bbs.nga.cn",
            "noprefix" to "",
        )
        val raw = runCatching {
            client.uploadMultipart("https://img8.nga.cn/attach.php", fields, "attachment_file1", bytes, file.name)
        }.getOrDefault("")
        val map = parseJsonObject(raw)
        val url = map?.str("url") ?: map?.str("attachurl") ?: map?.str("0") ?: ""
        return UploadResult(
            url = url,
            attachUrl = map?.str("attachurl") ?: "",
            name = map?.str("name") ?: file.name,
            check = map?.str("attachments_check") ?: "",
            raw = raw,
        )
    }

    suspend fun createTopic(
        fid: Int,
        subject: String,
        content: String,
        isAnonymous: Boolean = false,
        attachments: String = "",
        attachmentsCheck: String = "",
    ): PostResult {
        val form = linkedMapOf(
            "step" to "2",
            "post_content" to content,
            "action" to "new",
            "post_subject" to subject,
            "fid" to fid.toString(),
        )
        if (isAnonymous) form["anony"] = "1"
        if (attachments.isNotEmpty()) form["attachments"] = attachments
        if (attachmentsCheck.isNotEmpty()) form["attachments_check"] = attachmentsCheck
        val html = client.postForm(
            "post.php",
            form,
            charset = gbk,
            headers = mapOf("Referer" to client.resolveUrl("post.php?fid=$fid")),
            decodeCharset = gbk,
        )
        return parsePostResultHtml(html)
    }

    suspend fun createReply(
        tid: Int,
        fid: Int,
        subject: String,
        content: String,
        isAnonymous: Boolean = false,
        attachments: String = "",
        attachmentsCheck: String = "",
    ): PostResult {
        val form = linkedMapOf(
            "step" to "2",
            "post_content" to content,
            "tid" to tid.toString(),
            "action" to "reply",
            "post_subject" to subject,
            "fid" to fid.toString(),
        )
        if (isAnonymous) form["anony"] = "1"
        if (attachments.isNotEmpty()) form["attachments"] = attachments
        if (attachmentsCheck.isNotEmpty()) form["attachments_check"] = attachmentsCheck
        val html = client.postForm(
            "post.php",
            form,
            charset = gbk,
            headers = mapOf("Referer" to client.resolveUrl("read.php?tid=$tid")),
            decodeCharset = gbk,
        )
        return parsePostResultHtml(html)
    }

    /** 发贴条（针对某个楼层 pid 的简短回复）。 */
    suspend fun createComment(
        tid: Int,
        fid: Int,
        pid: Int,
        content: String,
        isAnonymous: Boolean = false,
    ): PostResult {
        val form = linkedMapOf(
            "step" to "2",
            "action" to "reply",
            "comment" to "1",
            "tid" to tid.toString(),
            "fid" to fid.toString(),
            "pid" to pid.toString(),
            "post_content" to content,
        )
        if (isAnonymous) form["anony"] = "1"
        val html = client.postForm(
            "post.php",
            form,
            charset = gbk,
            headers = mapOf("Referer" to client.resolveUrl("read.php?tid=$tid")),
            decodeCharset = gbk,
        )
        return parsePostResultHtml(html)
    }

    /** 编辑已发表的帖子/回复。主楼 pid=0，附带标题；回复 pid>0。 */
    suspend fun modifyPost(
        tid: Int,
        fid: Int,
        pid: Int,
        subject: String,
        content: String,
        attachments: String = "",
        attachmentsCheck: String = "",
    ): PostResult {
        val form = linkedMapOf(
            "step" to "2",
            "action" to "modify",
            "tid" to tid.toString(),
            "fid" to fid.toString(),
            "pid" to pid.toString(),
            "post_subject" to subject,
            "post_content" to content,
        )
        if (attachments.isNotEmpty()) form["attachments"] = attachments
        if (attachmentsCheck.isNotEmpty()) form["attachments_check"] = attachmentsCheck
        val html = client.postForm(
            "post.php",
            form,
            charset = gbk,
            headers = mapOf("Referer" to client.resolveUrl("post.php?action=modify&tid=$tid&pid=$pid")),
            decodeCharset = gbk,
        )
        return parsePostResultHtml(html)
    }

    fun parsePostResultHtml(html: String): PostResult {
        val clean = html.replace(Regex("<!--[\\s\\S]*?-->|<[^>]+>"), "").trim()
        val msgInfo = Regex("<!--msginfostart-->([\\s\\S]*?)<!--msginfoend-->", RegexOption.IGNORE_CASE)
            .find(html)?.groupValues?.get(1)?.replace(Regex("<!--[\\s\\S]*?-->|<[^>]+>"), "")?.trim()
        val code = Regex("<!--msgcodestart-->\\s*(-?\\d+)\\s*<!--msgcodeend-->", RegexOption.IGNORE_CASE)
            .find(html)?.groupValues?.get(1)
        val title = Regex("<title>([\\s\\S]*?)</title>", RegexOption.IGNORE_CASE)
            .find(html)?.groupValues?.get(1)?.trim()
        val message = msgInfo?.takeIf { it.isNotEmpty() }
            ?: clean.takeIf { it.isNotEmpty() }?.take(200)
            ?: title
            ?: "操作完成"
        val hasError = html.contains("(ERROR:") || (code != null && code != "0")
        return PostResult(hasError, message)
    }

    // ---------------- 投票 / 赞踩 ----------------

    suspend fun submitVote(tid: Int, voteIds: List<String>): Boolean {
        if (voteIds.isEmpty()) return false
        val voteIdStr = voteIds.joinToString(",")
        val fields = signedFields(
            params = mapOf("raw" to "3", "tid" to tid.toString(), "voteid" to voteIdStr),
            output = "12",
            signParams = "$tid$voteIdStr",
        )
        val body = runCatching {
            client.postSigned("${NgaAppSigner.APP_API_BASE_URL}/app_api.php?__lib=subject&__act=vote", fields)
        }.getOrDefault("")
        if (body.isBlank()) return false
        val map = parseJsonObject(body)
        if (map != null) {
            val code = map.strOrNull("code")
            if (code != null) return code == "0"
            val err = map.strOrNull("error")
            if (err != null) return err == "0"
        }
        return body.contains("\"code\":0") || body.contains("'code':0")
    }

    suspend fun likeReply(tid: Int, pid: Int): Pair<String, Int> = recommendReply(tid, pid, 1)

    suspend fun dislikeReply(tid: Int, pid: Int): Pair<String, Int> = recommendReply(tid, pid, -1)

    private suspend fun recommendReply(tid: Int, pid: Int, value: Int): Pair<String, Int> {
        val raw = client.postForm(
            "nuke.php",
            mapOf(
                "__output" to "8",
                "__lib" to "topic_recommend",
                "__act" to "add",
                "raw" to "3",
                "pid" to pid.toString(),
                "value" to value.toString(),
                "tid" to tid.toString(),
            ),
            charset = gbk,
            decodeCharset = gbk,
        )
        val map = parseJsonObject(raw)
        val message = map?.str("0") ?: ""
        val change = map?.int("1") ?: 0
        return message to change
    }

}
