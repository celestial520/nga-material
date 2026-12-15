package com.nga.material.nga_material.core.nga

/** 极简文本 + 选区模型，避免核心逻辑依赖 Android/Compose。 */
data class TextEditValue(
    val text: String,
    val selectionBase: Int = text.length,
    val selectionExtent: Int = text.length,
)

data class TextEditResult(
    val text: String,
    val selectionBase: Int,
    val selectionExtent: Int,
) {
    val isCollapsed: Boolean get() = selectionBase == selectionExtent
}

object BbCodeEditorUtils {
    private fun normalizeRange(value: TextEditValue): Pair<Int, Int> {
        val text = value.text
        val rawStart: Int
        val rawEnd: Int
        if (value.selectionBase < 0 || value.selectionExtent < 0) {
            rawStart = text.length
            rawEnd = text.length
        } else {
            rawStart = value.selectionBase.coerceIn(0, text.length)
            rawEnd = value.selectionExtent.coerceIn(0, text.length)
        }
        return if (rawStart <= rawEnd) rawStart to rawEnd else rawEnd to rawStart
    }

    fun wrapSelectionWithTag(
        value: TextEditValue,
        openTag: String,
        closeTag: String,
        placeholder: String = "",
    ): TextEditResult {
        val text = value.text
        val (start, end) = normalizeRange(value)
        if (start != end) {
            val selected = text.substring(start, end)
            val inserted = "$openTag$selected$closeTag"
            val nextText = text.replaceRange(start, end, inserted)
            val cursor = start + inserted.length
            return TextEditResult(nextText, cursor, cursor)
        }
        val inserted = "$openTag$placeholder$closeTag"
        val nextText = text.replaceRange(start, end, inserted)
        if (placeholder.isEmpty()) {
            val cursor = start + openTag.length
            return TextEditResult(nextText, cursor, cursor)
        }
        val base = start + openTag.length
        return TextEditResult(nextText, base, base + placeholder.length)
    }

    fun insertSnippetAtCursor(value: TextEditValue, snippet: String): TextEditResult {
        val text = value.text
        val (start, end) = normalizeRange(value)
        val nextText = text.replaceRange(start, end, snippet)
        val cursor = start + snippet.length
        return TextEditResult(nextText, cursor, cursor)
    }

    fun buildLinkBbCode(url: String, label: String = ""): String {
        val trimmedUrl = url.trim()
        val trimmedLabel = label.trim()
        if (trimmedUrl.isEmpty()) return ""
        if (trimmedLabel.isEmpty()) return "[url]$trimmedUrl[/url]"
        return "[url=$trimmedUrl]$trimmedLabel[/url]"
    }

    fun buildCollapseOpenTag(title: String): String {
        val sanitized = title.replace("]", "").trim()
        if (sanitized.isEmpty()) return "[collapse]"
        return "[collapse=$sanitized]"
    }
}
