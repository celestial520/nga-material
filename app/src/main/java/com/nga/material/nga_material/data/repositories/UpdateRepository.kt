package com.nga.material.nga_material.data.repositories

import android.content.Context
import com.nga.material.nga_material.core.DownloadMirror
import com.nga.material.nga_material.data.AppReleaseInfo
import com.nga.material.nga_material.data.arr
import com.nga.material.nga_material.data.longOrNull
import com.nga.material.nga_material.data.parseJsonObject
import com.nga.material.nga_material.data.str
import com.nga.material.nga_material.data.strOrNull
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.util.concurrent.TimeUnit

class UpdateRepository(private val context: Context) {
    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .build()

    private val downloadClient = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .build()

    suspend fun checkLatest(): AppReleaseInfo = withContext(Dispatchers.IO) {
        val request = Request.Builder()
            .url(LATEST_RELEASE_API)
            .header("Accept", "application/vnd.github+json")
            .header("User-Agent", "nga-material-android")
            .build()
        client.newCall(request).execute().use { resp ->
            val body = resp.body?.string() ?: ""
            if (!resp.isSuccessful) throw IllegalStateException("检查更新失败（HTTP ${resp.code}）")
            val json = parseJsonObject(body) ?: throw IllegalStateException("更新信息解析失败")
            val assets = json.arr("assets")?.mapNotNull { it as? kotlinx.serialization.json.JsonObject } ?: emptyList()
            val apkAssets = assets.filter { it.str("name").endsWith(".apk", ignoreCase = true) }
            val apkAsset = apkAssets.firstOrNull { it.str("name").contains("release", ignoreCase = true) }
                ?: apkAssets.firstOrNull()
            AppReleaseInfo(
                tagName = json.str("tag_name"),
                name = json.str("name").ifEmpty { json.str("tag_name") },
                body = json.str("body"),
                htmlUrl = json.str("html_url"),
                apkDownloadUrl = apkAsset?.strOrNull("browser_download_url"),
                apkSize = apkAsset?.longOrNull("size"),
                publishedAt = json.strOrNull("published_at"),
            )
        }
    }

    suspend fun downloadApk(
        release: AppReleaseInfo,
        mirror: DownloadMirror,
        onProgress: (downloaded: Long, total: Long, speedBps: Long) -> Unit,
        isCancelled: () -> Boolean,
    ): File? = withContext(Dispatchers.IO) {
        val rawUrl = release.apkDownloadUrl ?: return@withContext null
        val url = mirror.resolveUrl(rawUrl)
        val dir = File(context.cacheDir, "update").apply { mkdirs() }
        val dest = File(dir, "nga-material-latest.apk")
        val tmp = File(dir, "nga-material-latest.apk.part")
        if (tmp.exists()) tmp.delete()
        val request = Request.Builder().url(url).header("User-Agent", "nga-material-android").build()
        try {
            downloadClient.newCall(request).execute().use { resp ->
                if (!resp.isSuccessful) throw IllegalStateException("下载失败（HTTP ${resp.code}）")
                val body = resp.body ?: throw IllegalStateException("响应为空")
                val rawTotal = body.contentLength()
                val total = if (rawTotal > 0L) rawTotal else (release.apkSize ?: -1L)
                var downloaded = 0L
                var lastReportMs = System.currentTimeMillis()
                var lastReportBytes = 0L
                body.byteStream().use { input ->
                    tmp.outputStream().use { output ->
                        val buffer = ByteArray(16 * 1024)
                        while (true) {
                            if (isCancelled()) {
                                tmp.delete()
                                return@withContext null
                            }
                            val n = input.read(buffer)
                            if (n <= 0) break
                            output.write(buffer, 0, n)
                            downloaded += n
                            // 约每 300ms 上报一次速度，避免主线程过度重组。
                            val now = System.currentTimeMillis()
                            if (now - lastReportMs >= 300L) {
                                val speed = (downloaded - lastReportBytes) * 1000L / (now - lastReportMs).coerceAtLeast(1L)
                                onProgress(downloaded, total, speed)
                                lastReportMs = now
                                lastReportBytes = downloaded
                            }
                        }
                    }
                }
                if (dest.exists()) dest.delete()
                if (!tmp.renameTo(dest)) {
                    tmp.copyTo(dest, overwrite = true)
                    tmp.delete()
                }
                onProgress(downloaded.coerceAtLeast(total), total, 0L)
                dest
            }
        } catch (e: Exception) {
            tmp.delete()
            throw e
        }
    }

    companion object {
        const val REPO_OWNER = "celestial520"
        const val REPO_NAME = "nga-material"
        const val LATEST_RELEASE_API =
            "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/releases/latest"

        fun normalizeTag(raw: String): String {
            var v = raw.trim()
            if (v.startsWith("v") || v.startsWith("V")) v = v.substring(1)
            val plus = v.indexOf('+')
            if (plus >= 0) v = v.substring(0, plus)
            return v
        }

        fun isNewerVersion(remoteTag: String, currentVersion: String): Boolean {
            val remote = parseParts(normalizeTag(remoteTag))
            val local = parseParts(normalizeTag(currentVersion))
            val maxLen = maxOf(remote.size, local.size)
            for (i in 0 until maxLen) {
                val r = remote.getOrElse(i) { 0 }
                val l = local.getOrElse(i) { 0 }
                if (r > l) return true
                if (r < l) return false
            }
            return false
        }

        private fun parseParts(version: String): List<Int> =
            version.split('.').map { it.filter { ch -> ch.isDigit() }.toIntOrNull() ?: 0 }
    }
}
