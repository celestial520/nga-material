package com.nga.material.nga_material.core.nga

/**
 * 原生 BBCode 解析器：把 NGA UBB 转为结构化块列表，供 Compose 原生渲染。
 * 绝不使用 WebView 渲染楼层正文。
 */
sealed class BbBlock {
    data class Rich(
        val text: String,
        val spans: List<BbSpan> = emptyList(),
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
        val isMainFloor: Boolean = false,
        val blocks: List<BbBlock> = emptyList(),
    ) : BbBlock()

    data class Code(val text: String) : BbBlock()

    data class Spoiler(val blocks: List<BbBlock>) : BbBlock()
}

enum class BbSpanType { BOLD, ITALIC, UNDERLINE, STRIKE, COLOR, LINK, SPOILER }

data class BbSpan(
    val start: Int,
    val end: Int,
    val type: BbSpanType,
    val value: String = "",
)

object BbCodeParser {
    private val colorMap = mapOf(
        "skyblue" to 0xFF87CEEB, "royalblue" to 0xFF4169E1, "blue" to 0xFF0000FF,
        "darkblue" to 0xFF00008B, "orange" to 0xFFFFA500, "orangered" to 0xFFFF4500,
        "crimson" to 0xFFDC143C, "red" to 0xFFFF0000, "firebrick" to 0xFFB22222,
        "darkred" to 0xFF8B0000, "green" to 0xFF008000, "limegreen" to 0xFF32CD32,
        "seagreen" to 0xFF2E8B57, "teal" to 0xFF008080, "deeppink" to 0xFFFF1493,
        "tomato" to 0xFFFF6347, "coral" to 0xFFFF7F50, "purple" to 0xFF800080,
        "indigo" to 0xFF4B0082, "chocolate" to 0xFFD2691E, "silver" to 0xFFC0C0C0,
    )

    fun colorValue(name: String): Int? = colorMap[name.trim().lowercase()]?.toInt()

    fun parse(raw: String): List<BbBlock> {
        if (raw.isBlank()) return emptyList()
        return parseBlocks(raw.replace("\r\n", "\n"))
    }

    private fun parseBlocks(input: String): List<BbBlock> {
        val blocks = ArrayList<BbBlock>()
        var i = 0
        val textBuffer = StringBuilder()
        val spans = ArrayList<BbSpan>()

        fun flushText() {
            val t = textBuffer.toString().trim()
            if (t.isNotEmpty()) {
                val adjusted = spans.mapNotNull { span ->
                    val s = span.start.coerceIn(0, textBuffer.length)
                    val e = span.end.coerceIn(s, textBuffer.length)
                    if (e > s) span.copy(start = s, end = e) else null
                }
                blocks.add(BbBlock.Rich(textBuffer.toString(), adjusted))
            }
            textBuffer.setLength(0)
            spans.clear()
        }

        while (i < input.length) {
            if (input[i] != '[') {
                textBuffer.append(input[i])
                i++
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

            if (lower.startsWith("img")) {
                val body = input.substring(close + 1, input.length)
                val endIdx = body.indexOf("[/img]", ignoreCase = true)
                if (endIdx >= 0) {
                    val url = body.substring(0, endIdx).trim()
                    if (url.isNotEmpty()) {
                        flushText()
                        blocks.add(BbBlock.Image(url))
                        i = close + 1 + endIdx + "[/img]".length
                        continue
                    }
                }
            }

            if (lower == "quote" || lower.startsWith("quote=")) {
                val endIdx = findMatchingClose(input, close + 1, "quote")
                if (endIdx != null) {
                    flushText()
                    val inner = input.substring(close + 1, endIdx)
                    val quoteRef = ThreadTreeBuilder.extractPrimaryQuoteRef("[quote]$inner", 0)
                    val headerAuthor = Regex("Post by\\s*\\[?([^\\]\\[\\n]+)").find(inner)?.groupValues?.get(1)?.trim() ?: ""
                    blocks.add(
                        BbBlock.Quote(
                            author = headerAuthor,
                            targetPid = quoteRef?.targetPid,
                            targetTid = quoteRef?.targetTid,
                            isMainFloor = quoteRef?.isMainFloor == true,
                            blocks = parseBlocks(inner),
                        )
                    )
                    i = endIdx + "[/quote]".length
                    continue
                }
            }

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
                    blocks.add(BbBlock.Collapse(title.ifEmpty { "折叠内容" }, parseBlocks(inner)))
                    i = endIdx + "[/collapse]".length
                    continue
                }
            }

            if (lower == "code") {
                val endIdx = input.indexOf("[/code]", close + 1, ignoreCase = true)
                if (endIdx >= 0) {
                    flushText()
                    blocks.add(BbBlock.Code(input.substring(close + 1, endIdx)))
                    i = endIdx + "[/code]".length
                    continue
                }
            }

            if (lower == "h") {
                val endIdx = input.indexOf("[/h]", close + 1, ignoreCase = true)
                if (endIdx >= 0) {
                    flushText()
                    blocks.add(BbBlock.Spoiler(parseBlocks(input.substring(close + 1, endIdx))))
                    i = endIdx + "[/h]".length
                    continue
                }
            }

            // 行内标签解析
            val inlineResult = parseInlineAt(input, i, close, tagContent, lower)
            if (inlineResult != null) {
                if (inlineResult.block != null) {
                    flushText()
                    blocks.add(inlineResult.block)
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
                val emoji = tagContent.substringAfter("s:").trim()
                textBuffer.append('[').append(emoji).append(']')
                i = close + 1
                continue
            }

            // 未知标签直接忽略
            i = close + 1
        }
        flushText()
        return blocks
    }

    private data class InlineResult(
        val nextIndex: Int,
        val plainText: String = "",
        val spans: List<BbSpan> = emptyList(),
        val block: BbBlock? = null,
    )

    private fun parseInlineAt(
        input: String,
        index: Int,
        close: Int,
        tagContent: String,
        lower: String,
    ): InlineResult? {
        val simpleTags = mapOf(
            "b" to "[/b]", "i" to "[/i]", "u" to "[/u]",
            "del" to "[/del]", "s" to "[/s]",
        )
        val typeMap = mapOf(
            "b" to BbSpanType.BOLD, "i" to BbSpanType.ITALIC, "u" to BbSpanType.UNDERLINE,
            "del" to BbSpanType.STRIKE, "s" to BbSpanType.STRIKE,
        )
        val baseName = lower.substringBefore('=')
        if (simpleTags.containsKey(baseName)) {
            val closeTag = simpleTags[baseName]!!
            val endIdx = input.indexOf(closeTag, close + 1, ignoreCase = true)
            if (endIdx >= 0) {
                val inner = input.substring(close + 1, endIdx)
                val innerBlocks = parseBlocks(inner)
                val plain = innerBlocks.filterIsInstance<BbBlock.Rich>().joinToString("") { it.text }
                val type = typeMap[baseName] ?: BbSpanType.BOLD
                return InlineResult(
                    nextIndex = endIdx + closeTag.length,
                    plainText = plain,
                    spans = listOf(BbSpan(0, plain.length, type)),
                )
            }
        }

        if (lower.startsWith("color=")) {
            val colorName = tagContent.substringAfter('=').trim()
            val endIdx = input.indexOf("[/color]", close + 1, ignoreCase = true)
            if (endIdx >= 0) {
                val inner = input.substring(close + 1, endIdx)
                return InlineResult(
                    nextIndex = endIdx + "[/color]".length,
                    plainText = inner,
                    spans = listOf(BbSpan(0, inner.length, BbSpanType.COLOR, colorName)),
                )
            }
        }

        if (lower.startsWith("url")) {
            val url = if (lower.startsWith("url=")) tagContent.substringAfter('=').trim() else ""
            val endIdx = input.indexOf("[/url]", close + 1, ignoreCase = true)
            if (endIdx >= 0) {
                val inner = input.substring(close + 1, endIdx)
                val label = if (inner.isBlank()) url else inner
                return InlineResult(
                    nextIndex = endIdx + "[/url]".length,
                    plainText = label,
                    spans = listOf(
                        BbSpan(0, label.length, BbSpanType.LINK, url.ifEmpty { inner }),
                    ),
                )
            }
        }

        if (lower.startsWith("pid=") || lower.startsWith("tid=")) {
            val endName = if (lower.startsWith("pid=")) "[/pid]" else "[/tid]"
            val endIdx = input.indexOf(endName, close + 1, ignoreCase = true)
            if (endIdx >= 0) {
                val inner = input.substring(close + 1, endIdx)
                return InlineResult(nextIndex = endIdx + endName.length, plainText = inner)
            }
        }

        if (lower.startsWith("uid=")) {
            val endIdx = input.indexOf("[/uid]", close + 1, ignoreCase = true)
            if (endIdx >= 0) {
                val inner = input.substring(close + 1, endIdx)
                return InlineResult(nextIndex = endIdx + "[/uid]".length, plainText = inner)
            }
        }

        if (lower.startsWith("@" ) || lower.startsWith("dice") || lower.startsWith("crypt") || lower.startsWith("dict")) {
            return InlineResult(nextIndex = close + 1, plainText = "")
        }
        return null
    }

    private fun findMatchingClose(input: String, from: Int, tag: String): Int? {
        val openRegex = Regex("\\[$tag(?:=[^\\]]*)?\\]", RegexOption.IGNORE_CASE)
        val closeRegex = Regex("\\[/$tag\\]", RegexOption.IGNORE_CASE)
        var depth = 1
        var pos = from
        while (pos < input.length) {
            val nextClose = closeRegex.find(input, pos)
            val nextOpen = openRegex.find(input, pos)
            if (nextClose == null) return null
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
