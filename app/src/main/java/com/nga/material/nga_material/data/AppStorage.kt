package com.nga.material.nga_material.data

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.doublePreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.core.stringSetPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.withContext
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import java.io.File

private val Context.dataStore: DataStore<Preferences> by preferencesDataStore(name = "nga_settings")

/** 本地持久化：设置走 DataStore Preferences，账号 / 收藏版块 / 历史 / 离线帖子走 filesDir JSON。 */
class AppStorage(private val context: Context) {

    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
    }

    private object Keys {
        val themeMode = intPreferencesKey("settings_theme_mode")
        val colorPreset = intPreferencesKey("settings_color_preset")
        val baseUrl = stringPreferencesKey("settings_base_url")
        val userAgent = stringPreferencesKey("settings_user_agent")
        val fontScale = doublePreferencesKey("settings_font_scale")
        val listFontScale = doublePreferencesKey("settings_list_font_scale")
        val lineHeight = doublePreferencesKey("settings_line_height")
        val downloadMirror = stringPreferencesKey("settings_download_mirror")
        val appIconStyle = stringPreferencesKey("settings_app_icon_style")
        val autoCheckIn = booleanPreferencesKey("settings_auto_check_in")
        val autoCheckUpdate = booleanPreferencesKey("settings_auto_check_update")
        val threadReadMode = stringPreferencesKey("settings_thread_read_mode")
        val defaultReadStyle = stringPreferencesKey("settings_default_read_style")
        val blockUsers = stringSetPreferencesKey("settings_block_users")
        val blockWords = stringSetPreferencesKey("settings_block_words")
        val followedUsers = stringPreferencesKey("settings_followed_users")
        val userNotes = stringPreferencesKey("settings_user_notes")
        val blockedTopics = stringPreferencesKey("settings_blocked_topics")
        val lastCheckIn = stringPreferencesKey("settings_last_check_in_by_uid")
    }

    val settingsFlow: Flow<AppSettings> = context.dataStore.data.map { p ->
        AppSettings(
            themeMode = (p[Keys.themeMode] ?: 0).coerceIn(0, 2),
            colorPreset = (p[Keys.colorPreset] ?: 0).coerceIn(0, 2),
            baseUrlPreset = p[Keys.baseUrl] ?: "bbs",
            userAgentPreset = p[Keys.userAgent] ?: "android",
            fontScale = (p[Keys.fontScale] ?: 1.0).coerceIn(0.85, 1.45),
            listFontScale = (p[Keys.listFontScale] ?: 1.0).coerceIn(0.85, 1.45),
            lineHeight = (p[Keys.lineHeight] ?: 1.5).coerceIn(1.2, 1.9),
            downloadMirror = p[Keys.downloadMirror] ?: "ghFast",
            appIconStyle = p[Keys.appIconStyle] ?: "icon_n02",
            autoCheckIn = p[Keys.autoCheckIn] ?: false,
            autoCheckUpdate = p[Keys.autoCheckUpdate] ?: true,
            threadReadMode = p[Keys.threadReadMode] ?: "list",
            defaultReadStyle = p[Keys.defaultReadStyle] ?: "tree",
            blockUsers = p[Keys.blockUsers] ?: emptySet(),
            blockWords = p[Keys.blockWords] ?: emptySet(),
            followedUsers = decodeMap(p[Keys.followedUsers]),
            userNotes = decodeMap(p[Keys.userNotes]),
            blockedTopics = decodeBlockedTopics(p[Keys.blockedTopics]),
            lastCheckInByUid = decodeMap(p[Keys.lastCheckIn]),
        )
    }

    private fun decodeMap(raw: String?): Map<String, String> {
        if (raw.isNullOrBlank()) return emptyMap()
        return runCatching {
            json.decodeFromString(MapSerializer(String.serializer(), String.serializer()), raw)
        }.getOrDefault(emptyMap())
    }

    private fun decodeBlockedTopics(raw: String?): List<BlockedTopicRule> {
        if (raw.isNullOrBlank()) return emptyList()
        return runCatching {
            json.decodeFromString(ListSerializer(BlockedTopicRule.serializer()), raw)
        }.getOrDefault(emptyList())
    }

    suspend fun saveSettings(s: AppSettings) {
        context.dataStore.edit { p ->
            p[Keys.themeMode] = s.themeMode.coerceIn(0, 2)
            p[Keys.colorPreset] = s.colorPreset.coerceIn(0, 2)
            p[Keys.baseUrl] = s.baseUrlPreset
            p[Keys.userAgent] = s.userAgentPreset
            p[Keys.fontScale] = s.fontScale.coerceIn(0.85, 1.45)
            p[Keys.listFontScale] = s.listFontScale.coerceIn(0.85, 1.45)
            p[Keys.lineHeight] = s.lineHeight.coerceIn(1.2, 1.9)
            p[Keys.downloadMirror] = s.downloadMirror
            p[Keys.appIconStyle] = s.appIconStyle
            p[Keys.autoCheckIn] = s.autoCheckIn
            p[Keys.autoCheckUpdate] = s.autoCheckUpdate
            p[Keys.threadReadMode] = s.threadReadMode
            p[Keys.defaultReadStyle] = s.defaultReadStyle
            p[Keys.blockUsers] = s.blockUsers
            p[Keys.blockWords] = s.blockWords
            p[Keys.followedUsers] = json.encodeToString(
                MapSerializer(String.serializer(), String.serializer()),
                s.followedUsers,
            )
            p[Keys.userNotes] = json.encodeToString(
                MapSerializer(String.serializer(), String.serializer()),
                s.userNotes,
            )
            p[Keys.blockedTopics] = json.encodeToString(
                ListSerializer(BlockedTopicRule.serializer()),
                s.blockedTopics,
            )
            p[Keys.lastCheckIn] = json.encodeToString(
                MapSerializer(String.serializer(), String.serializer()),
                s.lastCheckInByUid,
            )
        }
    }

    // ---------------- filesDir JSON 持久化 ----------------

    private fun file(name: String): File = File(context.filesDir, name)

    private fun readText(name: String): String? {
        return runCatching {
            val f = file(name)
            if (!f.exists()) null else f.readText(Charsets.UTF_8)
        }.getOrNull()
    }

    private fun writeText(name: String, content: String) {
        runCatching {
            val f = file(name)
            f.parentFile?.mkdirs()
            f.writeText(content, Charsets.UTF_8)
        }
    }

    suspend fun loadAccounts(): List<Account> = withContext(Dispatchers.IO) {
        val text = readText("accounts.json") ?: return@withContext emptyList()
        runCatching {
            json.decodeFromString(ListSerializer(Account.serializer()), text)
        }.getOrDefault(emptyList())
    }

    suspend fun saveAccounts(accounts: List<Account>) = withContext(Dispatchers.IO) {
        writeText("accounts.json", json.encodeToString(ListSerializer(Account.serializer()), accounts))
    }

    suspend fun loadFavouriteForums(): List<Forum> = withContext(Dispatchers.IO) {
        val text = readText("favourite_forums.json") ?: return@withContext emptyList()
        runCatching {
            json.decodeFromString(ListSerializer(Forum.serializer()), text)
        }.getOrDefault(emptyList())
    }

    suspend fun saveFavouriteForums(forums: List<Forum>) = withContext(Dispatchers.IO) {
        writeText("favourite_forums.json", json.encodeToString(ListSerializer(Forum.serializer()), forums))
    }

    suspend fun loadHistory(): List<TopicHistory> = withContext(Dispatchers.IO) {
        val text = readText("history.json") ?: return@withContext emptyList()
        runCatching {
            json.decodeFromString(ListSerializer(TopicHistory.serializer()), text)
        }.getOrDefault(emptyList())
    }

    suspend fun saveHistory(list: List<TopicHistory>) = withContext(Dispatchers.IO) {
        writeText("history.json", json.encodeToString(ListSerializer(TopicHistory.serializer()), list.take(200)))
    }

    suspend fun loadSavedTopics(): List<SavedTopicRecord> = withContext(Dispatchers.IO) {
        val dir = File(context.filesDir, "saved_topics")
        if (!dir.exists()) return@withContext emptyList()
        val result = ArrayList<SavedTopicRecord>()
        dir.listFiles { f -> f.name.endsWith(".json") }?.forEach { f ->
            runCatching {
                json.decodeFromString(SavedTopicRecord.serializer(), f.readText(Charsets.UTF_8))
            }.getOrNull()?.let { result.add(it) }
        }
        result.sortedByDescending { it.savedAt }
    }

    suspend fun loadSavedTopic(tid: Int): SavedTopicRecord? = withContext(Dispatchers.IO) {
        val text = readText("saved_topics/$tid.json") ?: return@withContext null
        runCatching {
            json.decodeFromString(SavedTopicRecord.serializer(), text)
        }.getOrNull()
    }

    suspend fun saveSavedTopic(record: SavedTopicRecord) = withContext(Dispatchers.IO) {
        writeText(
            "saved_topics/${record.tid}.json",
            json.encodeToString(SavedTopicRecord.serializer(), record),
        )
    }

    suspend fun deleteSavedTopic(tid: Int) = withContext(Dispatchers.IO) {
        runCatching { File(context.filesDir, "saved_topics/$tid.json").delete() }
    }

    fun writeExportFile(fileName: String, content: String): File? {
        return runCatching {
            val dir = File(context.cacheDir, "exports").apply { mkdirs() }
            val f = File(dir, fileName)
            f.writeText(content, Charsets.UTF_8)
            f
        }.getOrNull()
    }
}
