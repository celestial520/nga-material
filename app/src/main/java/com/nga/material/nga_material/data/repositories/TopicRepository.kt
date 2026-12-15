package com.nga.material.nga_material.data.repositories

import com.nga.material.nga_material.core.AppLogger
import com.nga.material.nga_material.core.NgaPresets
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
    val attachments: String = "",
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
        val parentEl = obj["parent"]
        val parentName = when (parentEl) {
            is JsonObject -> NgaHtmlTopicParser.unescapeHtml(parentEl.str("2")).ifEmpty { null }
            is JsonPrimitive -> parentEl.content.takeIf { it.isNotBlank() }?.let { NgaHtmlTopicParser.unescapeHtml(it) }
            else -> null
        }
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
                ?: (obj["attachs"] as? JsonArray)?.isNotEmpty()
                ?: false,
            topicMisc = obj.strOrNull("topic_misc"),
            lastPoster = obj.strOrNull("lastposter")?.let {
                NameUtils.formatDisplayName(NgaHtmlTopicParser.unescapeHtml(it))
            },
            parentName = parentName,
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

    /**
     * 帖子详情加载策略链（1:1 复刻 v1.1.22 _TopicFetchStrategy）：
     * 1) APP_SIGNED_HTML 官方 App 签名 HTML 主通道 __output=17
     * 2) DESKTOP_HTML  桌面网页 HTML（GB18030/UTF-8 自适应）
     * 3) VERBOSE_JSON  __output=11 JSON
     * 4) GUEST_NO_COOKIE 无 Cookie 公开帖子兜底
     * Web JSON __output=8 绝不再作为主通道。
     */
    suspend fun getTopicDetail(
        tid: Int,
        page: Int = 1,
        pid: Int? = null,
        authorId: Int? = null,
        fid: Int? = null,
    ): TopicDetailData {
        val query = buildString {
            append("tid=$tid&page=$page")
            authorId?.let { append("&authorid=$it") }
            pid?.let { append("&pid=$it") }
        }
        return fetchTopicDetailWithFallback(
            baseQuery = query,
            tid = tid,
            pid = pid,
            authorId = authorId,
            page = page,
            fid = fid,
        )
    }

    /** 按楼层 pid 定位帖子，与主通道走同一策略链。 */
    suspend fun getTopicByPid(pid: Int, page: Int = 1, fid: Int? = null): TopicDetailData {
        return fetchTopicDetailWithFallback(
            baseQuery = "pid=$pid",
            pid = pid,
            page = page,
            fid = fid,
        )
    }

    private suspend fun fetchTopicDetailWithFallback(
        baseQuery: String,
        tid: Int? = null,
        pid: Int? = null,
        authorId: Int? = null,
        page: Int,
        fid: Int? = null,
    ): TopicDetailData {
        var firstError: Throwable? = null

        // 1) 官方 App 签名 HTML 主通道
        try {
            val parsed = fetchByAppSignedHtml(tid, pid, authorId, page)
            if (parsed != null) {
                AppLogger.info("TopicRepo", "帖子详情通过官方 App 通道加载成功 ($baseQuery)")
                return normalizeDetail(parsed, tid, pid, fid, page)
            }
        } catch (e: Exception) {
            firstError = firstError ?: e
            AppLogger.warn("TopicRepo", "APP_SIGNED_HTML 失败 ($baseQuery)", e.message ?: "")
        }

        // 2) 桌面网页 HTML 兜底
        try {
            val html = client.getText(
                "read.php?$baseQuery",
                gbk = false, // 自适应解码：Content-Type 声明 GBK 时自动用中文字符集
                headers = mapOf("Connection" to "close"),
                uaOverride = NgaPresets.DESKTOP_UA,
            )
            val parsed = NgaHtmlTopicParser.parseTopicHtml(html, tid, page)
            if (parsed != null && parsed.replies.isNotEmpty()) {
                AppLogger.info("TopicRepo", "帖子详情通过桌面网页 HTML 兜底加载成功 ($baseQuery)")
                return normalizeDetail(parsed, tid, pid, fid, page)
            }
        } catch (e: Exception) {
            firstError = firstError ?: e
            AppLogger.warn("TopicRepo", "DESKTOP_HTML 失败 ($baseQuery)", e.message ?: "")
        }

        // 3) VERBOSE_JSON __output=11
        try {
            val raw = client.getText(
                "read.php?__output=11&$baseQuery",
                gbk = true,
                headers = mapOf("Connection" to "close", "User-Agent" to NgaPresets.WINDOWS_PHONE_UA),
            )
            val parsed = parseTopicDetailJson(raw, tid ?: 0, fid, page)
            if (parsed != null && parsed.replies.isNotEmpty()) {
                AppLogger.info("TopicRepo", "帖子详情通过 VERBOSE_JSON 兜底加载成功 ($baseQuery)")
                return normalizeDetail(parsed, tid, pid, fid, page)
            }
        } catch (e: Exception) {
            firstError = firstError ?: e
            AppLogger.warn("TopicRepo", "VERBOSE_JSON 失败 ($baseQuery)", e.message ?: "")
        }

        // 4) GUEST_NO_COOKIE 无 Cookie 公开帖子兜底 + 截断容错
        try {
            val raw = client.getText(
                "read.php?__output=8&$baseQuery",
                gbk = true,
                withCookie = false,
                headers = mapOf("Connection" to "close"),
            )
            val parsed = parseTopicDetailJson(raw, tid ?: 0, fid, page)
            if (parsed != null && parsed.replies.isNotEmpty()) {
                AppLogger.warn("TopicRepo", "帖子详情通过 GUEST_NO_COOKIE 兜底加载成功 ($baseQuery)")
                return normalizeDetail(parsed, tid, pid, fid, page)
            }
        } catch (e: Exception) {
            firstError = firstError ?: e
            AppLogger.warn("TopicRepo", "GUEST_NO_COOKIE 失败 ($baseQuery)", e.message ?: "")
        }

        throw IllegalStateException(
            "帖子详情加载失败，请检查网络或稍后重试",
            firstError,
        )
    }

    private fun normalizeDetail(
        parsed: TopicDetailData,
        tid: Int?,
        pid: Int?,
        fid: Int?,
        page: Int,
    ): TopicDetailData {
        val pidHint = if (parsed.tid == 0) tid else null
        return parsed.copy(
            tid = if (parsed.tid != 0) parsed.tid else (tid ?: 0),
            fid = fid?.takeIf { it > 0 } ?: parsed.fid,
            currentPage = page,
        )
    }

    /** 官方 App 签名通道：POST ngabbs.com/read.php + __output=17，UTF-8 解码，JSON 包 html 交解析器。 */
    private suspend fun fetchByAppSignedHtml(
        tid: Int?,
        pid: Int?,
        authorId: Int?,
        page: Int,
    ): TopicDetailData? {
        val fields = signedFields(
            params = mapOf(
                "tid" to (tid?.toString() ?: ""),
                "pid" to (pid?.toString() ?: ""),
                "topid" to "",
                "authorid" to (authorId?.toString() ?: ""),
                "opt" to "",
                "page" to page.toString(),
                "__localres" to "1",
            ),
            output = "17",
        )
        val body = client.postSigned("${NgaAppSigner.APP_API_BASE_URL}/read.php", fields)
        val map = parseJsonObject(body) ?: throw IllegalStateException("官方 App 通道返回非 JSON")
        if (map.str("error_code") == "15") {
            throw IllegalStateException("访问过于频繁，请稍后再试")
        }
        val html = map.str("html", "")
        val template = map.str("template", "")
        val msg = map.str("msg", "")
        if (html.isEmpty()) {
            if (msg.isNotEmpty()) throw IllegalStateException(msg)
            throw IllegalStateException("官方 App 通道返回空内容")
        }
        val looksLikeError = template == "std_error" ||
            (html.contains("<!--msginfostart-->") && !html.contains("commonui.postArg.proc("))
        if (looksLikeError) {
            val text = extractMsgInfo(html) ?: msg.ifEmpty { "NGA 返回错误页面" }
            throw IllegalStateException(text)
        }
        val parsed = NgaHtmlTopicParser.parseTopicHtml(html, tid, page)
        if (parsed == null) {
            if (pid != null && template == "read") throw IllegalStateException("目标楼层已删除或不可见")
            throw IllegalStateException("官方 App 通道 HTML 未提取到有效楼层")
        }
        return parsed
    }

    private fun extractMsgInfo(html: String): String? {
        val raw = Regex("<!--msginfostart-->([\\s\\S]*?)<!--msginfoend-->", RegexOption.IGNORE_CASE)
            .find(html)?.groupValues?.get(1) ?: return null
        val text = raw.replace(Regex("<!--[\\s\\S]*?-->|<[^>]+>"), "").trim()
        return text.takeIf { it.isNotEmpty() }
    }

    fun parseTopicDetailJson(raw: String, tid: Int, fid: Int?, page: Int): TopicDetailData? {
        val root = parseJsonObject(raw) ?: return null
        val data = root.obj("data") ?: root
        val topicObj = data.obj("__T") ?: root.obj("__T") ?: JsonObject(emptyMap())
        val usersObj = data.obj("__U") ?: root.obj("__U")
        val users = parseUsers(usersObj)
        val groupList = parseGroups(usersObj)
        val topicUsers = users.entries.associate { (uid, u) -> uid.toString() to u }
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
        val hotReplies = topicObj.obj("post_misc_var")?.strOrNull("17")
            ?.split(',')?.mapNotNull { it.trim().toIntOrNull() } ?: emptyList()
        return TopicDetailData(
            tid = topicObj.intOrNull("tid") ?: tid,
            fid = fid ?: topicObj.intOrNull("fid") ?: 0,
            subject = NgaHtmlTopicParser.unescapeHtml(topicObj.str("subject")).ifEmpty { "帖子 #$tid" },
            authorId = main?.authorId ?: topicObj.intOrNull("authorid"),
            authorName = NameUtils.formatDisplayName(main?.authorName ?: topicObj.str("author")),
            replies = sorted,
            totalPage = totalPage,
            currentPage = page,
            voteRaw = voteRaw,
            forumName = NgaHtmlTopicParser.unescapeHtml(data.obj("__F")?.str("name") ?: "").ifEmpty { null },
            userList = topicUsers,
            groupList = groupList,
            hotReplies = hotReplies,
            perPage = pageRows,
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

    private fun parseGroups(usersContainer: JsonObject?): Map<String, String> {
        val groupsEl = usersContainer?.get("__GROUPS") as? JsonObject ?: return emptyMap()
        val out = LinkedHashMap<String, String>()
        for ((gid, gVal) in groupsEl) {
            val gName = when (gVal) {
                is JsonObject -> gVal.str("0").ifEmpty { gVal.str("name") }
                is JsonArray -> (gVal.firstOrNull() as? JsonPrimitive)?.content.orEmpty()
                else -> ""
            }
            if (gName.isNotEmpty()) out[gid] = NgaHtmlTopicParser.unescapeHtml(gName)
        }
        return out
    }

    private fun parseUsers(container: JsonObject?): Map<Int, com.nga.material.nga_material.data.TopicUser> {
        val result = HashMap<Int, com.nga.material.nga_material.data.TopicUser>()
        if (container == null) return result
        for ((key, value) in container) {
            val uid = key.toIntOrNull() ?: continue
            val obj = value as? JsonObject ?: continue
            val name = NameUtils.formatDisplayName(
                NgaHtmlTopicParser.unescapeHtml(obj.str("username").ifEmpty { "UID $uid" })
            )
            result[uid] = com.nga.material.nga_material.data.TopicUser(
                uid = uid,
                username = name,
                avatar = extractRawAvatarString(obj["avatar"]),
                reputation = obj.str("reputation").toIntOrNull() ?: 0,
                postCount = obj.intOrNull("postnum") ?: 0,
                regDate = obj.intOrNull("regdate")?.toString() ?: "",
                signature = obj.str("signature"),
                groupId = obj.intOrNull("groupid") ?: 0,
                memberId = obj.intOrNull("memberid") ?: 0,
                credit = obj.intOrNull("credit") ?: 0,
                medal = obj.str("medal"),
                honor = obj.str("honor"),
                money = obj.intOrNull("money") ?: 0,
            )
        }
        return result
    }

    private fun extractRawAvatarString(element: kotlinx.serialization.json.JsonElement?): String =
        when (element) {
            is JsonPrimitive -> element.content
            is JsonArray -> element.mapNotNull { (it as? JsonPrimitive)?.content }
                .firstOrNull { com.nga.material.nga_material.core.nga.NgaDomains.parseAvatarUrl(it) != null }
                .orEmpty()
            else -> ""
        }

    private fun parseReply(
        obj: JsonObject,
        users: Map<Int, com.nga.material.nga_material.data.TopicUser>,
        tid: Int,
    ): Reply? {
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
                attachments.add(
                    Attachment(
                        url = url,
                        attachUrl = a.str("attachurl").ifEmpty { url },
                        name = a.str("name"),
                        size = a.str("size"),
                        type = a.str("type"),
                        dscp = a.str("dscp"),
                        ext = a.str("ext"),
                    )
                )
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
            subject = NgaHtmlTopicParser.unescapeHtml(obj.str("subject")),
            type = obj.intOrNull("type"),
            fid = obj.intOrNull("fid"),
            recommend = obj.intOrNull("recommend"),
            alterInfo = obj.strOrNull("alterinfo")?.takeIf { it.isNotEmpty() },
            postDateTimestamp = obj.longOrNull("postdatetimestamp"),
            voteRaw = obj.strOrNull("vote")?.takeIf { it.isNotEmpty() },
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
            mapOf("folder" to folderId, "name" to newName, "opt" to if (isDefault) "0" else "1"),
            "14",
        )
        return map.strOrNull("0") ?: map.strOrNull("result")
    }

    suspend fun deleteFavoriteFolder(folderId: String): String? {
        val map = postFolderApi("del_folder", mapOf("folder" to folderId), "14")
        return map.strOrNull("0") ?: map.strOrNull("result")
    }

    suspend fun addTopicToFolder(tid: Int, folderId: String? = null): String? {
        val params = linkedMapOf("tid" to tid.toString(), "pid" to "0")
        if (!folderId.isNullOrBlank()) params["folder"] = folderId
        val map = postFolderApi("add", params, "12")
        return map.strOrNull("0") ?: map.strOrNull("result")
    }

    suspend fun removeTopicFromFolder(tid: Int, folderId: String): String? {
        val map = postFolderApi("del", mapOf("folder" to folderId, "del" to tid.toString()), "14")
        return map.strOrNull("0") ?: map.strOrNull("result")
    }

    suspend fun addFavoriteTopic(tid: Int, folderId: String = "0") {
        addTopicToFolder(tid, folderId)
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

    suspend fun getTopicTagList(fid: Int): List<com.nga.material.nga_material.data.TopicTag> {
        val raw = runCatching {
            client.getText("nuke.php?fid=$fid&__output=8&__lib=topic_key&__act=get", gbk = true)
        }.getOrDefault("")
        val root = parseJsonObject(raw) ?: return emptyList()
        val data = root.obj("data") ?: root
        val tagContainer = data["0"] ?: return emptyList()
        val list = ArrayList<com.nga.material.nga_material.data.TopicTag>()
        if (tagContainer is JsonObject) {
            for ((k, v) in tagContainer) {
                val id = k.toIntOrNull() ?: continue
                val text = when (v) {
                    is JsonObject -> v.str("0")
                    is JsonArray -> (v.firstOrNull() as? JsonPrimitive)?.content.orEmpty()
                    is JsonPrimitive -> v.content
                    else -> ""
                }
                if (text.isNotBlank()) {
                    list.add(com.nga.material.nga_material.data.TopicTag(id, NgaHtmlTopicParser.unescapeHtml(text)))
                }
            }
        }
        return list
    }

    // ---------------- 发帖 / 回复 / 上传 ----------------

    suspend fun getAuthCode(fid: Int?, tid: Int?, action: String): String? {
        val path = "post.php?__output=8&fid=${fid ?: 0}${tid?.let { "&tid=$it" } ?: ""}&action=$action"
        val raw = client.getText(path, gbk = true)
        val root = parseJsonObject(raw) ?: return null
        return root.obj("data")?.strOrNull("auth") ?: root.strOrNull("auth")
    }

    suspend fun uploadAttachment(
        fid: Int?,
        file: File,
        tid: Int? = null,
        action: String = "new",
    ): UploadResult {
        val auth = runCatching { getAuthCode(fid, tid, action) }.getOrNull() ?: ""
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
        val root = parseJsonObject(raw)
        val map = root?.obj("data") ?: root
        val url = map?.str("url")?.takeIf { it.isNotEmpty() }
            ?: map?.str("attachurl")?.takeIf { it.isNotEmpty() }
            ?: map?.str("attachments")?.takeIf { it.isNotEmpty() }
            ?: map?.str("0")
            ?: ""
        return UploadResult(
            url = url,
            attachUrl = map?.str("attachurl") ?: "",
            name = map?.str("name")?.takeIf { it.isNotEmpty() } ?: file.name,
            attachments = map?.str("attachments") ?: "",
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
        fun clean(raw: String?): String? {
            if (raw == null) return null
            val s = NgaHtmlTopicParser.unescapeHtml(raw.replace(Regex("<!--[\\s\\S]*?-->|<[^>]+>"), "")).trim()
            return s.takeIf { it.isNotEmpty() }
        }
        val msgInfo = clean(
            Regex("<!--msginfostart-->([\\s\\S]*?)<!--msginfoend-->", RegexOption.IGNORE_CASE)
                .find(html)?.groupValues?.get(1),
        )
        val spanMsg = clean(
            Regex("<span[^>]*>&gt;</span>\\s*([\\s\\S]*?)<br\\s*/?>", RegexOption.IGNORE_CASE)
                .find(html)?.groupValues?.get(1),
        )
        val titleMsg = clean(
            Regex("<title>([\\s\\S]*?)</title>", RegexOption.IGNORE_CASE)
                .find(html)?.groupValues?.get(1),
        )
        val message = msgInfo ?: spanMsg ?: titleMsg ?: return PostResult(true, "发帖失败")
        val code = Regex("<!--msgcodestart-->\\s*(-?\\d+)\\s*<!--msgcodeend-->", RegexOption.IGNORE_CASE)
            .find(html)?.groupValues?.get(1)
        val hasErrorPrefix = html.contains("(ERROR:")
        val hasVerifiedSuccess = msgInfo != null || code == "0"
        val titleSuccessPattern = Regex("(?<![未不没无非])(发[贴帖]完毕|发表成功|修改完毕|回复成功|操作成功)")
        val unverified = !hasVerifiedSuccess && !titleSuccessPattern.containsMatchIn(message)
        val hasError = hasErrorPrefix || (code != null && code != "0") || unverified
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
        val root = parseJsonObject(raw)
        val data = root?.obj("data") ?: root
        val message = data?.strOrNull("0") ?: root?.strOrNull("0") ?: data?.strOrNull("error") ?: ""
        val change = data?.intOrNull("1") ?: root?.intOrNull("1") ?: 0
        return message to change
    }

}
