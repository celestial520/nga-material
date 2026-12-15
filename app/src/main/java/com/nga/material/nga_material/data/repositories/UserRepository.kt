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

    companion object {
        /** 解包 NGA ucp 响应的顶层 data -> "0"；兼容 Dio 已剥离 data 的裸对象。 */
        fun unwrapDataObject(root: kotlinx.serialization.json.JsonObject): kotlinx.serialization.json.JsonObject {
            val data = root.obj("data") ?: root
            return data["0"]?.let { it as? kotlinx.serialization.json.JsonObject }
                ?: data.obj("0") ?: data
        }
    }

    suspend fun getUserInfo(uid: String): UserInfo {
        val raw = client.getText("nuke.php?__lib=ucp&__act=get&__output=8&uid=$uid", gbk = true)
        val root = parseJsonObject(raw) ?: return UserInfo(uid = uid.toIntOrNull() ?: 0)
        // Dio 拦截器（原版 Flutter）会剥离顶层 data；原生端需手动解包 data -> 0。
        val obj = unwrapDataObject(root)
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

    /** 从云端拉取黑名单（__lib=ucp&__act=get_block_word，GBK 编码）。 */
    suspend fun getBlockInfo(): com.nga.material.nga_material.data.BlockInfoData {
        val acc = client.currentAccount() ?: return com.nga.material.nga_material.data.BlockInfoData()
        val raw = runCatching {
            client.postForm(
                "nuke.php",
                mapOf(
                    "__lib" to "ucp",
                    "__act" to "get_block_word",
                    "__output" to "8",
                    "uid" to acc.uid,
                ),
                charset = client.gbk,
                decodeCharset = client.gbk,
            )
        }.getOrDefault("")
        val root = parseJsonObject(raw) ?: return com.nga.material.nga_material.data.BlockInfoData()
        val data = root.obj("data") ?: root
        val text = data.strOrNull("0") ?: root.strOrNull("0") ?: return com.nga.material.nga_material.data.BlockInfoData()
        return com.nga.material.nga_material.data.BlockInfoData.parse(text)
    }

    /** 同步黑名单到云端（__lib=ucp&__act=set_block_word，GBK 编码）。 */
    suspend fun setBlockInfo(info: com.nga.material.nga_material.data.BlockInfoData): String {
        val encoded = java.net.URLEncoder.encode(info.toData(), client.gbk.name())
        val raw = runCatching {
            client.postRawForm(
                "nuke.php",
                "__lib=ucp&__act=set_block_word&__output=3&data=$encoded",
                charset = client.gbk,
                decodeCharset = client.gbk,
            )
        }.getOrDefault("")
        val root = parseJsonObject(raw)
        if (root != null) {
            val data = root.obj("data") ?: root
            return data.strOrNull("0") ?: root.strOrNull("0") ?: ""
        }
        return raw.trim().take(120)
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
        val root = parseJsonObject(raw)
        if (root != null) {
            // Dio 拦截器剥离顶层 data；原生端手动解包。
            val data = root.obj("data") ?: root
            val msg = data.strOrNull("0") ?: root.strOrNull("0")
            if (!msg.isNullOrEmpty()) return msg
            val err = data.strOrNull("error") ?: root.strOrNull("error")
            if (!err.isNullOrEmpty()) return err
        }
        return raw.trim().take(120)
    }
}
