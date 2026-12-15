package com.nga.material.nga_material.data

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** 清洗 NGA 非标准 JSON（BOM、前导 JS 变量赋值、裸控制字符、尾分号）。 */
fun String.cleanNgaJson(): String {
    var s = this.trim()
    if (s.startsWith("\uFEFF")) s = s.substring(1)
    val eq = s.indexOf('=')
    if (eq in 1..40 && s.substring(0, eq).contains("window.")) {
        s = s.substring(eq + 1).trim()
    }
    if (s.endsWith(";")) s = s.trimEnd(';').trim()
    val sb = StringBuilder(s.length)
    for (ch in s) {
        if (ch.code < 0x20) sb.append(' ') else sb.append(ch)
    }
    return sb.toString()
}

fun JsonObject.str(key: String, def: String = ""): String {
    val e = this[key] ?: return def
    if (e is JsonNull) return def
    return (e as? JsonPrimitive)?.content ?: def
}

fun JsonObject.strOrNull(key: String): String? {
    val e = this[key] ?: return null
    if (e is JsonNull) return null
    val p = e as? JsonPrimitive ?: return null
    return p.content
}

fun JsonObject.int(key: String, def: Int = 0): Int =
    (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content?.trim()?.toIntOrNull() ?: def

fun JsonObject.intOrNull(key: String): Int? =
    (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content?.trim()?.toIntOrNull()

fun JsonObject.long(key: String, def: Long = 0L): Long =
    (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content?.trim()?.toLongOrNull() ?: def

fun JsonObject.longOrNull(key: String): Long? =
    (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content?.trim()?.toLongOrNull()

fun JsonObject.bool(key: String, def: Boolean = false): Boolean {
    val p = this[key] as? JsonPrimitive ?: return def
    if (p is JsonNull) return def
    val c = p.content.trim()
    return when {
        c.equals("true", true) || c == "1" -> true
        c.equals("false", true) || c == "0" || c.isEmpty() -> false
        else -> def
    }
}

fun JsonObject.obj(key: String): JsonObject? = this[key] as? JsonObject

fun JsonObject.arr(key: String): JsonArray? = this[key] as? JsonArray

fun JsonObject.anyList(key: String): List<JsonObject> = this[key].asObjList()

fun JsonElement?.asObjList(): List<JsonObject> = when (this) {
    is JsonArray -> this.filterIsInstance<JsonObject>()
    is JsonObject -> this.values.filterIsInstance<JsonObject>()
    else -> emptyList()
}

fun JsonElement?.asObjOrNull(): JsonObject? = this as? JsonObject

fun JsonElement?.asText(): String = when (this) {
    null -> ""
    is JsonNull -> ""
    is JsonPrimitive -> this.content
    else -> this.toString()
}

fun JsonElement?.asIntOrNull(): Int? = when (this) {
    is JsonPrimitive -> if (this is JsonNull) null else this.content.trim().toIntOrNull()
    else -> null
}

fun JsonElement?.asLongOrNull(): Long? = when (this) {
    is JsonPrimitive -> if (this is JsonNull) null else this.content.trim().toLongOrNull()
    else -> null
}

fun parseJsonObject(raw: String): JsonObject? {
    val cleaned = raw.cleanNgaJson()
    if (cleaned.isEmpty()) return null
    return runCatching {
        kotlinx.serialization.json.Json.parseToJsonElement(cleaned) as? JsonObject
    }.getOrNull()
}

fun parseJsonElement(raw: String): JsonElement? {
    val cleaned = raw.cleanNgaJson()
    if (cleaned.isEmpty()) return null
    return runCatching { kotlinx.serialization.json.Json.parseToJsonElement(cleaned) }.getOrNull()
}
