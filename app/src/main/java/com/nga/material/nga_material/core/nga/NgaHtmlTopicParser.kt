package com.nga.material.nga_material.core.nga

import com.nga.material.nga_material.data.Attachment
import com.nga.material.nga_material.data.Comment
import com.nga.material.nga_material.data.Reply
import com.nga.material.nga_material.data.TopicUser
import com.nga.material.nga_material.data.TopicDetailData
import com.nga.material.nga_material.data.str
import com.nga.material.nga_material.data.intOrNull
import kotlinx.serialization.json.JsonObject
import org.jsoup.Jsoup

/**
 * NGA HTML 楼层解析器 —— 1:1 复刻 v1.1.22 (lib/data/core/nga_html_topic_parser.dart, 578 行)。
 *
 * 同时服务于桌面网页 HTML 回退与官方 App 签名通道 (`__output=17`) 返回的 UTF-8 HTML 包装。
 * 用 org.jsoup 做 DOM 提取，用括号平衡扫描 + 正则提取内联 JS 数据。
 */
object NgaHtmlTopicParser {
    private val userInfoRegex = Regex("commonui\\.userInfo\\.setAll\\s*\\(", RegexOption.IGNORE_CASE)
    private val pageVarRegex = Regex("var\\s+__PAGE\\s*=\\s*(\\{[^}]+\\})", RegexOption.IGNORE_CASE)
    private val fidRegex = Regex("__CURRENT_FID\\s*=\\s*(?:parseInt\\(\\s*'(-?\\d+)'|(-?\\d+))")
    private val tidRegex = Regex("__CURRENT_TID\\s*=\\s*(?:parseInt\\(\\s*'(\\d+)'|(\\d+))")
    private val postArgStartRegex = Regex("commonui\\.postArg\\.proc\\s*\\(")
    private val postContentIdRegex = Regex("^postcontent(\\d+)$")
    private val postSubjectIdRegex = Regex("^postsubject(\\d+)$")
    private val domIdIndexRegex = Regex("postcontent(\\d+)")
    private val commentPosterRegex = Regex("id=['\"]commentposterinfo_(\\d+)['\"]")
    private val hotCommentPosterRegex = Regex("id=['\"]commentposterinfo__(\\d+)['\"]")
    private val replyTimeRegex = Regex("title=['\"]reply time['\"][^>]*>([^<]*)<", RegexOption.IGNORE_CASE)

    private val voteJsVarRegex = Regex(
        "(?:__INFO\\s*\\.\\s*vote|pollvote|voteinfo)\\s*=\\s*['\"]([^'\"]+)['\"]",
        RegexOption.IGNORE_CASE,
    )
    private val voteContainerRegex = Regex(
        "id=['\"]votec0['\"][^>]*?(?:data-vote|data)['\"]?\\s*[:=]\\s*['\"]([^'\"]+)['\"]",
        RegexOption.IGNORE_CASE,
    )

    private val attachUrlKeyRegex = Regex("(?:['\"]?(?:attachurl|url)['\"]?)\\s*:\\s*['\"]([^'\"]*)['\"]", RegexOption.IGNORE_CASE)
    private val attachNameKeyRegex = Regex("(?:['\"]?name['\"]?)\\s*:\\s*['\"]([^'\"]*)['\"]", RegexOption.IGNORE_CASE)
    private val attachTypeKeyRegex = Regex("(?:['\"]?type['\"]?)\\s*:\\s*['\"]([^'\"]*)['\"]", RegexOption.IGNORE_CASE)
    private val attachSizeKeyRegex = Regex("(?:['\"]?size['\"]?)\\s*:\\s*['\"]?(\\d+)['\"]?", RegexOption.IGNORE_CASE)
    private val attachDscpKeyRegex = Regex("(?:['\"]?dscp['\"]?)\\s*:\\s*['\"]([^'\"]*)['\"]", RegexOption.IGNORE_CASE)

    /** 解析 NGA read.php HTML 为 [TopicDetailData]；无效返回 null。 */
    fun parseTopicHtml(
        html: String,
        tid: Int? = null,
        page: Int = 1,
    ): TopicDetailData? {
        if (html.isEmpty() || !html.contains("postcontent")) return null

        val document = Jsoup.parse(html)
        val contentByIdx = HashMap<Int, String>()
        val subjectByIdx = HashMap<Int, String>()

        for (el in document.select("[id^=postcontent]")) {
            val m = postContentIdRegex.find(el.id()) ?: continue
            val idx = m.groupValues[1].toIntOrNull() ?: continue
            contentByIdx[idx] = el.html().trim()
        }
        for (el in document.select("[id^=postsubject]")) {
            val m = postSubjectIdRegex.find(el.id()) ?: continue
            val idx = m.groupValues[1].toIntOrNull() ?: continue
            subjectByIdx[idx] = el.text().trim()
        }

        val usersPayload = parseUsersPayload(html)
        val pageInfo = parsePageInfo(html)
        val fid = parseFirstInt(fidRegex, html)
        val parsedTid = parseFirstInt(tidRegex, html) ?: tid

        val navLinks = document.select("a.nav_link")
            .map { it.text().trim() }
            .filter { it.isNotEmpty() }
        val subject = if (!subjectByIdx[0].isNullOrEmpty()) {
            subjectByIdx[0]!!
        } else {
            navLinks.lastOrNull() ?: ""
        }
        val forumName = if (navLinks.size >= 2) navLinks[navLinks.size - 2] else null

        val allPostArgs = extractPostArgCalls(html)
        val replyMap = LinkedHashMap<String, Reply>()

        for (args in allPostArgs) {
            if (args.size < 16) continue
            // 贴条/热评的 postArg 首参形如 `_123456`，解析失败必须跳过，
            // 否则会被当成 0 楼覆盖主楼层。
            val lou = stripQuotes(args[0]).toIntOrNull() ?: continue
            val contentRef = args[3]
            val idxMatch = domIdIndexRegex.find(contentRef)
            val idx = idxMatch?.groupValues?.get(1)?.toIntOrNull() ?: lou
            val content = contentByIdx[idx] ?: ""
            val pid = stripQuotes(args[10]).toIntOrNull() ?: if (lou == 0) 0 else null
            val type = stripQuotes(args[11]).toIntOrNull()
            val authorId = stripQuotes(args[13]).toIntOrNullSafe()
            val timestamp = stripQuotes(args[14]).toLongOrNull()
            // args[15] 真实顺序：recommend, score, score_2。
            val scoreParts = stripQuotes(args[15]).split(',')
            val recommend = scoreParts.getOrNull(0)?.trim()?.toIntOrNull()
            val score = scoreParts.getOrNull(1)?.trim()?.toIntOrNull() ?: 0
            val score2 = scoreParts.getOrNull(2)?.trim()?.toIntOrNull()
            val alterInfo = if (args.size > 18) stripQuotes(args[18]).ifEmpty { null } else null
            val replySubject = subjectByIdx[idx] ?: ""

            val userIdInt = authorId
            val userObj = userIdInt?.let { usersPayload.users[it.toString()] }
            val reply = Reply(
                content = content,
                alterInfo = alterInfo,
                tid = parsedTid,
                score = score,
                score2 = score2 ?: 0,
                authorId = userIdInt,
                authorName = userObj?.username?.takeIf { it.isNotEmpty() }?.let { NameUtils.formatDisplayName(it) } ?: "",
                authorAvatar = userObj?.avatarUrl,
                subject = replySubject,
                type = type,
                fid = fid,
                pid = pid,
                recommend = recommend,
                lou = lou,
                postDateTimestamp = timestamp,
                comments = emptyList(),
                attachments = parseAttachments(html, lou),
            )
            replyMap[lou.toString()] = reply
        }

        // 主楼投票：挂到 0 楼供 PollCard 展示。
        parseVoteRaw(html)?.let { voteRaw ->
            val main = replyMap["0"]
            if (main != null) replyMap["0"] = main.copy(voteRaw = voteRaw)
        }

        if (replyMap.isEmpty()) return null

        // 贴条（楼中楼评论）。
        for (reply in replyMap.values.toList()) {
            val parentPid = reply.pid ?: continue
            val comments = parseComments(html, allPostArgs, parentPid, reply.lou ?: 0, usersPayload.users)
            if (comments.isNotEmpty()) {
                replyMap[reply.lou.toString()] = reply.copy(comments = comments)
            }
        }

        // 顶部热评：如果主通道解析出了热评 pid，但 replyMap 中尚无对应楼层，跳过即可；
        // 展示层使用 hotReplies 字段。
        val hotReplies = parseHotReplies(html)

        val maxPage = pageInfo.maxPage
        val perPage = pageInfo.perPage
        val mainAuthorId = replyMap["0"]?.authorId ?: replyMap.values.firstOrNull()?.authorId
        val sortedReplies = replyMap.values.sortedBy { it.lou ?: Int.MAX_VALUE }

        return TopicDetailData(
            tid = parsedTid ?: 0,
            fid = fid ?: 0,
            subject = subject,
            authorId = mainAuthorId,
            authorName = mainAuthorId?.let { usersPayload.users[it.toString()]?.username }
                ?.takeIf { it.isNotEmpty() }?.let { NameUtils.formatDisplayName(it) } ?: "",
            replies = sortedReplies,
            totalPage = maxOf(maxPage, page),
            currentPage = page,
            voteRaw = replyMap["0"]?.voteRaw,
            forumName = forumName,
            userList = usersPayload.users,
            groupList = usersPayload.groups,
            hotReplies = hotReplies,
            perPage = perPage,
        )
    }

    private fun String?.toIntOrNullSafe(): Int? = this?.trim()?.toIntOrNull()

    /** 从 HTML 提取主楼投票原始串。 */
    private fun parseVoteRaw(html: String): String? {
        val raw = voteJsVarRegex.find(html)?.groupValues?.get(1)
            ?: voteContainerRegex.find(html)?.groupValues?.get(1)
        return raw?.takeIf { it.isNotEmpty() }
    }

    /** 解析 `ubbcode.attach.load('postattach$lou', ..., 'postcontent$lou', [...])` 附件数组。 */
    private fun parseAttachments(html: String, lou: Int): List<Attachment> {
        var start = html.indexOf("ubbcode.attach.load('postattach$lou'")
        if (start < 0) start = html.indexOf("ubbcode.attach.load(\"postattach$lou\"")
        if (start < 0) return emptyList()
        val contentIdx = html.indexOf("postcontent$lou", start)
        val arrayStart = if (contentIdx >= 0) contentIdx else start
        val rawArray = extractBalancedArray(html, arrayStart) ?: return emptyList()
        if (rawArray.isEmpty()) return emptyList()

        val result = ArrayList<Attachment>()
        for (block in extractObjectBlocks(rawArray)) {
            val url = matchJsString(block, attachUrlKeyRegex) ?: continue
            if (url.isEmpty()) continue
            result.add(
                Attachment(
                    url = url,
                    attachUrl = url,
                    name = matchJsString(block, attachNameKeyRegex) ?: "",
                    type = matchJsString(block, attachTypeKeyRegex) ?: "",
                    size = matchJsString(block, attachSizeKeyRegex) ?: "",
                    dscp = matchJsString(block, attachDscpKeyRegex) ?: "",
                    ext = extensionFromUrl(url) ?: "",
                )
            )
        }
        return result
    }

    /** 从 JS 数组字面量中提取 `{...}` 对象块（跳过字符串内括号与转义符）。 */
    private fun extractObjectBlocks(raw: String): List<String> {
        val blocks = ArrayList<String>()
        var depth = 0
        var start = -1
        var inSingle = false
        var inDouble = false
        var escaped = false
        for (i in raw.indices) {
            val c = raw[i].code
            if (inSingle || inDouble) {
                if (escaped) {
                    escaped = false
                } else if (c == 0x5C) {
                    escaped = true
                } else if (inSingle && c == 0x27) {
                    inSingle = false
                } else if (inDouble && c == 0x22) {
                    inDouble = false
                }
                continue
            }
            if (c == 0x27) {
                inSingle = true
            } else if (c == 0x22) {
                inDouble = true
            } else if (c == 0x7B) {
                if (depth == 0) start = i
                depth++
            } else if (c == 0x7D) {
                if (depth > 0) {
                    depth--
                    if (depth == 0 && start >= 0) {
                        blocks.add(raw.substring(start, i + 1))
                        start = -1
                    }
                }
            }
        }
        return blocks
    }

    private fun matchJsString(block: String, pattern: Regex): String? =
        pattern.find(block)?.groupValues?.get(1)?.takeIf { it.isNotEmpty() }

    /** 从 `[` 起提取括号平衡的数组字面量（字符串内括号不计数）。 */
    private fun extractBalancedArray(html: String, start: Int): String? {
        val begin = html.indexOf('[', start)
        if (begin < 0) return null
        var depth = 0
        var inSingle = false
        var inDouble = false
        var escaped = false
        for (i in begin until html.length) {
            val c = html[i].code
            if (inSingle || inDouble) {
                if (escaped) {
                    escaped = false
                } else if (c == 0x5C) {
                    escaped = true
                } else if (inSingle && c == 0x27) {
                    inSingle = false
                } else if (inDouble && c == 0x22) {
                    inDouble = false
                }
                continue
            }
            if (c == 0x27) {
                inSingle = true
            } else if (c == 0x22) {
                inDouble = true
            } else if (c == 0x5B) {
                depth++
            } else if (c == 0x5D) {
                depth--
                if (depth == 0) return html.substring(begin, i + 1)
            }
        }
        return null
    }

    private fun extensionFromUrl(url: String): String? {
        var path = url
        val query = path.indexOf('?')
        if (query >= 0) path = path.substring(0, query)
        val slash = path.lastIndexOf('/')
        val name = if (slash >= 0) path.substring(slash + 1) else path
        val dot = name.lastIndexOf('.')
        if (dot <= 0 || dot + 1 >= name.length) return null
        return name.substring(dot + 1)
    }

    /** 解析某楼层下方的贴条（楼中楼评论）。 */
    private fun parseComments(
        html: String,
        allPostArgs: List<List<String>>,
        parentPid: Int,
        lou: Int,
        users: Map<String, TopicUser>,
    ): List<Comment> {
        val startIdx = html.indexOf("comment_for_$parentPid")
        if (startIdx < 0) return emptyList()
        var endIdx = html.length
        var signIdx = html.indexOf("id='postsign$lou'", startIdx)
        if (signIdx < 0) signIdx = html.indexOf("id=\"postsign$lou\"", startIdx)
        if (signIdx >= 0) endIdx = signIdx
        val segment = html.substring(startIdx, endIdx)

        val cpids = LinkedHashSet<Int>()
        for (m in commentPosterRegex.findAll(segment)) {
            val cpid = m.groupValues[1].toIntOrNull() ?: continue
            cpids.add(cpid)
        }
        if (cpids.isEmpty()) return emptyList()

        val result = ArrayList<Comment>()
        for (cpid in cpids) {
            val content = extractCommentContent(segment, cpid)
            if (content.isEmpty()) continue
            val replyTime = extractCommentTime(segment, cpid)

            var arg: List<String>? = null
            for (candidate in allPostArgs) {
                if (candidate.isNotEmpty() && stripQuotes(candidate[0]) == "_$cpid") {
                    arg = candidate
                    break
                }
            }

            var authorId: Int? = null
            var timestamp: Long? = null
            if (arg != null && arg.size > 15) {
                authorId = stripQuotes(arg[13]).toIntOrNull()
                timestamp = stripQuotes(arg[14]).toLongOrNull()
            }
            val userObj = authorId?.let { users[it.toString()] }
            val displayAuthor = userObj?.username?.takeIf { it.isNotEmpty() }
                ?.let { NameUtils.formatDisplayName(it) }
                ?: authorId?.let { "UID $it" }
                ?: ""
            val postDateText = replyTime ?: timestamp?.let { ts ->
                java.text.SimpleDateFormat("yyyy-MM-dd HH:mm", java.util.Locale.getDefault())
                    .format(java.util.Date(ts * 1000L))
            }

            result.add(
                Comment(
                    content = content,
                    postDate = postDateText,
                    authorId = authorId,
                    authorName = displayAuthor,
                    authorAvatar = userObj?.avatarUrl,
                    pid = cpid,
                )
            )
        }
        return result
    }

    private fun extractCommentContent(segment: String, cpid: Int): String {
        var idx = segment.indexOf("id='postcomment_$cpid'")
        if (idx < 0) idx = segment.indexOf("id=\"postcomment_$cpid\"")
        if (idx < 0) return ""
        val gt = segment.indexOf('>', idx)
        if (gt < 0) return ""
        val closeSpan = segment.indexOf("</span>", gt)
        val closeDiv = segment.indexOf("</div>", gt)
        val end = when {
            closeSpan < 0 -> closeDiv
            closeDiv < 0 -> closeSpan
            else -> minOf(closeSpan, closeDiv)
        }.let { if (it < 0) (gt + 400).coerceAtMost(segment.length) else it }
        val raw = segment.substring(gt + 1, end)
        return unescapeHtml(raw).trim()
    }

    private fun extractCommentTime(segment: String, cpid: Int): String? {
        val idx = segment.indexOf("commentInfo_$cpid")
        if (idx < 0) return null
        val end = (idx + 400).coerceAtMost(segment.length)
        val chunk = segment.substring(idx, end)
        val text = replyTimeRegex.find(chunk)?.groupValues?.get(1)?.trim()
        return text?.takeIf { it.isNotEmpty() }
    }

    /** 提取页面顶部热评 pid 列表（去重）。 */
    private fun parseHotReplies(html: String): List<Int> {
        val result = LinkedHashSet<Int>()
        for (m in hotCommentPosterRegex.findAll(html)) {
            val pid = m.groupValues[1].toIntOrNull() ?: continue
            result.add(pid)
        }
        return result.toList()
    }

    private data class UsersPayload(
        val users: Map<String, TopicUser>,
        val groups: Map<String, String> = emptyMap(),
        val medals: Map<String, String> = emptyMap(),
    )

    private fun parseUsersPayload(html: String): UsersPayload {
        val m = userInfoRegex.find(html) ?: return UsersPayload(emptyMap())
        val rawObj = NgaJsonFix.extractOuterJsonObject(html.substring(m.range.last + 1))
        val parsed = NgaJsonFix.parseCleanObject(rawObj) ?: return UsersPayload(emptyMap())
        val users = LinkedHashMap<String, TopicUser>()
        val groups = LinkedHashMap<String, String>()
        for ((key, value) in parsed) {
            if (key == "__GROUPS" && value is JsonObject) {
                for ((gid, gVal) in value) {
                    val gName = when (gVal) {
                        is JsonObject -> gVal.str("0").ifEmpty { gVal.str("name") }
                        is kotlinx.serialization.json.JsonArray -> (gVal.firstOrNull() as? kotlinx.serialization.json.JsonPrimitive)?.content.orEmpty()
                        else -> ""
                    }
                    if (gName.isNotEmpty()) groups[gid] = unescapeHtml(gName)
                }
                continue
            }
            val uid = key.toIntOrNull() ?: continue
            if (value !is JsonObject) continue
            val username = unescapeHtml(value.str("username"))
            val avatar = value.str("avatar")
            val reputation = value.str("reputation").toIntOrNull() ?: 0
            val postCount = value.intOrNull("postnum") ?: 0
            val regDate = value.intOrNull("regdate")?.toString() ?: ""
            val signature = value.str("signature")
            users[key] = TopicUser(
                uid = uid,
                username = username,
                avatar = avatar,
                reputation = reputation,
                postCount = postCount,
                regDate = regDate,
                signature = signature,
                groupId = value.intOrNull("groupid") ?: 0,
                memberId = value.intOrNull("memberid") ?: 0,
                credit = value.intOrNull("credit") ?: 0,
                medal = value.str("medal"),
                honor = value.str("honor"),
                money = value.intOrNull("money") ?: 0,
            )
        }
        return UsersPayload(users = users, groups = groups)
    }

    private data class PageInfo(val maxPage: Int, val currentPage: Int, val perPage: Int)

    private fun parsePageInfo(html: String): PageInfo {
        val m = pageVarRegex.find(html) ?: return PageInfo(1, 1, 20)
        val raw = m.groupValues[1]
        fun extract(key: Int, def: Int): Int =
            Regex("\\b$key\\s*:\\s*(\\d+)").find(raw)?.groupValues?.get(1)?.toIntOrNull() ?: def
        return PageInfo(
            maxPage = extract(1, 1).coerceIn(1, 9999),
            currentPage = extract(2, 1).coerceIn(1, 9999),
            perPage = extract(3, 20).coerceIn(1, 100),
        )
    }

    private fun parseFirstInt(pattern: Regex, html: String): Int? {
        val m = pattern.find(html) ?: return null
        return (m.groupValues.getOrNull(1)?.takeIf { it.isNotEmpty() }
            ?: m.groupValues.getOrNull(2)?.takeIf { it.isNotEmpty() })?.toIntOrNull()
    }

    /** 括号深度扫描解析所有 `commonui.postArg.proc(...)` 调用的参数列表。 */
    private fun extractPostArgCalls(html: String): List<List<String>> {
        val result = ArrayList<List<String>>()
        for (m in postArgStartRegex.findAll(html)) {
            var i = m.range.last + 1
            var depth = 1
            var inSingle = false
            var inDouble = false
            var escaped = false
            val args = ArrayList<String>()
            var argStart = i

            while (i < html.length && depth > 0) {
                val c = html[i].code
                if (inSingle || inDouble) {
                    if (escaped) {
                        escaped = false
                    } else if (c == 0x5C) {
                        escaped = true
                    } else if (inSingle && c == 0x27) {
                        inSingle = false
                    } else if (inDouble && c == 0x22) {
                        inDouble = false
                    }
                    i++
                    continue
                }
                if (c == 0x27) {
                    inSingle = true
                } else if (c == 0x22) {
                    inDouble = true
                } else if (c == 0x28 || c == 0x7B || c == 0x5B) {
                    depth++
                } else if (c == 0x29 || c == 0x7D || c == 0x5D) {
                    depth--
                    if (depth == 0) {
                        args.add(html.substring(argStart, i).trim())
                        break
                    }
                } else if (c == 0x2C && depth == 1) {
                    args.add(html.substring(argStart, i).trim())
                    argStart = i + 1
                }
                i++
            }
            if (args.isNotEmpty()) result.add(args)
        }
        return result
    }

    private fun stripQuotes(raw: String): String {
        val t = raw.trim()
        if (t.length >= 2 &&
            ((t.startsWith("'") && t.endsWith("'")) || (t.startsWith("\"") && t.endsWith("\"")))
        ) {
            return t.substring(1, t.length - 1)
        }
        return t
    }

    /** 供其他解析逻辑复用的评论提取（贴条）。 */
    fun parseComments(raw: String): List<Comment> {
        if (raw.isBlank()) return emptyList()
        return raw.split("\n").filter { it.isNotBlank() }.map { Comment(content = it.trim()) }
    }

    fun unescapeHtml(input: String): String {
        var s = input
        s = s.replace("&nbsp;", " ")
            .replace("&amp;", "&")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&apos;", "'")
        val numeric = Regex("&#(x?)([0-9a-fA-F]+);")
        s = numeric.replace(s) { m ->
            val hex = m.groupValues[1] == "x"
            val code = m.groupValues[2].toIntOrNull(if (hex) 16 else 10)
            if (code != null) {
                runCatching { String(Character.toChars(code)) }.getOrDefault(m.value)
            } else m.value
        }
        return s
    }
}
