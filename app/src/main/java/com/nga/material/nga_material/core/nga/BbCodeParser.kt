package com.nga.material.nga_material.core.nga

import java.net.URLEncoder
import kotlin.random.Random

/**
 * 原生 BBCode 解析器（1:1 对齐 v1.1.22 content_parser.dart），把 NGA UBB/HTML 片段
 * 转为结构化块列表供 Compose 原生渲染，绝不使用 WebView。
 */
enum class BbTextAlign { START, CENTER, END }

data class BbTableCell(
    val blocks: List<BbBlock>,
    val colSpan: Int = 1,
    val rowSpan: Int = 1,
)

data class BbTableRow(
    val isHeader: Boolean = false,
    val cells: List<BbTableCell> = emptyList(),
)

sealed class BbBlock {
    data class Rich(
        val text: String,
        val spans: List<BbSpan> = emptyList(),
        val textAlign: BbTextAlign = BbTextAlign.START,
        val isHeading: Boolean = false,
    ) : BbBlock()

    data class Image(val url: String) : BbBlock()

    data class Collapse(
        val title: String,
        val blocks: List<BbBlock>,
    ) : BbBlock()

    data class Quote(
        val author: String = "",
        val targetPid: Int? = null,
        val targetTid: Int? = null,
        val floor: String? = null,
        val date: String? = null,
        val isMainFloor: Boolean = false,
        val blocks: List<BbBlock> = emptyList(),
    ) : BbBlock()

    data class Code(val text: String) : BbBlock()

    data class Spoiler(val blocks: List<BbBlock>) : BbBlock()

    data object Divider : BbBlock()

    data class ListBlock(
        val ordered: Boolean = false,
        val items: List<List<BbBlock>>,
    ) : BbBlock()

    data class TableBlock(
        val noBorder: Boolean = false,
        val rows: List<BbTableRow>,
    ) : BbBlock()

    data class Album(
        val title: String,
        val blocks: List<BbBlock>,
    ) : BbBlock()

    data class Headline(
        val items: List<List<BbBlock>>,
    ) : BbBlock()

    data class Crypt(
        val cipher: String,
        val authorId: Int? = null,
        val tid: Int? = null,
        val pid: Int? = null,
        val postDateTimestamp: Long? = null,
    ) : BbBlock()
}

enum class BbSpanType {
    BOLD,
    ITALIC,
    UNDERLINE,
    STRIKE,
    COLOR,
    BG_COLOR,
    FONT_SIZE,
    SUP,
    SUB,
    LINK,
    DICT,
    DICE,
    SPOILER,
    EMOTICON,
}

data class BbSpan(
    val start: Int,
    val end: Int,
    val type: BbSpanType,
    val value: String = "",
)

data class BbParseContext(
    val authorId: Int? = null,
    val tid: Int? = null,
    val pid: Int? = null,
    val postDateTimestamp: Long? = null,
    val quoteBodyByPid: Map<Int, String> = emptyMap(),
    val baseUrl: String = NgaDomains.NGA_BBS_ORIGIN + "/",
)

object BbCodeParser {
    const val QUOTE_SNIPPET_MAX_LENGTH = 250

    private val colorMap = mapOf(
        "skyblue" to 0xFF87CEEB, "royalblue" to 0xFF4169E1, "blue" to 0xFF0000FF,
        "darkblue" to 0xFF00008B, "orange" to 0xFFFFA500, "orangered" to 0xFFFF4500,
        "crimson" to 0xFFDC143C, "red" to 0xFFFF0000, "firebrick" to 0xFFB22222,
        "darkred" to 0xFF8B0000, "green" to 0xFF008000, "limegreen" to 0xFF32CD32,
        "seagreen" to 0xFF2E8B57, "teal" to 0xFF008080, "deeppink" to 0xFFFF1493,
        "tomato" to 0xFFFF6347, "coral" to 0xFFFF7F50, "purple" to 0xFF800080,
        "indigo" to 0xFF4B0082, "burlywood" to 0xFFDEB887, "sandybrown" to 0xFFF4A460,
        "chocolate" to 0xFFD2691E, "sienna" to 0xFFA0522D, "silver" to 0xFFC0C0C0,
        "gray" to 0xFF808080, "grey" to 0xFF808080, "white" to 0xFFFFFFFF,
        "black" to 0xFF000000,
    )

    private val brRegex = Regex("""<br\s*/?>""", RegexOption.IGNORE_CASE)
    private val stripBrRegex = Regex("""\[stripbr\]""", RegexOption.IGNORE_CASE)

    // HTML 回退标签（仅非 [code] 区域）
    private val htmlImgRegex = Regex("""<img\b[^>]*\bsrc\s*=\s*['"]([^'"]+)['"][^>]*>""", RegexOption.IGNORE_CASE)
    private val htmlLinkRegex = Regex("""<a\b[^>]*\bhref\s*=\s*['"]([^'"]+)['"][^>]*>([\s\S]*?)</a>""", RegexOption.IGNORE_CASE)
    private val htmlHrRegex = Regex("""<hr\s*/?>""", RegexOption.IGNORE_CASE)
    private val htmlHeadingRegex = Regex("""<h[1-4]\b[^>]*>([\s\S]*?)</h[1-4]>""", RegexOption.IGNORE_CASE)
    private val htmlSimpleFormatRegex = Regex("""<(/?)(b|i|u|del|s|sup|sub)>""", RegexOption.IGNORE_CASE)
    private val htmlSpanBrBlockRegex = Regex("""</?(?:p|div|span)\b[^>]*>""", RegexOption.IGNORE_CASE)

    // Quote / Reply header 正则（1:1 对齐 v1.1.22 _ReplyParser）
    private val quoteBlockRegex = Regex("""\[quote\][\s\S]*?\[/quote\]""", RegexOption.IGNORE_CASE)
    private val replyToLineRegex = Regex(
        """^\s*\[b\]\s*Reply\s+to\s+\[(?:tid|pid)=[^\]]+\][\s\S]*?\[/b\]\s*""",
        RegexOption.IGNORE_CASE,
    )
    private val expandReplyToPidRegex = Regex(
        """\[b\]Reply to \[pid=(\d+),(\d+)?,(\d+)?\]Reply\[/pid\] Post by (\[uid(?:=\d+)?\][\s\S]*?\[/uid\](?:\[color=gray\]\([\s\S]*?\)\[/color\])? \([\s\S]*?\))\[/b\]""",
        RegexOption.IGNORE_CASE,
    )
    private val innermostQuoteRegex = Regex("""\[quote\]((?:(?!\[quote\])[\s\S])*?)\[/quote\]""", RegexOption.IGNORE_CASE)

    private val qTopicRegex = Regex(
        """\[tid=(\d+)?\]Topic\[/tid\] \[b\]Post by \[uid=(\d+)?\]([\s\S]*?)\[/uid\] \(([\s\S]*?)\):\[/b\]""",
    )
    private val qReplyRegex = Regex(
        """\[pid=(\d+)?,(\d+)?,(\d+)?\]Reply\[/pid\] \[b\]Post by \[uid=(\d+)?\]([\s\S]*?)\[/uid\] \(([\s\S]*?)\):\[/b\]""",
    )
    private val qAnonyRegex = Regex(
        """\[pid=(\d+)?,(\d+)?,(\d+)?\]Reply\[/pid\] \[b\]Post by \[uid\]#anony_([0-9a-zA-Z]*)\[/uid\]\[color=gray\]\((\d+)?楼\)\[/color\] \(([\s\S]*?)\):\[/b\]""",
    )
    private val qReplyTopicRegex = Regex(
        """\[b\]Reply to \[tid=(\d+)?\]Topic\[/tid\] Post by \[uid=(\d+)?\]([\s\S]*?)\[/uid\] \(([\s\S]*?)\)\[/b\]""",
    )
    private val qReplyPostRegex = Regex(
        """\[b\]Reply to \[pid=(\d+)?,(\d+)?,(\d+)?\]Reply\[/pid\] Post by \[uid=(\d+)?\]([\s\S]*?)\[/uid\] \(([\s\S]*?)\)\[/b\]""",
    )
    private val qAnonyReplyTopicRegex = Regex(
        """\[b\]Reply to \[tid=(\d+)?\]Topic\[/tid\] Post by \[uid\]#anony_([0-9a-zA-Z]*)\[/uid\]\[color=gray\]\((\d+)?楼\)\[/color\] \(([\s\S]*?)\)\[/b\]""",
    )
    private val qAnonyReplyPostRegex = Regex(
        """\[b\]Reply to \[pid=(\d+)?,(\d+)?,(\d+)?\]Reply\[/pid\] Post by \[uid\]#anony_([0-9a-zA-Z]*)\[/uid\]\[color=gray\]\((\d+)?楼\)\[/color\] \(([\s\S]*?)\)\[/b\]""",
    )

    // LesserNuke / RandomBlock / Dict / Headline / Album
    private val lesserNukeOpenRegex = Regex("""^(?:\s|<br\s*/?>)*\[lessernuke(\d)?\]""", RegexOption.IGNORE_CASE)
    private val lesserNukeCloseRegex = Regex("""\[/lessernuke\d?\](?:\s|<br\s*/?>)*$""", RegexOption.IGNORE_CASE)
    private val lesserNukeTagRegex = Regex("""\[/?lessernuke\d?\]""", RegexOption.IGNORE_CASE)
    private val randomBlockRegex = Regex("""\[randomblock\]([\s\S]*?)\[/randomblock\]""", RegexOption.IGNORE_CASE)
    private val dictDefRegex = Regex("""\[dict\]\[([^\]\r\n]+)\]([\s\S]*?)\[/dict\]""", RegexOption.IGNORE_CASE)

    // 贴条冗余头部清理（1:1 对齐 v1.1.22 _CommentParser）
    private val commentPatterns = listOf(
        Regex("""\[pid=(\d+)?,(\d+)?,(\d+)?\]Reply\[/pid\] \[b\]Post by \[uid(=\d+)?\]([\s\S]*?)\[/uid\] \(([\s\S]*?)\):\[/b\]"""),
        Regex("""\[b\]Reply to \[pid=(\d+)?,(\d+)?,(\d+)?\]Reply\[/pid\] Post by \[uid=(\d+)?\]([\s\S]*?)\[/uid\] \(([\s\S]*?)\)\[/b\]"""),
        Regex("""\[b\]Reply to \[tid=(\d+)?\]Topic\[/tid\] Post by \[uid(=(\d+)?)?\]([\s\S]*?)\[/uid\] \(([\s\S]*?)\)\[/b\]"""),
    )

    private val headingLineRegex = Regex("""===\s*([^\n]+?)\s*===""")
    private val dividerLineRegex = Regex("""(?:^|\n)\s*(?:={6,}|-{6,})\s*(?=\n|$)""")

    fun colorValue(name: String): Int? {
        val raw = name.trim().lowercase()
        colorMap[raw]?.let { return it.toInt() }
        if (raw.startsWith("#")) {
            val hex = raw.substring(1)
            val parsed = hex.toLongOrNull(16) ?: return null
            return when (hex.length) {
                6 -> (0xFF000000L or parsed).toInt()
                8 -> parsed.toInt()
                else -> null
            }
        }
        return null
    }

    /** 构造 pid -> 引用摘要缓存（1:1 对齐 v1.1.22 buildQuoteBodyCache）。 */
    fun buildQuoteBodyCache(posts: Iterable<Pair<Int?, String>>): Map<Int, String> {
        val map = LinkedHashMap<Int, String>()
        for ((pid, content) in posts) {
            if (pid == null || pid == 0) continue
            val snippet = extractQuoteSnippet(content)
            if (snippet.isNotEmpty()) map[pid] = snippet
        }
        return map
    }

    fun extractQuoteSnippet(content: String): String {
        var text = content
        for (i in 0 until 8) {
            val next = quoteBlockRegex.replace(text, "")
            if (next == text) break
            text = next
        }
        text = replyToLineRegex.replace(text, "")
        text = lesserNukeTagRegex.replace(text, "").trim()
        if (text.length > QUOTE_SNIPPET_MAX_LENGTH) {
            text = text.substring(0, QUOTE_SNIPPET_MAX_LENGTH)
        }
        return text
    }

    fun expandReplyToWithCachedBody(content: String, quoteBodyByPid: Map<Int, String>): String {
        if (content.isEmpty() || quoteBodyByPid.isEmpty() || !content.contains("Reply to")) {
            return content
        }
        return expandReplyToPidRegex.replace(content) { m ->
            val pid = m.groupValues[1].toIntOrNull() ?: return@replace m.value
            val body = quoteBodyByPid[pid]
            if (body.isNullOrEmpty()) return@replace m.value
            val tid = m.groupValues[2]
            val flag = m.groupValues[3].ifEmpty { "1" }
            val postBy = m.groupValues[4]
            "[quote][pid=$pid,$tid,$flag]Reply[/pid] [b]Post by $postBy:[/b]\n\n$body[/quote]"
        }
    }

    /** 贴条专用清洗：转换 `<br/>`、解 HTML 实体、剥离 NGA 自动拼在贴条头部的冗余回复头，并去掉开头连续空白/换行。 */
    fun cleanCommentContent(raw: String): String {
        var s = raw.replace("\r\n", "\n").replace("\n\r", "\n")
        s = brRegex.replace(s, "\n")
        s = stripBrRegex.replace(s, "\n")
        s = NgaHtmlTopicParser.unescapeHtml(s)
        s = applyLesserNuke(s)
        s = s.replace("[color=gray](楼)[/color]", "")
        for (p in commentPatterns) {
            s = p.replace(s, "")
        }
        s = replyToLineRegex.replace(s, "")
        return s.trimStart().replace(Regex("\\n{3,}"), "\n\n")
    }

    fun parse(raw: String): List<BbBlock> = parse(raw, BbParseContext())

    fun parse(raw: String, ctx: BbParseContext): List<BbBlock> {
        if (raw.isBlank()) return emptyList()

        // 0) 保护 [code]...[/code] 区块内的原始文本，不触发实体解码或 HTML 转换之外的标签替换
        val codeTokens = ArrayList<String>()
        var s = raw.replace("\r\n", "\n").replace("\n\r", "\n")
        s = protectCodeBlocks(s, codeTokens)

        s = brRegex.replace(s, "\n")
        s = stripBrRegex.replace(s, "\n")
        s = NgaHtmlTopicParser.unescapeHtml(s)

        // 1) LesserNuke / RandomBlock / Dict / Quote-Body Cache
        s = applyLesserNuke(s)
        s = applyRandomBlock(s)
        if (ctx.quoteBodyByPid.isNotEmpty()) {
            s = expandReplyToWithCachedBody(s, ctx.quoteBodyByPid)
        }
        val dictDefs = LinkedHashMap<String, String>()
        s = extractDictDefinitions(s, dictDefs)

        // 2) 安全转换 NGA HTML 通道混入的常见 HTML 标签为统一 BBCode
        s = normalizeHtmlSubsetToBbCode(s)

        // 3) 多余连续空行收敛
        s = s.replace(Regex("\\n{3,}"), "\n\n").trim()

        val parsed = parseBlocks(s, ctx, codeTokens)
        return if (dictDefs.isEmpty()) parsed else applyDictToBlocks(parsed, dictDefs)
    }

    private fun protectCodeBlocks(input: String, store: MutableList<String>): String {
        val regex = Regex("""\[code(?:=[^\]]*)?\]([\s\S]*?)\[/code\]""", RegexOption.IGNORE_CASE)
        return regex.replace(input) { m ->
            val rawInner = brRegex.replace(m.groupValues[1], "\n")
            val idx = store.size
            store.add(NgaHtmlTopicParser.unescapeHtml(rawInner))
            "[[[NGA_CODE_$idx]]]"
        }
    }

    private fun applyLesserNuke(content: String): String {
        if (!lesserNukeTagRegex.containsMatchIn(content)) return content
        val open = lesserNukeOpenRegex.find(content) ?: return lesserNukeTagRegex.replace(content, "")
        var body = content.substring(open.range.last + 1)
        body = lesserNukeCloseRegex.replace(body, "")
        body = lesserNukeTagRegex.replace(body, "")
        val title = when (open.groupValues[1]) {
            "2" -> "用户在主题中被处罚"
            "3" -> "被锁定账号发布的内容无法查看"
            else -> "用户因此帖中的发言被处罚"
        }
        return "[collapse=$title]$body[/collapse]"
    }

    private fun applyRandomBlock(content: String): String {
        val matches = randomBlockRegex.findAll(content).toList()
        if (matches.isEmpty()) return content
        val selected = if (matches.size == 1) 0 else Random.nextInt(matches.size)
        val out = StringBuilder()
        var cursor = 0
        for (idx in matches.indices) {
            val m = matches[idx]
            out.append(content, cursor, m.range.first)
            if (idx == selected) out.append(m.groupValues[1])
            cursor = m.range.last + 1
        }
        out.append(content, cursor, content.length)
        return out.toString()
    }

    private fun extractDictDefinitions(content: String, outDefs: MutableMap<String, String>): String {
        val matches = dictDefRegex.findAll(content).toList()
        if (matches.isEmpty()) return content
        for (m in matches) {
            val term = m.groupValues[1].trim()
            val def = m.groupValues[2].trim()
            if (term.isNotEmpty() && def.isNotEmpty()) {
                outDefs.putIfAbsent(term, def)
            }
        }
        return dictDefRegex.replace(content, "")
    }

    private fun normalizeHtmlSubsetToBbCode(input: String): String {
        var s = input
        s = htmlHrRegex.replace(s, "\n------\n")
        s = htmlHeadingRegex.replace(s) { m -> "\n===${m.groupValues[1].trim()}===\n" }
        s = htmlImgRegex.replace(s) { m -> "[img]${m.groupValues[1]}[/img]" }
        s = htmlLinkRegex.replace(s) { m -> "[url=${m.groupValues[1]}]${m.groupValues[2]}[/url]" }
        s = htmlSimpleFormatRegex.replace(s) { m ->
            val slash = m.groupValues[1]
            val name = m.groupValues[2].lowercase()
            "[$slash$name]"
        }
        s = htmlSpanBrBlockRegex.replace(s, "")
        return s
    }

    private data class InlineText(val text: String, val spans: List<BbSpan>)

    private fun parseInlineText(
        inner: String,
        ctx: BbParseContext,
        codeTokens: List<String>,
    ): InlineText {
        val blocks = parseBlocks(inner, ctx, codeTokens, preserveNewlines = true)
        val sb = StringBuilder()
        val spans = ArrayList<BbSpan>()
        for (block in blocks) {
            when (block) {
                is BbBlock.Rich -> {
                    val offset = sb.length
                    sb.append(block.text)
                    for (s in block.spans) {
                        val st = s.start + offset
                        val en = s.end + offset
                        if (en > st) spans.add(s.copy(start = st, end = en))
                    }
                }
                is BbBlock.Image -> sb.append(block.url)
                is BbBlock.Code -> sb.append(block.text)
                else -> Unit
            }
        }
        return InlineText(sb.toString(), spans)
    }

    private fun parseBlocks(
        input: String,
        ctx: BbParseContext,
        codeTokens: List<String>,
        preserveNewlines: Boolean = false,
    ): List<BbBlock> {
        val blocks = ArrayList<BbBlock>()
        var i = 0
        val textBuffer = StringBuilder()
        val spans = ArrayList<BbSpan>()

        fun flushText() {
            if (textBuffer.isEmpty()) {
                spans.clear()
                return
            }
            val raw = textBuffer.toString()
            if (preserveNewlines) {
                if (raw.isNotEmpty()) {
                    val adjusted = spans.mapNotNull { span ->
                        val st = span.start.coerceIn(0, raw.length)
                        val en = span.end.coerceIn(st, raw.length)
                        if (en > st) span.copy(start = st, end = en) else null
                    }
                    blocks.add(BbBlock.Rich(raw, adjusted))
                }
            } else {
                var lead = 0
                while (lead < raw.length && (raw[lead] == '\n' || raw[lead] == '\r')) lead++
                var trail = raw.length
                while (trail > lead && (raw[trail - 1] == '\n' || raw[trail - 1] == '\r')) trail--
                val trimmed = raw.substring(lead, trail)
                if (trimmed.isNotBlank()) {
                    val adjusted = spans.mapNotNull { span ->
                        val st = (span.start - lead).coerceIn(0, trimmed.length)
                        val en = (span.end - lead).coerceIn(st, trimmed.length)
                        if (en > st) span.copy(start = st, end = en) else null
                    }
                    emitRichWithDividersAndHeadings(trimmed, adjusted, blocks)
                }
            }
            textBuffer.setLength(0)
            spans.clear()
        }

        while (i < input.length) {
            // Protected [code] placeholder: [[[NGA_CODE_0]]]
            if (input.startsWith("[[[NGA_CODE_", i)) {
                val endMarker = input.indexOf("]]]", i + 12)
                if (endMarker > i) {
                    val idx = input.substring(i + 12, endMarker).toIntOrNull()
                    if (idx != null && idx in codeTokens.indices) {
                        flushText()
                        blocks.add(BbBlock.Code(codeTokens[idx]))
                        i = endMarker + 3
                        continue
                    }
                }
            }

            if (input[i] != '[') {
                textBuffer.append(input[i])
                i++
                continue
            }

            // First check standalone Reply-to / Quote header outside [quote]:
            // e.g. [b]Reply to [pid=...]Reply[/pid] Post by [uid=...]...[/b]
            val standaloneQuoteMatch = matchStandaloneReplyHeaderAt(input, i)
            if (standaloneQuoteMatch != null) {
                flushText()
                blocks.add(standaloneQuoteMatch.quote)
                i = standaloneQuoteMatch.nextIndex
                continue
            }

            val close = input.indexOf(']', i)
            if (close < 0) {
                textBuffer.append(input[i])
                i++
                continue
            }
            val tagContent = input.substring(i + 1, close)
            val lower = tagContent.lowercase()

            // [img], [img-50], [img0], [img=...]
            if (lower == "img" || Regex("""^img(?:-?\d{1,3})?(?:=.*)?$""").matches(lower)) {
                val endIdx = input.indexOf("[/img]", close + 1, ignoreCase = true)
                if (endIdx >= 0) {
                    val urlRaw = input.substring(close + 1, endIdx).trim()
                    val normalized = NgaDomains.normalizeImageUrl(urlRaw, ctx.baseUrl)
                    if (normalized.isNotEmpty()) {
                        flushText()
                        blocks.add(BbBlock.Image(normalized))
                        i = endIdx + "[/img]".length
                        continue
                    }
                }
            }

            // [noimg]...[/noimg]
            if (lower == "noimg") {
                val endIdx = input.indexOf("[/noimg]", close + 1, ignoreCase = true)
                if (endIdx >= 0) {
                    val rawName = input.substring(close + 1, endIdx).trim()
                    val resolved = NgaDomains.resolveNoimgUrl(rawName, ctx.postDateTimestamp)
                    if (resolved.isNotEmpty()) {
                        flushText()
                        blocks.add(BbBlock.Image(resolved))
                        i = endIdx + "[/noimg]".length
                        continue
                    }
                }
            }

            // [quote]...[/quote]
            if (lower == "quote" || lower.startsWith("quote=")) {
                val endIdx = findMatchingClose(input, close + 1, "quote")
                if (endIdx != null) {
                    flushText()
                    val inner = input.substring(close + 1, endIdx)
                    blocks.add(parseQuoteBlock(inner, ctx, codeTokens))
                    i = endIdx + "[/quote]".length
                    continue
                }
            }

            // [collapse]...[/collapse]
            if (lower == "collapse" || lower.startsWith("collapse=")) {
                val endIdx = findMatchingClose(input, close + 1, "collapse")
                if (endIdx != null) {
                    flushText()
                    val title = if (lower.startsWith("collapse=")) {
                        tagContent.substringAfter('=').trim()
                    } else {
                        "折叠内容"
                    }
                    val inner = input.substring(close + 1, endIdx)
                    blocks.add(BbBlock.Collapse(title.ifEmpty { "折叠内容" }, parseBlocks(inner, ctx, codeTokens)))
                    i = endIdx + "[/collapse]".length
                    continue
                }
            }

            // [album=title]...[/album]
            if (lower == "album" || lower.startsWith("album=")) {
                val endIdx = findMatchingClose(input, close + 1, "album")
                if (endIdx != null) {
                    flushText()
                    val title = if (lower.startsWith("album=")) {
                        tagContent.substringAfter('=').trim().ifEmpty { "相册" }
                    } else "相册"
                    val rawInner = input.substring(close + 1, endIdx)
                    val converted = Regex("""\[url\]([\s\S]*?)\[/url\]""", RegexOption.IGNORE_CASE)
                        .replace(rawInner) { m -> "\n[img]${m.groupValues[1].trim()}[/img]\n" }
                    blocks.add(BbBlock.Album(title, parseBlocks(converted, ctx, codeTokens)))
                    i = endIdx + "[/album]".length
                    continue
                }
            }

            // [headline]...[hltxt]...[/hltxt]...[/headline]
            if (lower == "headline") {
                val endIdx = findMatchingClose(input, close + 1, "headline")
                if (endIdx != null) {
                    flushText()
                    val items = ArrayList<List<BbBlock>>()
                    var curPos = close + 1
                    var afterEnd = endIdx + "[/headline]".length
                    val firstBody = convertHltxt(input.substring(close + 1, endIdx))
                    val firstParsed = parseBlocks(firstBody, ctx, codeTokens)
                    if (firstParsed.isNotEmpty()) items.add(firstParsed)
                    // 合并紧随其后的连续 [headline]
                    val nextHlRegex = Regex("""^\s*\[headline\]([\s\S]*?)\[/headline\]""", RegexOption.IGNORE_CASE)
                    while (afterEnd < input.length) {
                        val m = nextHlRegex.find(input.substring(afterEnd)) ?: break
                        val body = convertHltxt(m.groupValues[1])
                        val p = parseBlocks(body, ctx, codeTokens)
                        if (p.isNotEmpty()) items.add(p)
                        afterEnd += m.range.last + 1
                    }
                    if (items.isNotEmpty()) blocks.add(BbBlock.Headline(items))
                    i = afterEnd
                    continue
                }
            }

            // [crypt]...[/crypt]
            if (lower == "crypt") {
                val endIdx = input.indexOf("[/crypt]", close + 1, ignoreCase = true)
                if (endIdx >= 0) {
                    flushText()
                    val cipher = input.substring(close + 1, endIdx).trim()
                    if (NgaCrypt.isValidCipher(cipher)) {
                        blocks.add(
                            BbBlock.Crypt(
                                cipher = cipher,
                                authorId = ctx.authorId,
                                tid = ctx.tid,
                                pid = ctx.pid,
                                postDateTimestamp = ctx.postDateTimestamp,
                            ),
                        )
                    }
                    i = endIdx + "[/crypt]".length
                    continue
                }
            }

            // [table]...[tr]...[td]...[/td][/tr][/table]
            if (lower == "table" || lower.startsWith("table=")) {
                val endIdx = findMatchingClose(input, close + 1, "table")
                if (endIdx != null) {
                    flushText()
                    val noBorder = lower.contains("noborder")
                    val inner = input.substring(close + 1, endIdx)
                    val rows = parseTableRows(inner, ctx, codeTokens)
                    if (rows.isNotEmpty()) {
                        blocks.add(BbBlock.TableBlock(noBorder = noBorder, rows = rows))
                    }
                    i = endIdx + "[/table]".length
                    continue
                }
            }

            // [list] / [list=1] ... [*] ... [/list]
            if (lower == "list" || lower.startsWith("list=")) {
                val endIdx = findMatchingClose(input, close + 1, "list")
                if (endIdx != null) {
                    flushText()
                    val ordered = lower.startsWith("list=1") || lower.startsWith("list=a")
                    val inner = input.substring(close + 1, endIdx)
                    val listItems = splitListItems(inner, ctx, codeTokens)
                    if (listItems.isNotEmpty()) {
                        blocks.add(BbBlock.ListBlock(ordered = ordered, items = listItems))
                    }
                    i = endIdx + "[/list]".length
                    continue
                }
            }

            // [align=left|center|right], [l], [r] —— 保留块级元素（如图片居中显示）
            if (lower.startsWith("align=") || lower == "l" || lower == "r") {
                val tagName = when {
                    lower == "l" -> "l"
                    lower == "r" -> "r"
                    else -> "align"
                }
                val endIdx = findMatchingClose(input, close + 1, tagName)
                if (endIdx != null) {
                    val inner = input.substring(close + 1, endIdx)
                    val align = when {
                        tagName == "l" -> BbTextAlign.START
                        tagName == "r" -> BbTextAlign.END
                        tagContent.substringAfter('=').trim().equals("center", ignoreCase = true) -> BbTextAlign.CENTER
                        tagContent.substringAfter('=').trim().equals("right", ignoreCase = true) -> BbTextAlign.END
                        else -> BbTextAlign.START
                    }
                    flushText()
                    val childBlocks = parseBlocks(inner, ctx, codeTokens).map { b ->
                        if (b is BbBlock.Rich) b.copy(textAlign = align) else b
                    }
                    blocks.addAll(childBlocks)
                    i = endIdx + "[/$tagName]".length
                    continue
                }
            }

            // [code] (兜底)
            if (lower == "code" || lower.startsWith("code=")) {
                val endIdx = input.indexOf("[/code]", close + 1, ignoreCase = true)
                if (endIdx >= 0) {
                    flushText()
                    blocks.add(BbBlock.Code(input.substring(close + 1, endIdx)))
                    i = endIdx + "[/code]".length
                    continue
                }
            }

            // [h]spoiler[/h]：纯单行文本转为行内 SPOILER span，包含块/多行时为 Spoiler 折叠卡片
            if (lower == "h") {
                val endIdx = findMatchingClose(input, close + 1, "h")
                if (endIdx != null) {
                    val inner = input.substring(close + 1, endIdx)
                    val childBlocks = parseBlocks(inner, ctx, codeTokens)
                    if (childBlocks.size == 1 && childBlocks[0] is BbBlock.Rich && !(childBlocks[0] as BbBlock.Rich).text.contains('\n')) {
                        val rich = childBlocks[0] as BbBlock.Rich
                        val start = textBuffer.length
                        textBuffer.append(rich.text)
                        for (sp in rich.spans) {
                            spans.add(sp.copy(start = sp.start + start, end = sp.end + start))
                        }
                        if (rich.text.isNotEmpty()) {
                            spans.add(BbSpan(start, textBuffer.length, BbSpanType.SPOILER))
                        }
                    } else if (childBlocks.isNotEmpty()) {
                        flushText()
                        blocks.add(BbBlock.Spoiler(childBlocks))
                    }
                    i = endIdx + "[/h]".length
                    continue
                }
            }

            // 行内标签解析（使用平衡闭合匹配，允许跨图片嵌套回退）
            val inlineResult = parseInlineAt(input, i, close, tagContent, lower, ctx, codeTokens)
            if (inlineResult != null) {
                if (inlineResult.blocks != null) {
                    flushText()
                    blocks.addAll(inlineResult.blocks)
                } else {
                    val start = textBuffer.length
                    textBuffer.append(inlineResult.plainText)
                    inlineResult.spans.forEach { span ->
                        spans.add(span.copy(start = span.start + start, end = span.end + start))
                    }
                }
                i = inlineResult.nextIndex
                continue
            }

            // 表情码 [s:xxx]
            if (lower.startsWith("s:")) {
                val emoticon = EmoticonRepository.findByCode(tagContent)
                if (emoticon != null) {
                    val start = textBuffer.length
                    textBuffer.append('\uFFFC')
                    spans.add(BbSpan(start, textBuffer.length, BbSpanType.EMOTICON, emoticon.url))
                } else {
                    textBuffer.append('[').append(tagContent.substringAfter("s:")).append(']')
                }
                i = close + 1
                continue
            }

            // 无序项目符号单独出现时的兜底 [*] -> •
            if (lower == "*") {
                if (textBuffer.isNotEmpty() && !textBuffer.endsWith('\n')) textBuffer.append('\n')
                textBuffer.append("• ")
                i = close + 1
                continue
            }

            // 未知标签忽略标记文本
            i = close + 1
        }
        flushText()
        return blocks
    }

    private fun convertHltxt(raw: String): String =
        Regex("""\[hltxt\]([\s\S]*?)\[/hltxt\]""", RegexOption.IGNORE_CASE)
            .replace(raw) { m -> "[b]${m.groupValues[1]}[/b]" }
            .trim()

    private fun emitRichWithDividersAndHeadings(
        text: String,
        spans: List<BbSpan>,
        out: MutableList<BbBlock>,
    ) {
        // 如果全串不包含分隔线或 ===标题===，直接 O(1) 发出单一 Rich 块
        if (!text.contains("===") && !text.contains("------")) {
            out.add(BbBlock.Rich(text, spans))
            return
        }
        val lines = text.split('\n')
        val accText = StringBuilder()
        val accSpans = ArrayList<BbSpan>()
        var charCursor = 0

        fun flushAcc() {
            val s = accText.toString().trim('\n')
            if (s.isNotBlank()) {
                out.add(BbBlock.Rich(s, accSpans.toList()))
            }
            accText.setLength(0)
            accSpans.clear()
        }

        for ((idx, line) in lines.withIndex()) {
            val lineStart = charCursor
            val lineEnd = lineStart + line.length
            val trimmed = line.trim()
            val isDivider = trimmed.matches(Regex("""^={6,}$|^-{6,}$"""))
            val headMatch = if (!isDivider) headingLineRegex.matchEntire(trimmed) else null

            when {
                isDivider -> {
                    flushAcc()
                    out.add(BbBlock.Divider)
                }
                headMatch != null -> {
                    flushAcc()
                    out.add(BbBlock.Rich(headMatch.groupValues[1].trim(), isHeading = true))
                }
                else -> {
                    if (accText.isNotEmpty()) accText.append('\n')
                    val offsetInAcc = accText.length
                    accText.append(line)
                    for (sp in spans) {
                        val ovStart = maxOf(sp.start, lineStart)
                        val ovEnd = minOf(sp.end, lineEnd)
                        if (ovEnd > ovStart) {
                            accSpans.add(
                                sp.copy(
                                    start = offsetInAcc + (ovStart - lineStart),
                                    end = offsetInAcc + (ovEnd - lineStart),
                                ),
                            )
                        }
                    }
                }
            }
            charCursor = lineEnd + if (idx < lines.lastIndex) 1 else 0
        }
        flushAcc()
    }

    private data class QuoteHeaderMatch(
        val nextIndex: Int,
        val quote: BbBlock.Quote,
    )

    private fun matchStandaloneReplyHeaderAt(input: String, index: Int): QuoteHeaderMatch? {
        if (!input.startsWith("[b]Reply to ", index, ignoreCase = true) &&
            !input.startsWith("[pid=", index, ignoreCase = true) &&
            !input.startsWith("[tid=", index, ignoreCase = true)
        ) {
            return null
        }
        val tail = input.substring(index)
        qAnonyRegex.matchAt(tail, 0)?.let { m ->
            return QuoteHeaderMatch(
                index + m.range.last + 1,
                BbBlock.Quote(
                    author = NameUtils.formatDisplayName("#anony_${m.groupValues[4]}"),
                    targetPid = m.groupValues[1].toIntOrNull(),
                    floor = m.groupValues[5].takeIf { it.isNotEmpty() }?.let { "${it}楼" },
                    date = m.groupValues[6].trim(),
                ),
            )
        }
        qAnonyReplyPostRegex.matchAt(tail, 0)?.let { m ->
            return QuoteHeaderMatch(
                index + m.range.last + 1,
                BbBlock.Quote(
                    author = NameUtils.formatDisplayName("#anony_${m.groupValues[4]}"),
                    targetPid = m.groupValues[1].toIntOrNull(),
                    floor = m.groupValues[5].takeIf { it.isNotEmpty() }?.let { "${it}楼" },
                    date = m.groupValues[6].trim(),
                ),
            )
        }
        qAnonyReplyTopicRegex.matchAt(tail, 0)?.let { m ->
            return QuoteHeaderMatch(
                index + m.range.last + 1,
                BbBlock.Quote(
                    author = NameUtils.formatDisplayName("#anony_${m.groupValues[2]}"),
                    targetTid = m.groupValues[1].toIntOrNull(),
                    floor = m.groupValues[3].takeIf { it.isNotEmpty() }?.let { "${it}楼" },
                    date = m.groupValues[4].trim(),
                    isMainFloor = true,
                ),
            )
        }
        qReplyRegex.matchAt(tail, 0)?.let { m ->
            return QuoteHeaderMatch(
                index + m.range.last + 1,
                BbBlock.Quote(
                    author = NameUtils.formatDisplayName(m.groupValues[5].trim()),
                    targetPid = m.groupValues[1].toIntOrNull(),
                    targetTid = m.groupValues[2].toIntOrNull(),
                    date = m.groupValues[6].trim(),
                ),
            )
        }
        qReplyPostRegex.matchAt(tail, 0)?.let { m ->
            return QuoteHeaderMatch(
                index + m.range.last + 1,
                BbBlock.Quote(
                    author = NameUtils.formatDisplayName(m.groupValues[5].trim()),
                    targetPid = m.groupValues[1].toIntOrNull(),
                    targetTid = m.groupValues[2].toIntOrNull(),
                    date = m.groupValues[6].trim(),
                ),
            )
        }
        qTopicRegex.matchAt(tail, 0)?.let { m ->
            return QuoteHeaderMatch(
                index + m.range.last + 1,
                BbBlock.Quote(
                    author = NameUtils.formatDisplayName(m.groupValues[3].trim()),
                    targetTid = m.groupValues[1].toIntOrNull(),
                    isMainFloor = true,
                    date = m.groupValues[4].trim(),
                ),
            )
        }
        qReplyTopicRegex.matchAt(tail, 0)?.let { m ->
            return QuoteHeaderMatch(
                index + m.range.last + 1,
                BbBlock.Quote(
                    author = NameUtils.formatDisplayName(m.groupValues[3].trim()),
                    targetTid = m.groupValues[1].toIntOrNull(),
                    isMainFloor = true,
                    date = m.groupValues[4].trim(),
                ),
            )
        }
        return null
    }

    private fun parseQuoteBlock(
        inner: String,
        ctx: BbParseContext,
        codeTokens: List<String>,
    ): BbBlock.Quote {
        val trimmed = inner.trimStart()
        val match = matchStandaloneReplyHeaderAt(trimmed, 0)
        if (match != null) {
            val rest = trimmed.substring(match.nextIndex).trimStart('\n', '\r', ' ')
            return match.quote.copy(blocks = parseBlocks(rest, ctx, codeTokens))
        }
        val quoteRef = ThreadTreeBuilder.extractPrimaryQuoteRef("[quote]$inner", ctx.tid ?: 0)
        val rawAuthor = Regex("""Post by\s*\[?([^\]\[\n]+)""").find(inner)?.groupValues?.get(1)?.trim().orEmpty()
        return BbBlock.Quote(
            author = if (rawAuthor.startsWith("#anony_")) NameUtils.formatDisplayName(rawAuthor) else rawAuthor,
            targetPid = quoteRef?.targetPid,
            targetTid = quoteRef?.targetTid,
            isMainFloor = quoteRef?.isMainFloor == true,
            blocks = parseBlocks(inner, ctx, codeTokens),
        )
    }

    private fun parseTableRows(
        inner: String,
        ctx: BbParseContext,
        codeTokens: List<String>,
    ): List<BbTableRow> {
        val trRegex = Regex("""\[(/?)(tr|td)((?:[\s=\d][^\]\[]*)?)\]""", RegexOption.IGNORE_CASE)
        val rows = ArrayList<BbTableRow>()
        var currentIsHeader = false
        var currentCells: MutableList<BbTableCell>? = null
        var cellStart = -1
        var cellColSpan = 1
        var cellRowSpan = 1
        var rowOpen = false

        fun closeCell(pos: Int) {
            if (cellStart < 0) return
            val cellContent = inner.substring(cellStart, pos)
            val blocks = parseBlocks(cellContent, ctx, codeTokens)
            if (!rowOpen) {
                currentCells = ArrayList()
                rowOpen = true
            }
            currentCells?.add(BbTableCell(blocks = blocks, colSpan = cellColSpan, rowSpan = cellRowSpan))
            cellStart = -1
            cellColSpan = 1
            cellRowSpan = 1
        }

        fun closeRow() {
            if (!rowOpen) return
            val cells = currentCells ?: mutableListOf()
            if (cells.isNotEmpty()) {
                rows.add(BbTableRow(isHeader = currentIsHeader, cells = cells))
            }
            currentCells = null
            currentIsHeader = false
            rowOpen = false
        }

        val spanRegex = Regex("""(colspan|rowspan)\s*=?\s*(\d{1,2})""", RegexOption.IGNORE_CASE)
        for (m in trRegex.findAll(inner)) {
            val isClose = m.groupValues[1].isNotEmpty()
            val tag = m.groupValues[2].lowercase()
            val opts = m.groupValues[3]
            when (tag to isClose) {
                "tr" to false -> {
                    closeCell(m.range.first)
                    closeRow()
                    currentIsHeader = opts.lowercase().contains("th")
                    currentCells = ArrayList()
                    rowOpen = true
                }
                "tr" to true -> {
                    closeCell(m.range.first)
                    closeRow()
                }
                "td" to false -> {
                    closeCell(m.range.first)
                    if (!rowOpen) {
                        currentCells = ArrayList()
                        rowOpen = true
                    }
                    cellColSpan = 1
                    cellRowSpan = 1
                    for (sm in spanRegex.findAll(opts)) {
                        val v = sm.groupValues[2].toIntOrNull()?.coerceIn(1, 12) ?: 1
                        if (sm.groupValues[1].equals("colspan", ignoreCase = true)) {
                            cellColSpan = v
                        } else {
                            cellRowSpan = v
                        }
                    }
                    cellStart = m.range.last + 1
                }
                "td" to true -> {
                    closeCell(m.range.first)
                }
            }
        }
        closeCell(inner.length)
        closeRow()
        return rows
    }

    private fun splitListItems(
        inner: String,
        ctx: BbParseContext,
        codeTokens: List<String>,
    ): List<List<BbBlock>> {
        val parts = Regex("""\[\*\]""").split(inner)
        val result = ArrayList<List<BbBlock>>()
        for ((idx, part) in parts.withIndex()) {
            if (idx == 0 && part.isBlank()) continue
            val itemBlocks = parseBlocks(part.trim(), ctx, codeTokens)
            if (itemBlocks.isNotEmpty()) result.add(itemBlocks)
        }
        return result
    }

    private data class InlineResult(
        val nextIndex: Int,
        val plainText: String = "",
        val spans: List<BbSpan> = emptyList(),
        val blocks: List<BbBlock>? = null,
    )

    private fun internalUrl(ctx: BbParseContext, path: String): String {
        val clean = ctx.baseUrl.trimEnd('/')
        return "$clean$path"
    }

    private fun userProfileUrl(ctx: BbParseContext, identity: String): String {
        val digitsOnly = Regex("""^\d+$""").matches(identity)
        return if (digitsOnly) {
            internalUrl(ctx, "/nuke.php?func=ucp&uid=$identity")
        } else {
            val enc = runCatching { URLEncoder.encode(identity, "UTF-8") }.getOrDefault(identity)
            internalUrl(ctx, "/nuke.php?func=ucp&username=$enc")
        }
    }

    private fun parseInlineAt(
        input: String,
        index: Int,
        close: Int,
        tagContent: String,
        lower: String,
        ctx: BbParseContext,
        codeTokens: List<String>,
    ): InlineResult? {
        val typeMap = mapOf(
            "b" to BbSpanType.BOLD,
            "i" to BbSpanType.ITALIC,
            "u" to BbSpanType.UNDERLINE,
            "del" to BbSpanType.STRIKE,
            "s" to BbSpanType.STRIKE,
            "sup" to BbSpanType.SUP,
            "sub" to BbSpanType.SUB,
        )
        val baseName = lower.substringBefore('=')
        if (typeMap.containsKey(baseName)) {
            val closeTag = "[/$baseName]"
            val endIdx = findMatchingClose(input, close + 1, baseName)
            if (endIdx != null) {
                val rawInner = input.substring(close + 1, endIdx)
                // 如果内部含块级元素（如图片），不要扁平化，转为块级序列并传播行内样式到文本块
                if (containsBlockTag(rawInner)) {
                    val childBlocks = parseBlocks(rawInner, ctx, codeTokens)
                    val spanType = typeMap[baseName]!!
                    val styled = childBlocks.map { b ->
                        if (b is BbBlock.Rich && b.text.isNotEmpty()) {
                            b.copy(spans = b.spans + BbSpan(0, b.text.length, spanType))
                        } else b
                    }
                    return InlineResult(nextIndex = endIdx + closeTag.length, blocks = styled)
                }
                val innerText = parseInlineText(rawInner, ctx, codeTokens)
                val type = typeMap[baseName]!!
                val combined = ArrayList<BbSpan>(innerText.spans)
                if (innerText.text.isNotEmpty()) {
                    combined.add(BbSpan(0, innerText.text.length, type))
                }
                return InlineResult(
                    nextIndex = endIdx + closeTag.length,
                    plainText = innerText.text,
                    spans = combined,
                )
            }
        }

        if (lower.startsWith("color=")) {
            val rawColor = tagContent.substringAfter('=').trim()
            val endIdx = findMatchingClose(input, close + 1, "color")
            if (endIdx != null) {
                val rawInner = input.substring(close + 1, endIdx)
                val isBg = rawColor.lowercase().startsWith("bg")
                val spanType = if (isBg) BbSpanType.BG_COLOR else BbSpanType.COLOR
                val colorValue = if (isBg) rawColor.substring(2).trim() else rawColor
                if (containsBlockTag(rawInner)) {
                    val childBlocks = parseBlocks(rawInner, ctx, codeTokens).map { b ->
                        if (b is BbBlock.Rich && b.text.isNotEmpty()) {
                            b.copy(spans = b.spans + BbSpan(0, b.text.length, spanType, colorValue))
                        } else b
                    }
                    return InlineResult(nextIndex = endIdx + "[/color]".length, blocks = childBlocks)
                }
                val innerText = parseInlineText(rawInner, ctx, codeTokens)
                val combined = ArrayList<BbSpan>(innerText.spans)
                if (innerText.text.isNotEmpty()) {
                    combined.add(BbSpan(0, innerText.text.length, spanType, colorValue))
                }
                return InlineResult(
                    nextIndex = endIdx + "[/color]".length,
                    plainText = innerText.text,
                    spans = combined,
                )
            }
        }

        if (lower.startsWith("size=")) {
            val sizeArg = tagContent.substringAfter('=').trim().lowercase()
            val endIdx = findMatchingClose(input, close + 1, "size")
            if (endIdx != null) {
                val rawInner = input.substring(close + 1, endIdx)
                if (containsBlockTag(rawInner)) {
                    val childBlocks = parseBlocks(rawInner, ctx, codeTokens)
                    return InlineResult(nextIndex = endIdx + "[/size]".length, blocks = childBlocks)
                }
                val innerText = parseInlineText(rawInner, ctx, codeTokens)
                val combined = ArrayList<BbSpan>(innerText.spans)
                if (innerText.text.isNotEmpty() && sizeArg.isNotEmpty()) {
                    combined.add(BbSpan(0, innerText.text.length, BbSpanType.FONT_SIZE, sizeArg))
                }
                return InlineResult(
                    nextIndex = endIdx + "[/size]".length,
                    plainText = innerText.text,
                    spans = combined,
                )
            }
        }

        if (lower.startsWith("font=")) {
            val endIdx = findMatchingClose(input, close + 1, "font")
            if (endIdx != null) {
                val innerText = parseInlineText(input.substring(close + 1, endIdx), ctx, codeTokens)
                return InlineResult(
                    nextIndex = endIdx + "[/font]".length,
                    plainText = innerText.text,
                    spans = innerText.spans,
                )
            }
        }

        // [url=...]text[/url] / [url]url[/url]
        if (lower == "url" || lower.startsWith("url=")) {
            val rawUrl = if (lower.startsWith("url=")) tagContent.substringAfter('=').trim() else ""
            val endIdx = findMatchingClose(input, close + 1, "url")
            if (endIdx != null) {
                val innerRaw = input.substring(close + 1, endIdx)
                val innerTrim = innerRaw.trim()
                // 若内部包含 [img]，直接显示图片而非被转成纯文本 URL
                if (containsBlockTag(innerRaw)) {
                    val childBlocks = parseBlocks(innerRaw, ctx, codeTokens)
                    return InlineResult(nextIndex = endIdx + "[/url]".length, blocks = childBlocks)
                }
                val innerText = parseInlineText(innerRaw, ctx, codeTokens)
                val targetRaw = rawUrl.ifEmpty { innerTrim }
                val targetUrl = normalizeGeneralUrl(ctx, targetRaw)
                val label = when {
                    rawUrl.isNotEmpty() -> innerText.text.ifBlank { rawUrl }
                    innerTrim.startsWith("/") -> "[站内链接]"
                    else -> innerText.text.ifBlank { targetUrl }
                }
                val combined = ArrayList<BbSpan>(innerText.spans)
                if (label.isNotEmpty() && targetUrl.isNotEmpty()) {
                    combined.add(BbSpan(0, label.length, BbSpanType.LINK, targetUrl))
                }
                return InlineResult(
                    nextIndex = endIdx + "[/url]".length,
                    plainText = label,
                    spans = combined,
                )
            }
        }

        // [pid=P,T,F]...[/pid]
        if (lower.startsWith("pid=")) {
            val endIdx = findMatchingClose(input, close + 1, "pid")
            if (endIdx != null) {
                val pidPart = tagContent.substringAfter('=').split(',').firstOrNull()?.trim().orEmpty()
                val innerText = parseInlineText(input.substring(close + 1, endIdx), ctx, codeTokens)
                val label = innerText.text.ifBlank { "Reply" }
                val combined = ArrayList<BbSpan>(innerText.spans)
                if (pidPart.toIntOrNull() != null && label.isNotEmpty()) {
                    val href = internalUrl(ctx, "/read.php?searchpost=1&pid=$pidPart")
                    combined.add(BbSpan(0, label.length, BbSpanType.LINK, href))
                }
                return InlineResult(nextIndex = endIdx + "[/pid]".length, plainText = label, spans = combined)
            }
        }

        // [tid=T]...[/tid]
        if (lower.startsWith("tid=")) {
            val endIdx = findMatchingClose(input, close + 1, "tid")
            if (endIdx != null) {
                val tidPart = tagContent.substringAfter('=').trim()
                val innerText = parseInlineText(input.substring(close + 1, endIdx), ctx, codeTokens)
                val label = innerText.text.ifBlank { "Topic" }
                val combined = ArrayList<BbSpan>(innerText.spans)
                if (tidPart.toIntOrNull() != null && label.isNotEmpty()) {
                    val href = internalUrl(ctx, "/read.php?tid=$tidPart")
                    combined.add(BbSpan(0, label.length, BbSpanType.LINK, href))
                }
                return InlineResult(nextIndex = endIdx + "[/tid]".length, plainText = label, spans = combined)
            }
        }

        // [fid=...] / [stid=...]
        if (lower == "fid" || lower.startsWith("fid=") || lower == "stid" || lower.startsWith("stid=")) {
            val isStid = lower.startsWith("stid")
            val tagName = if (isStid) "stid" else "fid"
            val endIdx = findMatchingClose(input, close + 1, tagName)
            if (endIdx != null) {
                val arg = if (lower.contains('=')) tagContent.substringAfter('=').trim() else ""
                val innerText = parseInlineText(input.substring(close + 1, endIdx), ctx, codeTokens)
                val id = arg.ifEmpty { innerText.text.trim() }
                val title = if (arg.isNotEmpty()) {
                    innerText.text.trim().ifEmpty { id }
                } else {
                    "${if (isStid) "合集" else "版面"}${innerText.text.trim()}"
                }
                val combined = ArrayList<BbSpan>(innerText.spans)
                if (id.isNotEmpty() && title.isNotEmpty()) {
                    val href = internalUrl(ctx, "/thread.php?$tagName=$id")
                    combined.add(BbSpan(0, title.length, BbSpanType.LINK, href))
                }
                return InlineResult(nextIndex = endIdx + "[/$tagName]".length, plainText = title, spans = combined)
            }
        }

        // [uid=123]Name[/uid] / [uid]Name[/uid]
        if (lower == "uid" || lower.startsWith("uid=")) {
            val endIdx = findMatchingClose(input, close + 1, "uid")
            if (endIdx != null) {
                val arg = if (lower.startsWith("uid=")) tagContent.substringAfter('=').trim() else ""
                val innerText = parseInlineText(input.substring(close + 1, endIdx), ctx, codeTokens)
                val rawLabel = innerText.text.trim().ifEmpty { arg }
                val display = if (rawLabel.startsWith("#anony_")) NameUtils.formatDisplayName(rawLabel) else rawLabel
                val identity = arg.ifEmpty { rawLabel }
                val combined = ArrayList<BbSpan>(innerText.spans)
                if (identity.isNotEmpty() && display.isNotEmpty() && !identity.startsWith("#anony_")) {
                    combined.add(BbSpan(0, display.length, BbSpanType.LINK, userProfileUrl(ctx, identity)))
                }
                return InlineResult(nextIndex = endIdx + "[/uid]".length, plainText = display, spans = combined)
            }
        }

        // [@username]
        if (lower.startsWith("@")) {
            val user = tagContent.substring(1).trim()
            if (user.isNotEmpty()) {
                val label = "@$user"
                val span = BbSpan(0, label.length, BbSpanType.LINK, userProfileUrl(ctx, user))
                return InlineResult(nextIndex = close + 1, plainText = label, spans = listOf(span))
            }
            return InlineResult(nextIndex = close + 1, plainText = "")
        }

        // [attach]url[/attach]
        if (lower == "attach") {
            val endIdx = input.indexOf("[/attach]", close + 1, ignoreCase = true)
            if (endIdx >= 0) {
                val rawUrl = input.substring(close + 1, endIdx).trim()
                val url = NgaDomains.normalizeImageUrl(rawUrl, ctx.baseUrl)
                val label = "[附件]"
                val spans = if (url.isNotEmpty()) listOf(BbSpan(0, label.length, BbSpanType.LINK, url)) else emptyList()
                return InlineResult(nextIndex = endIdx + "[/attach]".length, plainText = label, spans = spans)
            }
        }

        // [flash] / [media]
        if (lower == "flash" || lower.startsWith("flash=") || lower == "media" || lower.startsWith("media=")) {
            val tagName = if (lower.startsWith("flash")) "flash" else "media"
            val endIdx = input.indexOf("[/$tagName]", close + 1, ignoreCase = true)
            if (endIdx >= 0) {
                val raw = input.substring(close + 1, endIdx).trim()
                val isAtt = raw.startsWith("./") || raw.startsWith("mon_") || raw.startsWith("/attachments/")
                val url = if (isAtt) NgaDomains.normalizeImageUrl(raw, ctx.baseUrl) else normalizeGeneralUrl(ctx, raw)
                val label = if (isAtt) "[音视频附件]" else "[音视频链接]"
                val spans = if (url.isNotEmpty()) listOf(BbSpan(0, label.length, BbSpanType.LINK, url)) else emptyList()
                return InlineResult(nextIndex = endIdx + "[/$tagName]".length, plainText = label, spans = spans)
            }
        }

        // [dice]...[/dice] —— 使用确定性 DiceRoller 算出结果（1:1 对齐 v1.1.22）
        if (lower.startsWith("dice")) {
            val endIdx = input.indexOf("[/dice]", close + 1, ignoreCase = true)
            if (endIdx >= 0) {
                val expr = input.substring(close + 1, endIdx).trim()
                val badge: String
                val detail: String
                if (ctx.authorId != null && ctx.tid != null && ctx.pid != null) {
                    val res = DiceRoller.roll(expr, DiceContext(ctx.authorId, ctx.tid, ctx.pid))
                    badge = "🎲 ${res.original} → ${res.total}"
                    detail = "${res.expanded} = ${res.total}"
                } else {
                    badge = "🎲 $expr"
                    detail = expr
                }
                return InlineResult(
                    nextIndex = endIdx + "[/dice]".length,
                    plainText = badge,
                    spans = listOf(BbSpan(0, badge.length, BbSpanType.DICE, detail)),
                )
            }
            return InlineResult(close + 1, "")
        }

        if (lower.startsWith("crypt") || lower.startsWith("dict")) {
            return InlineResult(nextIndex = close + 1, plainText = "")
        }
        return null
    }

    private fun containsBlockTag(s: String): Boolean {
        val lower = s.lowercase()
        return lower.contains("[img") || lower.contains("[noimg") ||
            lower.contains("[quote") || lower.contains("[collapse") ||
            lower.contains("[table") || lower.contains("[list") ||
            lower.contains("[album") || lower.contains("[[[nga_code_")
    }

    private fun normalizeGeneralUrl(ctx: BbParseContext, raw: String): String {
        val trimmed = raw.trim().replace("&amp;", "&")
        if (trimmed.isEmpty()) return ""
        val converted = NgaDomains.normalizeImageUrl(trimmed, ctx.baseUrl)
        if (trimmed.startsWith("http://", ignoreCase = true) ||
            trimmed.startsWith("https://", ignoreCase = true) ||
            trimmed.startsWith("//") ||
            trimmed.startsWith("/") ||
            trimmed.startsWith("./mon_") ||
            trimmed.startsWith("mon_")
        ) {
            return converted
        }
        return if (trimmed.contains('.') && !trimmed.contains(' ')) "https://$trimmed" else trimmed
    }

    private fun applyDictToBlocks(blocks: List<BbBlock>, defs: Map<String, String>): List<BbBlock> =
        blocks.map { block ->
            when (block) {
                is BbBlock.Rich -> {
                    val newSpans = ArrayList<BbSpan>(block.spans)
                    for ((term, def) in defs) {
                        var from = 0
                        while (from < block.text.length) {
                            val idx = block.text.indexOf(term, from)
                            if (idx < 0) break
                            newSpans.add(BbSpan(idx, idx + term.length, BbSpanType.DICT, "$term\u0000$def"))
                            from = idx + term.length
                        }
                    }
                    block.copy(spans = newSpans)
                }
                is BbBlock.Collapse -> block.copy(blocks = applyDictToBlocks(block.blocks, defs))
                is BbBlock.Quote -> block.copy(blocks = applyDictToBlocks(block.blocks, defs))
                is BbBlock.Spoiler -> block.copy(blocks = applyDictToBlocks(block.blocks, defs))
                is BbBlock.Album -> block.copy(blocks = applyDictToBlocks(block.blocks, defs))
                is BbBlock.Headline -> block.copy(items = block.items.map { applyDictToBlocks(it, defs) })
                is BbBlock.ListBlock -> block.copy(items = block.items.map { applyDictToBlocks(it, defs) })
                is BbBlock.TableBlock -> block.copy(
                    rows = block.rows.map { row ->
                        row.copy(cells = row.cells.map { cell -> cell.copy(blocks = applyDictToBlocks(cell.blocks, defs)) })
                    },
                )
                else -> block
            }
        }

    private fun findMatchingClose(input: String, from: Int, tag: String): Int? {
        val openRegex = Regex("""\[$tag(?:=[^\]]*)?\]""", RegexOption.IGNORE_CASE)
        val closeRegex = Regex("""\[/$tag\]""", RegexOption.IGNORE_CASE)
        var depth = 1
        var pos = from
        while (pos < input.length) {
            val nextClose = closeRegex.find(input, pos) ?: return null
            val nextOpen = openRegex.find(input, pos)
            if (nextOpen != null && nextOpen.range.first < nextClose.range.first) {
                depth++
                pos = nextOpen.range.last + 1
            } else {
                depth--
                if (depth == 0) return nextClose.range.first
                pos = nextClose.range.last + 1
            }
        }
        return null
    }
}
