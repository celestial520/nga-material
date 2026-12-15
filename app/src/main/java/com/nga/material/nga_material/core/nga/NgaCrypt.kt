package com.nga.material.nga_material.core.nga

/**
 * NGA `[crypt]...[/crypt]` RC4 加解密，1:1 对齐 v1.1.22 nga_crypt.dart 与网页端 `ubbcode.crypt`。
 */
object NgaCrypt {
    private val cipherRegex = Regex("""^[*@\-_+./~!#^()=`\];,?:{}|A-Za-z0-9%]*$""")
    private val wideCharRegex = Regex("""[~!#^()=`\];,?:{}|]{4}""")
    private val escapedWideRegex = Regex("""%u([0-9A-Fa-f]{4})""")
    private val hexRegex = Regex("""^[0-9A-Fa-f]+$""")

    private val hexToSymbol = mapOf(
        '0' to '~', '1' to '!', '2' to '#', '3' to '|', '4' to '^', '5' to '(',
        '6' to ')', '7' to '=', '8' to '`', '9' to ']', 'A' to ';', 'B' to ',',
        'C' to '?', 'D' to ':', 'E' to '{', 'F' to '}',
    )
    private val symbolToHex = hexToSymbol.entries.associate { (k, v) -> v to k }

    fun isValidCipher(cipher: String): Boolean =
        cipher.isNotEmpty() && cipherRegex.matches(cipher)

    fun decrypt(password: String, cipher: String): String? {
        if (password.isEmpty() || !isValidCipher(cipher)) return null
        val escaped = wideCharRegex.replace(cipher) { m ->
            val mapped = m.value.map { c -> symbolToHex[c] ?: c }.joinToString("")
            "%u$mapped"
        }
        return rc4(password, unescape(escaped))
    }

    fun encrypt(password: String, plain: String): String =
        escapedWideRegex.replace(escape(rc4(password, plain))) { m ->
            m.groupValues[1].uppercase().map { c -> hexToSymbol[c] ?: c }.joinToString("")
        }

    private fun rc4(key: String, text: String): String {
        val s = IntArray(256) { it }
        var j = 0
        for (i in 0 until 256) {
            j = (j + s[i] + key[i % key.length].code) % 256
            val x = s[i]
            s[i] = s[j]
            s[j] = x
        }
        val out = CharArray(text.length)
        var i = 0
        j = 0
        for (y in text.indices) {
            i = (i + 1) % 256
            j = (j + s[i]) % 256
            val x = s[i]
            s[i] = s[j]
            s[j] = x
            out[y] = (text[y].code xor s[(s[i] + s[j]) % 256]).toChar()
        }
        return String(out)
    }

    private fun escape(text: String): String {
        val sb = StringBuilder()
        for (ch in text) {
            val unit = ch.code
            when {
                isEscapeSafe(unit) -> sb.append(ch)
                unit < 256 -> sb.append('%').append(unit.toString(16).uppercase().padStart(2, '0'))
                else -> sb.append("%u").append(unit.toString(16).uppercase().padStart(4, '0'))
            }
        }
        return sb.toString()
    }

    private fun isEscapeSafe(unit: Int): Boolean =
        (unit in 0x30..0x39) ||
            (unit in 0x41..0x5A) ||
            (unit in 0x61..0x7A) ||
            unit == '@'.code || unit == '*'.code || unit == '_'.code ||
            unit == '+'.code || unit == '-'.code || unit == '.'.code || unit == '/'.code

    private fun unescape(text: String): String {
        val out = StringBuilder()
        var i = 0
        while (i < text.length) {
            val ch = text[i]
            if (ch == '%') {
                if (i + 6 <= text.length && text[i + 1] == 'u' &&
                    hexRegex.matches(text.substring(i + 2, i + 6))
                ) {
                    out.append(text.substring(i + 2, i + 6).toInt(16).toChar())
                    i += 6
                    continue
                }
                if (i + 3 <= text.length &&
                    hexRegex.matches(text.substring(i + 1, i + 3))
                ) {
                    out.append(text.substring(i + 1, i + 3).toInt(16).toChar())
                    i += 3
                    continue
                }
            }
            out.append(ch)
            i++
        }
        return out.toString()
    }
}
