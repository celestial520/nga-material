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

    suspend fun getUserInfo(uid: String): UserInfo =
        parseUserInfoRaw(
            client.getText("nuke.php?__lib=ucp&__act=get&__output=8&uid=$uid", gbk = true),
            fallbackUid = uid.toIntOrNull() ?: 0,
        )

    suspend fun getUserInfoByName(username: String): UserInfo {
        val encoded = runCatching { java.net.URLEncoder.encode(username, client.gbk.name()) }.getOrDefault(username)
        val raw = client.getText("nuke.php?__lib=ucp&__act=get&__output=8&username=$encoded", gbk = true)
        return parseUserInfoRaw(raw, fallbackUid = 0)
    }

    private fun parseUserInfoRaw(raw: String, fallbackUid: Int): UserInfo {
        val root = parseJsonObject(raw) ?: return UserInfo(uid = fallbackUid)
        // Dio 拦截器（原版 Flutter）会剥离顶层 data；原生端需手动解包 data -> 0。
        val obj = unwrapDataObject(root)
        val uid = obj.intOrNull("uid") ?: fallbackUid
        val avatar = parseAvatar(obj["avatar"])
        val reps = ArrayList<com.nga.material.nga_material.data.ForumReputation>()
        val repEl = obj["reputation"]
        if (repEl is kotlinx.serialization.json.JsonObject) {
            for ((k, v) in repEl) {
                val rObj = v as? kotlinx.serialization.json.JsonObject ?: continue
                reps.add(
                    com.nga.material.nga_material.data.ForumReputation(
                        id = k.toIntOrNull(),
                        name = unescapeHtml(rObj.str("0")),
                        value = rObj.intOrNull("1") ?: 0,
                        description = unescapeHtml(rObj.str("2")),
                    ),
                )
            }
        }
        return UserInfo(
            uid = uid,
            username = NameUtils.formatDisplayName(
                unescapeHtml(obj.str("username").ifEmpty { if (uid > 0) "UID $uid" else "" })
            ),
            signature = obj.str("signature").ifEmpty { obj.str("sign") },
            postCount = obj.intOrNull("postnum") ?: obj.intOrNull("posts") ?: 0,
            regDate = obj.str("regdate"),
            avatarUrl = avatar,
            group = unescapeHtml(obj.str("group")),
            fame = obj.intOrNull("fame"),
            money = obj.intOrNull("money"),
            reputation = reps,
        )
    }

    private fun parseAvatar(element: kotlinx.serialization.json.JsonElement?): String? {
        return when (element) {
            null -> null
            is JsonPrimitive -> com.nga.material.nga_material.core.nga.NgaDomains.parseAvatarUrl(element.content)
            is JsonArray -> element.mapNotNull { (it as? JsonPrimitive)?.content }
                .asSequence()
                .mapNotNull { com.nga.material.nga_material.core.nga.NgaDomains.parseAvatarUrl(it) }
                .firstOrNull()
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
