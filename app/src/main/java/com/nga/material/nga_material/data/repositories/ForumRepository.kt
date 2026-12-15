package com.nga.material.nga_material.data.repositories

import com.nga.material.nga_material.core.nga.NgaHttpClient
import com.nga.material.nga_material.core.nga.NgaHtmlTopicParser.unescapeHtml
import com.nga.material.nga_material.data.AppStorage
import com.nga.material.nga_material.data.Forum
import com.nga.material.nga_material.data.ForumCategory
import com.nga.material.nga_material.data.arr
import com.nga.material.nga_material.data.asObjList
import com.nga.material.nga_material.data.intOrNull
import com.nga.material.nga_material.data.obj
import com.nga.material.nga_material.data.parseJsonObject
import com.nga.material.nga_material.data.str
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

class ForumRepository(
    private val client: NgaHttpClient,
    private val storage: AppStorage,
) {
    @Volatile
    private var cachedCategories: List<ForumCategory> = emptyList()

    suspend fun fetchCategories(): List<ForumCategory> {
        val raw = client.postForm(
            "app_api.php?__lib=home&__act=category&__inchst=UTF8&__output=8",
            emptyMap(),
            decodeCharset = client.gbk,
        )
        val parsed = parseCategories(raw)
        if (parsed.isNotEmpty()) cachedCategories = parsed
        return if (parsed.isNotEmpty()) parsed else cachedCategories
    }

    fun cachedCategoryList(): List<ForumCategory> = cachedCategories

    fun allForums(): List<Forum> = cachedCategories.flatMap { it.forums }

    private fun parseCategories(raw: String): List<ForumCategory> {
        val root = parseJsonObject(raw) ?: return emptyList()
        val rootData = root.obj("data") ?: root
        val categories = ArrayList<ForumCategory>()
        for (categoryObj in rootData.values.filterIsInstance<JsonObject>().ifEmpty { root.values.filterIsInstance<JsonObject>() }) {
            val id = categoryObj.str("_id", categoryObj.str("id"))
            val name = unescapeHtml(categoryObj.str("name"))
            if (id.isEmpty() || name.isEmpty()) continue
            val forums = ArrayList<Forum>()
            val groups = categoryObj.arr("groups")?.asObjList()
                ?: categoryObj.obj("groups")?.values?.filterIsInstance<JsonObject>()
                ?: emptyList()
            for (group in groups) {
                val groupForums = group.arr("forums")?.asObjList()
                    ?: group.obj("forums")?.values?.filterIsInstance<JsonObject>()
                    ?: emptyList()
                for (f in groupForums) {
                    val stid = f.intOrNull("stid")?.takeIf { it != 0 }
                    val fid = stid ?: f.intOrNull("fid") ?: continue
                    val forumName = unescapeHtml(f.str("name"))
                    if (forumName.isEmpty()) continue
                    forums.add(Forum(fid, forumName, if (stid != null) 1 else f.intOrNull("type") ?: 0))
                }
            }
            if (forums.isNotEmpty()) {
                categories.add(ForumCategory(name, forums.distinctBy { it.key }))
            }
        }
        return categories
    }

    suspend fun searchForumByName(keyword: String): List<Forum> {
        val encoded = runCatching { java.net.URLEncoder.encode(keyword.trim(), client.gbk.name()) }.getOrDefault("")
        if (encoded.isEmpty()) return emptyList()
        val raw = runCatching { client.getText("forum.php?__output=8&key=$encoded", gbk = true) }.getOrDefault("")
        val root = parseJsonObject(raw) ?: return emptyList()
        val data = root.obj("data") ?: root
        val list = ArrayList<Forum>()
        for (v in data.values) {
            val obj = v as? JsonObject ?: continue
            val stid = obj.intOrNull("stid")?.takeIf { it != 0 }
            val fid = stid ?: obj.intOrNull("fid") ?: continue
            val name = unescapeHtml(obj.str("name"))
            if (name.isNotEmpty()) list.add(Forum(fid, name, if (stid != null) 1 else 0))
        }
        return list.distinctBy { it.key }
    }

    suspend fun searchForums(keyword: String): List<Forum> {
        val trimmed = keyword.trim()
        val q = trimmed.lowercase()
        if (q.isEmpty()) return allForums()
        val localMatches = allForums().filter { it.name.lowercase().contains(q) || it.fid.toString() == q }
        val remoteMatches = searchForumByName(trimmed)
        val combined = (remoteMatches + localMatches).distinctBy { it.key }
        if (combined.isNotEmpty()) return combined
        val intFid = q.toIntOrNull()
        if (intFid != null) return listOf(Forum(intFid, "版块 $intFid"))
        return emptyList()
    }

    suspend fun loadFavouriteForums(): List<Forum> {
        val saved = storage.loadFavouriteForums()
        if (saved.isEmpty()) {
            storage.saveFavouriteForums(DEFAULT_FORUMS)
            return DEFAULT_FORUMS
        }
        return saved
    }

    suspend fun saveFavouriteForums(forums: List<Forum>) {
        storage.saveFavouriteForums(forums)
    }

    suspend fun addFavouriteForum(forum: Forum) {
        val list = loadFavouriteForums()
        if (list.none { it.key == forum.key }) {
            storage.saveFavouriteForums(list + forum)
        }
        runCatching { syncFavouriteCloud(forum.fid, "add") }
    }

    suspend fun removeFavouriteForum(forum: Forum) {
        val list = loadFavouriteForums().filter { it.key != forum.key }
        storage.saveFavouriteForums(list)
        runCatching { syncFavouriteCloud(forum.fid, "del") }
    }

    private suspend fun syncFavouriteCloud(fid: Int, action: String) {
        val acc = client.currentAccount() ?: return
        client.postForm(
            path = "nuke.php?__lib=forum_favor2&__act=forum_favor&__inchst=UTF8&__output=8",
            form = mapOf(
                "action" to action,
                "fid" to fid.toString(),
                "access_token" to acc.cid,
                "access_uid" to acc.uid,
            ),
            charset = Charsets.UTF_8,
            decodeCharset = client.gbk,
        )
    }

    /** 严格参照原版协议读取云端收藏版块；未登录直接返回空。 */
    suspend fun fetchCloudFavouriteForums(): List<Forum> {
        val acc = client.currentAccount() ?: return emptyList()
        val raw = client.postForm(
            path = "nuke.php?__lib=forum_favor2&__act=forum_favor&__inchst=UTF8&__output=8",
            form = mapOf(
                "action" to "get",
                "access_token" to acc.cid,
                "access_uid" to acc.uid,
            ),
            charset = Charsets.UTF_8,
            decodeCharset = client.gbk,
        )
        return parseCloudFavouriteJson(raw)
    }

    /**
     * 拉取云端收藏并与本地合并：保留本地顺序中仍在云端的项，再追加云端新增项。
     * 未登录或云端为空时回退本地收藏。
     */
    suspend fun syncCloudFavouriteForums(): List<Forum> {
        val remoteForums = fetchCloudFavouriteForums()
        if (remoteForums.isEmpty()) return loadFavouriteForums()
        val local = loadFavouriteForums()
        val remoteKeys = remoteForums.map { it.key }.toSet()
        val kept = local.filter { it.key in remoteKeys }
        val keptKeys = kept.map { it.key }.toSet()
        val merged = (kept + remoteForums.filterNot { it.key in keptKeys }).distinctBy { it.key }
        storage.saveFavouriteForums(merged)
        return merged
    }

    companion object {
        /** 解析云端收藏 JSON：真实返回 {"data":{"0":{"0":{fid,name},...}}}，兼容 data 包裹与裸对象。 */
        fun parseCloudFavouriteJson(raw: String): List<Forum> {
            val root = parseJsonObject(raw) ?: return emptyList()
            val dataNode = root.obj("data") ?: root
            val result = dataNode["0"] ?: dataNode
            val list = ArrayList<Forum>()
            fun addIfForum(obj: JsonObject): Boolean {
                val stid = obj.intOrNull("stid")?.takeIf { it != 0 }
                val fid = stid ?: obj.intOrNull("fid") ?: return false
                val name = unescapeHtml(obj.str("name"))
                if (name.isEmpty()) return false
                list.add(Forum(fid, name, if (stid != null) 1 else 0))
                return true
            }
            fun collect(element: JsonElement?) {
                when (element) {
                    is JsonArray -> element.filterIsInstance<JsonObject>().forEach { obj ->
                        if (!addIfForum(obj)) obj.values.forEach { collect(it) }
                    }
                    is JsonObject -> {
                        if (!addIfForum(element)) element.values.forEach { collect(it) }
                    }
                    else -> Unit
                }
            }
            collect(result)
            return list.distinctBy { it.key }
        }

        val DEFAULT_FORUMS = listOf(
            Forum(7, "艾泽拉斯议事厅"),
            Forum(-7, "大漩涡"),
            Forum(414, "游戏综合讨论"),
            Forum(334, "硬件配置"),
            Forum(436, "消费电子 IT新闻"),
            Forum(-447601, "二次元国家地理"),
            Forum(650, "原神"),
            Forum(806, "崩坏：星穹铁道"),
            Forum(422, "炉石传说"),
            Forum(-152678, "英雄联盟"),
            Forum(321, "DOTA2"),
            Forum(485, "篮球足球"),
        )
    }
}
