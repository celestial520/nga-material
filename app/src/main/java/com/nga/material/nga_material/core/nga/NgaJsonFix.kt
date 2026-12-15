package com.nga.material.nga_material.core.nga

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

/**
 * NGA 非标准 JSON 修复工具（逐行移植 v1.1.22 lib/core/code_utils.dart）。
 * 官方 App 签名通道返回的 userInfo.setAll(...) 是 JS 对象字面量：
 * 含控制字符、无引号键名、尾逗号，必须修复后才能被标准 JSON 解析器解析。
 */
object NgaJsonFix {
    private val lenientJson = Json { ignoreUnknownKeys = true; isLenient = true }

    private fun hasFourHexDigits(input: String, start: Int): Boolean {
        if (start + 4 > input.length) return false
        for (i in 0 until 4) {
            val c = input[start + i]
            if (!((c in '0'..'9') || (c in 'a'..'f') || (c in 'A'..'F'))) return false
        }
        return true
    }

    /** 转义 JSON 字符串内未转义的控制字符与非法反斜杠转义。 */
    fun sanitizeJsonControlChars(input: String): String {
        val buffer = StringBuilder()
        var lastCopyIndex = 0
        var inString = false
        var escaped = false

        fun replaceCurrent(index: Int, replacement: String) {
            if (index > lastCopyIndex) buffer.append(input, lastCopyIndex, index)
            buffer.append(replacement)
            lastCopyIndex = index + 1
        }

        for (i in input.indices) {
            val code = input[i].code
            if (!inString) {
                if (code == 0x22) {
                    inString = true
                } else if ((code < 0x20 && code != 0x09 && code != 0x0A && code != 0x0D) || code == 0x7F) {
                    replaceCurrent(i, "")
                }
                continue
            }
            if (escaped) {
                escaped = false
                val valid = code == 0x22 || code == 0x5C || code == 0x2F ||
                    code == 0x62 || code == 0x66 || code == 0x6E || code == 0x72 ||
                    code == 0x74 || (code == 0x75 && hasFourHexDigits(input, i + 1))
                if (valid) continue
                when {
                    code == 0x08 -> replaceCurrent(i, "\\\\b")
                    code == 0x09 -> replaceCurrent(i, "\\\\t")
                    code == 0x0A -> replaceCurrent(i, "\\\\n")
                    code == 0x0C -> replaceCurrent(i, "\\\\f")
                    code == 0x0D -> replaceCurrent(i, "\\\\r")
                    code < 0x20 -> replaceCurrent(i, "\\\\u${code.toString(16).padStart(4, '0')}")
                    code == 0x7F -> replaceCurrent(i, "\\")
                    else -> replaceCurrent(i, "\\${input[i]}")
                }
                continue
            }
            when {
                code == 0x5C -> escaped = true
                code == 0x22 -> inString = false
                code == 0x08 -> replaceCurrent(i, "\\b")
                code == 0x09 -> replaceCurrent(i, "\\t")
                code == 0x0A -> replaceCurrent(i, "\\n")
                code == 0x0C -> replaceCurrent(i, "\\f")
                code == 0x0D -> replaceCurrent(i, "\\r")
                code < 0x20 -> replaceCurrent(i, "\\u${code.toString(16).padStart(4, '0')}")
                code == 0x7F -> replaceCurrent(i, "")
            }
        }
        if (buffer.isEmpty() && lastCopyIndex == 0) return input
        if (lastCopyIndex < input.length) buffer.append(input, lastCopyIndex, input.length)
        return buffer.toString()
    }

    /** 从 JS/HTML 噪声中提取最外层括号平衡的 JSON 对象 {...}。 */
    fun extractOuterJsonObject(input: String): String {
        val start = input.indexOf('{')
        if (start < 0) return input
        var depth = 0
        var inString = false
        var escaped = false
        for (i in start until input.length) {
            val code = input[i].code
            if (inString) {
                if (escaped) {
                    escaped = false
                } else if (code == 0x5C) {
                    escaped = true
                } else if (code == 0x22) {
                    inString = false
                }
                continue
            }
            if (code == 0x22) {
                inString = true
            } else if (code == 0x7B) {
                depth++
            } else if (code == 0x7D) {
                depth--
                if (depth == 0) return input.substring(start, i + 1)
            }
        }
        return input.substring(start)
    }

    /** 移除 JSON 字符串中 `}` / `]` 之前的 JS 风格尾逗号。 */
    fun stripTrailingJsonCommas(input: String): String {
        val out = StringBuilder()
        var inString = false
        var escaped = false
        var i = 0
        while (i < input.length) {
            val code = input[i].code
            if (inString) {
                out.append(input[i])
                if (escaped) {
                    escaped = false
                } else if (code == 0x5C) {
                    escaped = true
                } else if (code == 0x22) {
                    inString = false
                }
                i++
                continue
            }
            if (code == 0x22) {
                inString = true
                out.append(input[i])
                i++
                continue
            }
            if (code == 0x2C) {
                var next = i + 1
                while (next < input.length) {
                    val nc = input[next].code
                    if (nc == 0x20 || nc == 0x09 || nc == 0x0A || nc == 0x0D) next++ else break
                }
                if (next < input.length && (input[next].code == 0x7D || input[next].code == 0x5D)) {
                    i++
                    continue
                }
            }
            out.append(input[i])
            i++
        }
        return out.toString()
    }

    /** 为 JS 对象字面量中未加引号的键名补上双引号。 */
    fun fixUnquotedJsonKeys(input: String): String {
        val out = StringBuilder()
        val keyRegex = Regex("[a-zA-Z_][a-zA-Z0-9_]*")
        var inString = false
        var escaped = false
        var lastNonSpace = 0
        var i = 0
        while (i < input.length) {
            val code = input[i].code
            if (inString) {
                out.append(input[i])
                if (escaped) {
                    escaped = false
                } else if (code == 0x5C) {
                    escaped = true
                } else if (code == 0x22) {
                    inString = false
                    lastNonSpace = 0x22
                }
                i++
                continue
            }
            if (code == 0x22) {
                inString = true
                out.append(input[i])
                i++
                continue
            }
            if ((lastNonSpace == 0x7B || lastNonSpace == 0x2C) &&
                ((code in 0x41..0x5A) || (code in 0x61..0x7A) || code == 0x5F)
            ) {
                val match = keyRegex.find(input, i)
                if (match != null && match.range.first == i) {
                    var after = match.range.last + 1
                    while (after < input.length) {
                        val ac = input[after].code
                        if (ac == 0x20 || ac == 0x09 || ac == 0x0A || ac == 0x0D) after++ else break
                    }
                    if (after < input.length && input[after].code == 0x3A) {
                        out.append('"').append(match.value).append('"')
                        lastNonSpace = 0x22
                        i = match.range.last + 1
                        continue
                    }
                }
            }
            out.append(input[i])
            if (code != 0x20 && code != 0x09 && code != 0x0A && code != 0x0D) lastNonSpace = code
            i++
        }
        return out.toString()
    }

    /** 组合清洗 + 解析：与 Dart _parseUsersPayload 的处理链一致。 */
    fun parseCleanObject(raw: String): JsonObject? {
        val sanitized = fixUnquotedJsonKeys(stripTrailingJsonCommas(sanitizeJsonControlChars(raw)))
        return runCatching { lenientJson.parseToJsonElement(sanitized) as? JsonObject }.getOrNull()
    }
}
