package com.nga.material.nga_material.core

enum class DownloadMirror(val id: String, val label: String, val prefix: String) {
    DIRECT("direct", "GitHub 官方直连", ""),
    GHFAST("ghFast", "镜像加速 1 (ghfast.top)", "https://ghfast.top/"),
    GHIPROXY("ghProxy", "镜像加速 2 (gh-proxy.com)", "https://gh-proxy.com/");

    fun resolveUrl(rawUrl: String): String {
        if (prefix.isEmpty() || !rawUrl.startsWith("https://github.com/")) return rawUrl
        return prefix + rawUrl
    }

    companion object {
        fun fromName(name: String?): DownloadMirror {
            if (name.isNullOrBlank()) return GHFAST
            return values().firstOrNull {
                it.name.equals(name, ignoreCase = true) || it.id.equals(name, ignoreCase = true)
            } ?: GHFAST
        }
    }
}

data class BaseUrlPreset(val key: String, val name: String, val url: String)

data class UserAgentPreset(val key: String, val name: String, val userAgent: String)

object NgaPresets {
    val baseUrls = listOf(
        BaseUrlPreset("bbs", "bbs.nga.cn（主站）", "https://bbs.nga.cn/"),
        BaseUrlPreset("ngabbs", "ngabbs.com（备用）", "https://ngabbs.com/"),
        BaseUrlPreset("nga178", "nga.178.com（备用）", "https://nga.178.com/"),
    )

    val userAgents = listOf(
        UserAgentPreset("android", "NGA Android 客户端", "Nga_Official/90306(Android14)"),
        UserAgentPreset("ios", "NGA iOS 客户端", "NGA_skull/7.3.1(iPhone17,1;iOS 18.0)"),
        UserAgentPreset("wp", "Windows Phone 客户端", "NGA_WP_JW/(;WINDOWS)"),
        UserAgentPreset(
            "desktop",
            "桌面浏览器",
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
        ),
    )

    fun baseUrl(key: String): String = baseUrls.firstOrNull { it.key == key }?.url ?: baseUrls.first().url
    fun userAgent(key: String): String = userAgents.firstOrNull { it.key == key }?.userAgent ?: userAgents.first().userAgent
    const val LOGIN_URL_PATH = "nuke.php?__lib=login&__act=account&login"

    const val DESKTOP_UA =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    const val WINDOWS_PHONE_UA = "NGA_WP_JW/(;WINDOWS)"
}
