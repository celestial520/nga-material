package com.nga.material.nga_material.core.backup

import com.nga.material.nga_material.data.Forum
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull

class BackupFormatException(message: String) : Exception(message)

data class BackupPayload(
    val version: Int,
    val exportedAt: String,
    val settings: Map<String, JsonElement>,
    val favouriteForums: List<Forum>,
)

/**
 * `nga_material` v1 JSON 备份服务。
 * 不包含任何账号敏感信息（cid / cookie / accounts / lastCheckInByUid）。
 */
object BackupService {
    const val APP_IDENTIFIER = "nga_material"
    const val CURRENT_VERSION = 1

    const val MIN_FONT_SCALE = 0.85
    const val MAX_FONT_SCALE = 1.45
    const val MIN_LIST_FONT_SCALE = 0.85
    const val MAX_LIST_FONT_SCALE = 1.45
    const val MIN_LINE_HEIGHT = 1.2
    const val MAX_LINE_HEIGHT = 1.9

    private val forbiddenKeys = setOf("cid", "cookie", "cookies", "accounts", "lastcheckinbyuid")

    private fun isForbiddenKey(key: String): Boolean {
        val lower = key.lowercase()
        return forbiddenKeys.contains(lower) || lower.contains("cookie") || lower == "cid"
    }

    fun sanitizeSettings(settings: Map<String, JsonElement>): Map<String, JsonElement> {
        val result = LinkedHashMap<String, JsonElement>()
        for ((key, value) in settings) {
            if (isForbiddenKey(key)) continue
            when (key) {
                "fontScale", "listFontScale", "lineHeight" -> {
                    val num = (value as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull ?: continue
                    val clamped = when (key) {
                        "fontScale" -> num.coerceIn(MIN_FONT_SCALE, MAX_FONT_SCALE)
                        "listFontScale" -> num.coerceIn(MIN_LIST_FONT_SCALE, MAX_LIST_FONT_SCALE)
                        else -> num.coerceIn(MIN_LINE_HEIGHT, MAX_LINE_HEIGHT)
                    }
                    result[key] = JsonPrimitive(clamped)
                }
                "themeMode" -> {
                    val n = (value as? JsonPrimitive)?.takeIf { !it.isString }?.intOrNull ?: continue
                    result[key] = JsonPrimitive(n.coerceIn(0, 2))
                }
                "colorPreset" -> {
                    val n = (value as? JsonPrimitive)?.takeIf { !it.isString }?.intOrNull ?: continue
                    result[key] = JsonPrimitive(n.coerceIn(0, 2))
                }
                "autoCheckIn", "autoCheckUpdate" -> {
                    val p = value as? JsonPrimitive ?: continue
                    val b = p.booleanOrNull ?: p.intOrNull?.let { it != 0 } ?: continue
                    result[key] = JsonPrimitive(b)
                }
                else -> result[key] = value
            }
        }
        return result
    }

    fun encodeBackup(
        settings: Map<String, JsonElement>,
        favouriteForums: List<Forum>,
        exportedAt: String,
    ): String {
        val safeSettings = sanitizeSettings(settings)
        val forumsArray = JsonArray(
            favouriteForums.map { forum ->
                JsonObject(
                    mapOf(
                        "fid" to JsonPrimitive(forum.fid),
                        "name" to JsonPrimitive(forum.name),
                        "type" to JsonPrimitive(forum.type),
                    )
                )
            }
        )
        val root = JsonObject(
            linkedMapOf(
                "app" to JsonPrimitive(APP_IDENTIFIER),
                "version" to JsonPrimitive(CURRENT_VERSION),
                "exportedAt" to JsonPrimitive(exportedAt),
                "settings" to JsonObject(safeSettings),
                "favouriteForums" to forumsArray,
            )
        )
        return Json { prettyPrint = true }.encodeToString(JsonObject.serializer(), root)
    }

    fun decodeBackup(rawJson: String): BackupPayload {
        val trimmed = rawJson.trim()
        if (trimmed.isEmpty()) throw BackupFormatException("备份内容为空")

        val decoded: JsonElement = try {
            Json.parseToJsonElement(trimmed)
        } catch (e: Exception) {
            throw BackupFormatException("不是合法的 JSON 格式")
        }
        val root = decoded as? JsonObject
            ?: throw BackupFormatException("备份顶层必须是 JSON 对象")

        val app = (root["app"] as? JsonPrimitive)?.takeIf { it.isString }?.content
        if (app != APP_IDENTIFIER) {
            throw BackupFormatException("不是 NGA Material 导出的备份文件")
        }

        val versionPrimitive = root["version"] as? JsonPrimitive
        val version = versionPrimitive?.takeIf { !it.isString }?.intOrNull
            ?: throw BackupFormatException("不支持的备份版本: ${root["version"]}")
        if (version < 1 || version > CURRENT_VERSION) {
            throw BackupFormatException("不支持的备份版本: $version")
        }

        val rawSettings = root["settings"] as? JsonObject
        val settings = if (rawSettings != null) sanitizeSettings(rawSettings) else emptyMap()

        val forums = ArrayList<Forum>()
        val seen = HashSet<String>()
        val rawForums = root["favouriteForums"] as? JsonArray
        if (rawForums != null) {
            for (element in rawForums) {
                val item = element as? JsonObject ?: continue
                val fid = (item["fid"] as? JsonPrimitive)?.takeIf { !it.isString }?.intOrNull ?: continue
                val namePrimitive = item["name"] as? JsonPrimitive ?: continue
                if (!namePrimitive.isString) continue
                val name = namePrimitive.content
                if (name.trim().isEmpty()) continue
                val type = (item["type"] as? JsonPrimitive)?.takeIf { !it.isString }?.intOrNull ?: 0
                val key = "$fid:$type"
                if (seen.contains(key)) continue
                seen.add(key)
                forums.add(Forum(fid, name, type))
            }
        }

        val exportedAt = (root["exportedAt"] as? JsonPrimitive)?.content ?: ""
        return BackupPayload(
            version = version,
            exportedAt = exportedAt,
            settings = settings,
            favouriteForums = forums,
        )
    }

    /** 将 Json 对象转换成设置字段用的扁平 Map（便于持久化）。 */
    fun settingsToJson(settings: Map<String, JsonElement>): String {
        return JsonObject(settings).toString()
    }
}
