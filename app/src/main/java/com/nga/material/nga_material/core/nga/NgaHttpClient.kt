package com.nga.material.nga_material.core.nga

import com.nga.material.nga_material.core.AppLogger
import com.nga.material.nga_material.data.Account
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.net.URLEncoder
import java.nio.charset.Charset
import java.util.concurrent.TimeUnit

/**
 * NGA 网络客户端：
 * - 自动附加登录 Cookie（仅 NGA 域名）
 * - 支持 GBK / UTF-8 解码与 GBK 表单编码
 * - App 签名接口统一走 UTF-8
 */
class NgaHttpClient(
    private val baseUrlProvider: () -> String,
    private val accountProvider: () -> Account?,
    private val userAgentProvider: () -> String,
) {
    /** 中文字符集：优先 GB18030（兼容生僻字），失败回退 GBK，再回退 UTF-8。 */
    val gbk: Charset = runCatching { Charset.forName("GB18030") }
        .recoverCatching { Charset.forName("GBK") }
        .getOrDefault(Charsets.UTF_8)

    /**
     * 统一响应体解码：
     * - Content-Type 明确声明 GBK/GB2312/GB18030 时直接用中文字符集；
     * - 否则 preferGbk=true 时直接用中文字符集；
     * - 否则先按 UTF-8 解码，出现 U+FFFD 替换符时自动回退中文字符集。
     */
    private fun decodeBytes(bytes: ByteArray, contentType: String?, preferGbk: Boolean): String {
        val ct = contentType?.lowercase().orEmpty()
        val declaredGbk = ct.contains("gbk") || ct.contains("gb2312") || ct.contains("gb18030")
        if (declaredGbk || preferGbk) return String(bytes, gbk)
        val utf8 = String(bytes, Charsets.UTF_8)
        if (utf8.indexOf('\uFFFD') >= 0) return String(bytes, gbk)
        return utf8
    }

    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .writeTimeout(30, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()

    fun resolveUrl(path: String): String {
        if (path.startsWith("http://") || path.startsWith("https://")) return path
        return baseUrlProvider().trimEnd('/') + "/" + path.trimStart('/')
    }

    fun currentAccount(): Account? = accountProvider()

    /** 统一执行请求：网络异常与非 2xx 响应写入诊断日志。 */
    private fun executeLogged(request: Request, url: String): okhttp3.Response? = try {
        val resp = client.newCall(request).execute()
        if (!resp.isSuccessful) {
            AppLogger.error("HTTP", "HTTP ${resp.code} · $url")
        }
        resp
    } catch (e: Exception) {
        AppLogger.error("HTTP", "请求异常 · $url", e)
        null
    }

    private fun isNgaHost(url: String): Boolean {
        val host = url.toHttpUrlOrNull()?.host?.lowercase() ?: return false
        val suffixes = listOf("nga.cn", "nga.178.com", "ngabbs.com", "ngabbs.cn", "ngacn.cc")
        return suffixes.any { host == it || host.endsWith(".$it") }
    }

    private fun cookieHeader(): String? {
        val acc = accountProvider() ?: return null
        if (acc.uid.isEmpty() || acc.cid.isEmpty()) return null
        return "ngaPassportUid=${acc.uid}; ngaPassportCid=${acc.cid}"
    }

    fun encodeForm(form: Map<String, String>, charset: Charset = Charsets.UTF_8): String =
        form.entries.joinToString("&") { (k, v) ->
            "${URLEncoder.encode(k, charset.name())}=${URLEncoder.encode(v, charset.name())}"
        }

    suspend fun getText(
        path: String,
        headers: Map<String, String> = emptyMap(),
        gbk: Boolean = false,
        withCookie: Boolean = true,
        uaOverride: String? = null,
    ): String = withContext(Dispatchers.IO) {
        val url = resolveUrl(path)
        val builder = Request.Builder().url(url).get()
        builder.header("User-Agent", uaOverride ?: userAgentProvider())
        headers.forEach { (k, v) -> builder.header(k, v) }
        if (withCookie && isNgaHost(url)) {
            cookieHeader()?.let { builder.header("Cookie", it) }
        }
        executeLogged(builder.build(), url)?.use { resp ->
            val bytes = resp.body?.bytes() ?: ByteArray(0)
            decodeBytes(bytes, resp.header("Content-Type"), preferGbk = gbk)
        } ?: ""
    }

    suspend fun getBytes(
        path: String,
        headers: Map<String, String> = emptyMap(),
        withCookie: Boolean = true,
        uaOverride: String? = null,
    ): ByteArray = withContext(Dispatchers.IO) {
        val url = resolveUrl(path)
        val builder = Request.Builder().url(url).get()
        builder.header("User-Agent", uaOverride ?: userAgentProvider())
        headers.forEach { (k, v) -> builder.header(k, v) }
        if (withCookie && isNgaHost(url)) {
            cookieHeader()?.let { builder.header("Cookie", it) }
        }
        executeLogged(builder.build(), url)?.use { resp -> resp.body?.bytes() ?: ByteArray(0) }
            ?: ByteArray(0)
    }

    suspend fun postForm(
        path: String,
        form: Map<String, String>,
        charset: Charset = Charsets.UTF_8,
        headers: Map<String, String> = emptyMap(),
        withCookie: Boolean = true,
        decodeCharset: Charset = charset,
    ): String = withContext(Dispatchers.IO) {
        val url = resolveUrl(path)
        val bodyText = encodeForm(form, charset)
        val mediaType = ("application/x-www-form-urlencoded; charset=" + charset.name()).toMediaType()
        val builder = Request.Builder().url(url).post(bodyText.toRequestBody(mediaType))
        builder.header("User-Agent", userAgentProvider())
        headers.forEach { (k, v) -> builder.header(k, v) }
        if (withCookie && isNgaHost(url)) {
            cookieHeader()?.let { builder.header("Cookie", it) }
        }
        executeLogged(builder.build(), url)?.use { resp ->
            val bytes = resp.body?.bytes() ?: ByteArray(0)
            decodeBytes(
                bytes,
                resp.header("Content-Type"),
                preferGbk = decodeCharset == this@NgaHttpClient.gbk,
            )
        } ?: ""
    }

    suspend fun postRawForm(
        path: String,
        bodyText: String,
        charset: Charset = Charsets.UTF_8,
        headers: Map<String, String> = emptyMap(),
        withCookie: Boolean = true,
        decodeCharset: Charset = charset,
    ): String = withContext(Dispatchers.IO) {
        val url = resolveUrl(path)
        val mediaType = ("application/x-www-form-urlencoded; charset=" + charset.name()).toMediaType()
        val builder = Request.Builder().url(url).post(bodyText.toRequestBody(mediaType))
        builder.header("User-Agent", userAgentProvider())
        headers.forEach { (k, v) -> builder.header(k, v) }
        if (withCookie && isNgaHost(url)) {
            cookieHeader()?.let { builder.header("Cookie", it) }
        }
        executeLogged(builder.build(), url)?.use { resp ->
            val bytes = resp.body?.bytes() ?: ByteArray(0)
            decodeBytes(
                bytes,
                resp.header("Content-Type"),
                preferGbk = decodeCharset == this@NgaHttpClient.gbk,
            )
        } ?: ""
    }

    /** 官方 App 签名接口 POST：UTF-8 表单 + 官方头。 */
    suspend fun postSigned(path: String, fields: Map<String, String>): String = withContext(Dispatchers.IO) {
        val url = resolveUrl(path)
        val bodyText = encodeForm(fields, Charsets.UTF_8)
        val mediaType = "application/x-www-form-urlencoded;charset=UTF-8".toMediaType()
        val builder = Request.Builder().url(url).post(bodyText.toRequestBody(mediaType))
        NgaAppSigner.buildSignedHeaders().forEach { (k, v) -> builder.header(k, v) }
        if (isNgaHost(url)) {
            cookieHeader()?.let { builder.header("Cookie", it) }
        }
        executeLogged(builder.build(), url)?.use { resp ->
            val bytes = resp.body?.bytes() ?: ByteArray(0)
            decodeBytes(bytes, resp.header("Content-Type"), preferGbk = false)
        } ?: ""
    }

    suspend fun uploadMultipart(
        path: String,
        fields: Map<String, String>,
        fileField: String,
        fileBytes: ByteArray,
        fileName: String,
    ): String = withContext(Dispatchers.IO) {
        val url = resolveUrl(path)
        val mb = MultipartBody.Builder().setType(MultipartBody.FORM)
        fields.forEach { (k, v) -> mb.addFormDataPart(k, v) }
        mb.addFormDataPart(
            fileField,
            fileName,
            fileBytes.toRequestBody("application/octet-stream".toMediaType()),
        )
        val builder = Request.Builder().url(url).post(mb.build())
        builder.header("User-Agent", userAgentProvider())
        if (isNgaHost(url)) {
            cookieHeader()?.let { builder.header("Cookie", it) }
        }
        executeLogged(builder.build(), url)?.use { resp ->
            String(resp.body?.bytes() ?: ByteArray(0), Charsets.UTF_8)
        } ?: ""
    }

    companion object {
        /** 图片/附件请求使用的官方 UA（供 Coil 等外部加载器复用，绕过防盗链）。 */
        const val USER_AGENT = NgaAppSigner.DEFAULT_USER_AGENT
        const val IMAGE_REFERER = "https://bbs.nga.cn/"
    }
}
