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

    suspend fun searchForums(keyword: String): List<Forum> {
        val q = keyword.trim().lowercase()
        if (q.isEmpty()) return allForums()
        val source = allForums()
        val filtered = source.filter { it.name.lowercase().contains(q) || it.fid.toString() == q }
        if (filtered.isNotEmpty()) return filtered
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
        client.postForm(
            "nuke.php?__lib=forum_favor2&__act=forum_favor&__inchst=UTF8&__output=8",
            mapOf("action" to action, "fid" to fid.toString()),
        )
    }

    suspend fun fetchCloudFavouriteForums(): List<Forum> {
        val raw = client.getText(
            "nuke.php?__lib=forum_favor2&__act=forum_favor&__inchst=UTF8&__output=8",
            gbk = true,
        )
        val root = parseJsonObject(raw) ?: return emptyList()
        val result = root["0"] ?: root.obj("data") ?: root
        val list = ArrayList<Forum>()
        fun collect(element: JsonElement?) {
            when (element) {
                is JsonArray -> element.filterIsInstance<JsonObject>().forEach { obj ->
                    val fid = obj.intOrNull("fid") ?: obj.intOrNull("stid") ?: return@forEach
                    val name = obj.str("name")
                    if (name.isNotEmpty()) list.add(Forum(fid, name, if (obj.intOrNull("stid") != null) 1 else 0))
                }
                is JsonObject -> element.values.forEach { collect(it) }
                else -> Unit
            }
        }
        collect(result)
        return list.distinctBy { it.key }
    }

    companion object {
        val DEFAULT_FORUMS = listOf(
            Forum(7, "艾泽拉斯议事厅"),
            Forum(-7, "大漩涡"),
            Forum(414, "游戏综合讨论"),
            Forum(334, "硬件配置"),
            Forum(436, "消费电子 IT新闻"),
            Forum(-447601, "二次元国家地理"),
            Forum(540, "原神"),
            Forum(650, "崩坏：星穹铁道"),
            Forum(422, "炉石传说"),
            Forum(310, "英雄联盟"),
            Forum(-152678, "DOTA2"),
            Forum(485, "篮球足球"),
        )
    }
}
