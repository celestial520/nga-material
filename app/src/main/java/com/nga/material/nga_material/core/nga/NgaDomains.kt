package com.nga.material.nga_material.core.nga

import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

/**
 * NGA 图片/站点域名与地址规范化规则（1:1 对齐 v1.1.22 nga_domains.dart + content_parser.dart）。
 */
object NgaDomains {
    val ngaDomainSuffixes = listOf(
        "nga.cn",
        "nga.178.com",
        "ngabbs.com",
        "ngabbs.cn",
        "ngacn.cc",
    )

    const val NGA_IMAGE_ORIGIN = "https://img.nga.cn"
    const val NGA_IMAGE4_ORIGIN = "https://img4.nga.cn"
    const val NGA_ATTACHMENT_BASE = "$NGA_IMAGE_ORIGIN/attachments"
    const val NGA_BBS_ORIGIN = "https://bbs.nga.cn"

    private val legacyImageOrigin = Regex(
        """^(?:https?:)?//(img4?)\.(?:nga\.178\.com|ngacn\.cc)(?=[/?#:]|$)""",
        RegexOption.IGNORE_CASE,
    )

    fun isNgaHost(host: String?): Boolean {
        val normalized = host?.trim()?.lowercase(Locale.ROOT).orEmpty()
        if (normalized.isEmpty()) return false
        return ngaDomainSuffixes.any { suffix ->
            normalized == suffix || normalized.endsWith(".$suffix")
        }
    }

    /** 将 `//`、旧域名 `img.nga.178.com` / `img.ngacn.cc`、`http://` 与 `./mon_xxx` 规范化为可直接访问的 HTTPS 地址。 */
    fun normalizeImageUrl(raw: String, baseOrigin: String = NGA_BBS_ORIGIN): String {
        var v = raw.trim()
            .replace("&amp;", "&")
            .trim()
        if (v.isEmpty()) return ""

        v = legacyImageOrigin.replace(v) { m ->
            if (m.groupValues[1].equals("img4", ignoreCase = true)) {
                NGA_IMAGE4_ORIGIN
            } else {
                NGA_IMAGE_ORIGIN
            }
        }

        if (v.startsWith("//")) v = "https:$v"
        if (v.startsWith("http://", ignoreCase = true)) {
            v = "https://" + v.substring(7)
        }
        if (v.startsWith("https://", ignoreCase = true)) return v

        if (v.startsWith("./mon_")) return "$NGA_ATTACHMENT_BASE${v.substring(1)}"
        if (v.startsWith("mon_")) return "$NGA_ATTACHMENT_BASE/$v"
        if (v.startsWith("/attachments/")) return "$NGA_IMAGE_ORIGIN$v"
        if (v.startsWith("/")) return baseOrigin.trimEnd('/') + v
        val noDotSlash = if (v.startsWith("./")) v.substring(2) else v
        return "$NGA_ATTACHMENT_BASE/$noDotSlash"
    }

    /**
     * 解析 `[noimg]filename[/noimg]`：按帖子发表时间戳所在的东八区 (UTC+8) 年月/日拼接附件地址。
     * 对齐 v1.1.22 `_resolveNoimgUrl`。
     */
    fun resolveNoimgUrl(raw: String, postDateTimestamp: Long?): String {
        val v = raw.trim()
        if (v.isEmpty()) return ""
        if (v.startsWith("http://", ignoreCase = true)) return "https://" + v.substring(7)
        if (v.startsWith("https://", ignoreCase = true)) return v
        if (v.startsWith("//")) return "https:$v"
        if (v.startsWith("/")) return "$NGA_BBS_ORIGIN$v"
        if (v.startsWith("./mon_") || v.startsWith("mon_")) return normalizeImageUrl(v)
        val ts = postDateTimestamp ?: return normalizeImageUrl(v)
        val cal = Calendar.getInstance(TimeZone.getTimeZone("GMT+8"), Locale.ROOT).apply {
            timeInMillis = ts * 1000L
        }
        val y = String.format(Locale.ROOT, "%04d", cal.get(Calendar.YEAR))
        val m = String.format(Locale.ROOT, "%02d", cal.get(Calendar.MONTH) + 1)
        val d = String.format(Locale.ROOT, "%02d", cal.get(Calendar.DAY_OF_MONTH))
        return "$NGA_ATTACHMENT_BASE/mon_$y$m/$d/${v.removePrefix("./")}"
    }

    /** 解析 NGA `avatar` 多段串（如 `a|b|c` / `.a/...` / `http://...`），过滤无效占位符并规范化为 HTTPS。 */
    fun parseAvatarUrl(raw: String?): String? {
        if (raw.isNullOrBlank()) return null
        val candidates = raw.split('|').map { it.trim() }.filter { it.isNotEmpty() }
        val picked = candidates.firstOrNull { seg ->
            seg != "?" && seg != "0" && (seg.startsWith("http", ignoreCase = true) || seg.startsWith("//") || seg.contains('.'))
        } ?: return null
        if (picked.startsWith("http", ignoreCase = true) ||
            picked.startsWith("//") ||
            picked.startsWith("./mon_") ||
            picked.startsWith("mon_") ||
            picked.startsWith("/attachments/")
        ) {
            return normalizeImageUrl(picked)
        }
        return "https://img4.nga.cn/ngabbs/nga_classic/avatar/${picked.removePrefix("./")}"
    }
}
