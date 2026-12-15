package com.nga.material.nga_material.core.nga

import com.nga.material.nga_material.data.Attachment
import com.nga.material.nga_material.data.Comment
import com.nga.material.nga_material.data.Reply
import com.nga.material.nga_material.data.TopicDetailData

/**
 * NGA HTML 楼层解析器（App 签名 `__output=17` / 桌面网页兜底）。
 * 将 HTML 楼层转换为原生 BBCode 文本，交由 [BbCodeParser] 在 Compose 渲染。
 */
object NgaHtmlTopicParser {
    private val floorSplit = Regex("(?=<div[^>]*id=\"post_?\\d+\")")
    private val pidRegex = Regex("id=\"post_?(\\d+)\"")
    private val louRegex = Regex("(?:data-lou|class=\"lou\")[^>]*>?\\s*#?(\\d+)")
    private val uidRegex = Regex("(?:data-uid|func=ucp&uid)=(\\d+)")
    private val authorRegex = Regex("<a[^>]*class=\"[^\"]*author[^\"]*\"[^>]*>([^<]+)</a>")
    private val titleRegex = Regex("<h1[^>]*>([\\s\\S]*?)</h1>")
    private val pageRegex = Regex("共\\s*(\\d+)\\s*页")
    private val pageMaxRegex = Regex("[?&]page=(\\d+)")

    private val contentStartRegex = Regex(
        "<div[^>]*class=\"[^\"]*(?:postcontent|pcb)[^\"]*\"[^>]*>",
        RegexOption.IGNORE_CASE,
    )
    private val voteRegex = Regex("data-vote=\"([^\"]+)\"")
    private val scoreRegex = Regex("data-score=\"(-?\\d+)\"")

    fun parseTopicHtml(
        html: String,
        tid: Int? = null,
        page: Int = 1,
    ): TopicDetailData? {
        if (html.isBlank()) return null
        val clean = html.replace(Regex("<!--[\\s\\S]*?-->"), "")
        val title = titleRegex.find(clean)?.groupValues?.get(1)
            ?.let { stripHtml(it).trim() }
            ?.ifEmpty { null } ?: "帖子 #${tid ?: 0}"

        val blocks = clean.split(floorSplit).filter { it.contains("id=\"post") }
        val replies = ArrayList<Reply>()
        var voteRaw: String? = null
        for (block in blocks) {
            val pid = pidRegex.find(block)?.groupValues?.get(1)?.toIntOrNull() ?: continue
            val lou = louRegex.find(block)?.groupValues?.get(1)?.toIntOrNull()
            val authorId = uidRegex.find(block)?.groupValues?.get(1)?.toIntOrNull()
            val author = authorRegex.find(block)?.groupValues?.get(1)
                ?.let { stripHtml(it).trim() } ?: "匿名用户"
            val score = scoreRegex.find(block)?.groupValues?.get(1)?.toIntOrNull() ?: 0
            val contentHtml = extractContent(block)
            val content = htmlToBbCode(contentHtml)
            val attachments = Regex("<img[^>]*src=\"([^\"]+)\"[^>]*>", RegexOption.IGNORE_CASE)
                .findAll(contentHtml)
                .mapNotNull { it.groupValues.getOrNull(1) }
                .filter { it.isNotBlank() }
                .map { Attachment(url = it, name = "") }
                .toList()
            val vote = voteRegex.find(block)?.groupValues?.get(1)
            if (vote != null && voteRaw == null) voteRaw = vote
            replies.add(
                Reply(
                    pid = pid,
                    lou = lou,
                    authorId = authorId,
                    authorName = author,
                    content = content,
                    score = score,
                    tid = tid,
                    comments = emptyList(),
                    attachments = attachments,
                )
            )
        }
        if (replies.isEmpty()) return null

        val maxPageFromLinks = pageMaxRegex.findAll(clean)
            .mapNotNull { it.groupValues.getOrNull(1)?.toIntOrNull() }
            .maxOrNull() ?: 1
        val maxPageFromText = pageRegex.find(clean)?.groupValues?.get(1)?.toIntOrNull() ?: 1
        val totalPage = maxOf(page, maxPageFromLinks, maxPageFromText)
        val mainAuthorId = replies.firstOrNull { it.lou == 0 }?.authorId
        return TopicDetailData(
            tid = tid ?: 0,
            subject = title,
            authorId = mainAuthorId,
            replies = replies.sortedBy { it.lou ?: 0 },
            totalPage = totalPage,
            currentPage = page,
            voteRaw = voteRaw,
        )
    }

    private fun extractContent(block: String): String {
        val startMatch = contentStartRegex.find(block) ?: return block
        val start = startMatch.range.last + 1
        val tail = block.substring(start)
        val endMarkers = listOf(
            "<div class=\"post_bottom",
            "<div class=\"tip",
            "<div class=\"post_foot",
            "<div class=\"sign",
            "</td>",
        )
        var end = tail.length
        for (marker in endMarkers) {
            val idx = tail.indexOf(marker, ignoreCase = true)
            if (idx >= 0 && idx < end) end = idx
        }
        return tail.substring(0, end)
    }

    private fun htmlToBbCode(html: String): String {
        var s = html
        s = s.replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), "\n")
        s = s.replace(Regex("<img[^>]*src=\"([^\"]+)\"[^>]*>", RegexOption.IGNORE_CASE)) { m ->
            "\n[img]${m.groupValues[1]}[/img]\n"
        }
        s = s.replace(Regex("<a[^>]*href=\"([^\"]+)\"[^>]*>([\\s\\S]*?)</a>", RegexOption.IGNORE_CASE)) { m ->
            val href = m.groupValues[1]
            val text = stripHtml(m.groupValues[2])
            if (href.startsWith("http")) "[url=$href]$text[/url]" else text
        }
        s = s.replace(Regex("<b>|<strong>", RegexOption.IGNORE_CASE), "[b]")
        s = s.replace(Regex("</b>|</strong>", RegexOption.IGNORE_CASE), "[/b]")
        s = stripHtml(s)
        return s.replace(Regex("\\n{3,}"), "\n\n").trim()
    }

    private fun stripHtml(input: String): String {
        val noTags = input.replace(Regex("<[^>]+>"), "")
        return unescapeHtml(noTags)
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
            if (code != null) String(Character.toChars(code)) else m.value
        }
        return s
    }

    /** 供其他解析逻辑复用的评论提取（贴条）。 */
    fun parseComments(raw: String): List<Comment> {
        if (raw.isBlank()) return emptyList()
        return raw.split("\n").filter { it.isNotBlank() }.map { line ->
            Comment(content = line.trim())
        }
    }
}
