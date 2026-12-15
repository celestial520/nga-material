package com.nga.material.nga_material.core.nga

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
    val gbk: Charset = runCatching { Charset.forName("GBK") }.getOrDefault(Charsets.UTF_8)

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
        client.newCall(builder.build()).execute().use { resp ->
            val bytes = resp.body?.bytes() ?: ByteArray(0)
            String(bytes, if (gbk) this@NgaHttpClient.gbk else Charsets.UTF_8)
        }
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
        client.newCall(builder.build()).execute().use { resp -> resp.body?.bytes() ?: ByteArray(0) }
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
        client.newCall(builder.build()).execute().use { resp ->
            val bytes = resp.body?.bytes() ?: ByteArray(0)
            String(bytes, decodeCharset)
        }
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
        client.newCall(builder.build()).execute().use { resp ->
            val bytes = resp.body?.bytes() ?: ByteArray(0)
            String(bytes, decodeCharset)
        }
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
        client.newCall(builder.build()).execute().use { resp ->
            val bytes = resp.body?.bytes() ?: ByteArray(0)
            String(bytes, Charsets.UTF_8)
        }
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
        client.newCall(builder.build()).execute().use { resp ->
            String(resp.body?.bytes() ?: ByteArray(0), Charsets.UTF_8)
        }
    }
}
