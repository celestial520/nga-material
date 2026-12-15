package com.nga.material.nga_material.data.repositories

import com.nga.material.nga_material.core.nga.NameUtils
import com.nga.material.nga_material.core.nga.NgaHttpClient
import com.nga.material.nga_material.core.nga.NgaHtmlTopicParser.unescapeHtml
import com.nga.material.nga_material.data.UserInfo
import com.nga.material.nga_material.data.intOrNull
import com.nga.material.nga_material.data.obj
import com.nga.material.nga_material.data.parseJsonObject
import com.nga.material.nga_material.data.str
import com.nga.material.nga_material.data.strOrNull
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive

class UserRepository(private val client: NgaHttpClient) {

    suspend fun getUserInfo(uid: String): UserInfo {
        val raw = client.getText("nuke.php?__lib=ucp&__act=get&__output=8&uid=$uid", gbk = true)
        val root = parseJsonObject(raw) ?: return UserInfo(uid = uid.toIntOrNull() ?: 0)
        val obj = root["0"]?.let { it as? kotlinx.serialization.json.JsonObject } ?: root
        val avatar = parseAvatar(obj["avatar"])
        return UserInfo(
            uid = uid.toIntOrNull() ?: obj.intOrNull("uid") ?: 0,
            username = NameUtils.formatDisplayName(
                unescapeHtml(obj.str("username").ifEmpty { "UID $uid" })
            ),
            signature = obj.str("signature").ifEmpty { obj.str("sign") },
            postCount = obj.intOrNull("postnum") ?: 0,
            regDate = obj.str("regdate"),
            avatarUrl = avatar,
        )
    }

    private fun parseAvatar(element: kotlinx.serialization.json.JsonElement?): String? {
        fun normalize(value: String): String? {
            // NGA 多头像格式为 "a|b|c"，取首个非空段
            val first = value.split('|').map { it.trim() }.firstOrNull { it.isNotEmpty() } ?: return null
            return if (first.startsWith("http")) first
            else "https://img4.nga.cn/ngabbs/nga_classic/avatar/$first"
        }
        return when (element) {
            null -> null
            is JsonPrimitive -> normalize(element.content)
            is JsonArray -> element.mapNotNull { (it as? JsonPrimitive)?.content }
                .asSequence().mapNotNull { normalize(it) }.firstOrNull()
            else -> null
        }
    }

    suspend fun getBlockInfo(): String {
        val raw = runCatching {
            client.postForm(
                "nuke.php",
                mapOf("__lib" to "ucp", "__act" to "get_block_word", "__output" to "8"),
                charset = client.gbk,
                decodeCharset = client.gbk,
            )
        }.getOrDefault("")
        return raw
    }

    suspend fun checkIn(): String {
        val raw = runCatching {
            client.postForm(
                "nuke.php",
                mapOf("__lib" to "check_in", "__act" to "check_in", "__output" to "8"),
                charset = client.gbk,
                decodeCharset = client.gbk,
            )
        }.getOrDefault("")
        val map = parseJsonObject(raw)
        if (map != null) {
            val msg = map.strOrNull("0")
            if (!msg.isNullOrEmpty()) return msg
            val err = map.strOrNull("error")
            if (!err.isNullOrEmpty()) return err
        }
        return raw.trim().take(120)
    }
}
