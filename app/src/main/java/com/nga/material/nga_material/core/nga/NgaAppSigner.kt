package com.nga.material.nga_material.core.nga

import java.security.MessageDigest

/**
 * NGA 官方 Android App 签名工具。
 * 仅依赖标准库 MessageDigest，便于 JVM 单测直接验证。
 */
object NgaAppSigner {
    const val APP_ID = "1010"
    const val SECRET = "392e916a6d1d8b7523e2701470000c30bc2165a1"
    const val APP_API_BASE_URL = "https://ngabbs.com"

    const val DEFAULT_USER_AGENT =
        "Mozilla/5.0 (Linux; Android 10; NOH-AN00 Build/HUAWEINOH-AN00; wv) " +
            "AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 " +
            "Chrome/83.0.4103.106 Mobile Safari/537.36 Nga_Official/7.17.17"

    fun md5Hex(data: String): String {
        val digest = MessageDigest.getInstance("MD5").digest(data.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { byte ->
            val value = byte.toInt() and 0xFF
            value.toString(16).padStart(2, '0')
        }
    }

    fun makeSign(
        appId: String = APP_ID,
        accessUid: String = "",
        accessToken: String = "",
        signParams: String = "",
        ts: String? = null,
        secret: String = SECRET,
    ): String {
        val timestamp = resolveTimestamp(ts)
        return md5Hex("$appId$accessUid$accessToken$signParams$timestamp$secret")
    }

    fun makeClientChecksum(uid: String, ts: String? = null): String {
        val salt1 = "161c8c015f912abf4434c3263279c296"
        val salt2 = "12d6af9da0f1fe4e3c87f76ce0aec149"
        val timestamp = resolveTimestamp(ts)
        val md51 = md5Hex(salt1 + timestamp)
        val md52 = md5Hex(md51 + salt2)
        return md5Hex(uid + md52 + timestamp) + timestamp
    }

    fun buildSignedFields(
        params: Map<String, String>,
        accessUid: String = "",
        accessToken: String = "",
        signParams: String = "",
        output: String = "17",
        inchst: String = "utf-8",
        ts: String? = null,
    ): Map<String, String> {
        val timestamp = resolveTimestamp(ts)
        val fields = LinkedHashMap<String, String>()
        fields["__output"] = output
        fields["__inchst"] = inchst
        fields["app_id"] = APP_ID
        fields["access_uid"] = accessUid
        fields["access_token"] = accessToken
        fields["t"] = timestamp
        fields["sign"] = makeSign(
            accessUid = accessUid,
            accessToken = accessToken,
            signParams = signParams,
            ts = timestamp,
        )
        fields.putAll(params)
        return fields
    }

    fun buildSignedHeaders(): Map<String, String> = linkedMapOf(
        "User-Agent" to DEFAULT_USER_AGENT,
        "X-Requested-With" to "gov.pianzong.androidnga",
        "X-USER-AGENT" to "Nga_Official/7.17.17(HUAWEI NOH-AN00;Android 10)",
        "X-NGA-CHANNEL" to "official",
        "X-NGA-VERSION-NAME" to "7.17.17",
        "X-NGA-VERSION-CODE" to "71717",
        "Referer" to "https://ngabbs.com/",
    )

    fun resolveTimestamp(ts: String?): String {
        if (!ts.isNullOrEmpty()) return ts
        return (System.currentTimeMillis() / 1000L).toString()
    }
}
