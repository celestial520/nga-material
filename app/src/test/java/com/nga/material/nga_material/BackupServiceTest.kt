package com.nga.material.nga_material

import com.nga.material.nga_material.core.backup.BackupFormatException
import com.nga.material.nga_material.core.backup.BackupService
import com.nga.material.nga_material.data.Forum
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.booleanOrNull
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BackupServiceTest {

    @Test
    fun encodeThenDecode_roundTripsSettingsAndForums() {
        val settings = mapOf(
            "themeMode" to JsonPrimitive(1),
            "fontScale" to JsonPrimitive(1.2),
            "blockUsers" to JsonArray(listOf(JsonPrimitive("123"))),
        )
        val forums = listOf(Forum(1, "综合", 0), Forum(7, "二次元", 1))
        val json = BackupService.encodeBackup(settings, forums, "2025-01-01T00:00:00Z")

        val payload = BackupService.decodeBackup(json)
        assertEquals(1, payload.version)
        assertEquals("2025-01-01T00:00:00Z", payload.exportedAt)
        assertEquals(2, payload.favouriteForums.size)
        assertEquals(Forum(1, "综合", 0), payload.favouriteForums[0])
        assertEquals(Forum(7, "二次元", 1), payload.favouriteForums[1])
        assertEquals(1, payload.settings["themeMode"]?.let { (it as JsonPrimitive).intOrNull })
        assertEquals(1.2, payload.settings["fontScale"]?.let { (it as JsonPrimitive).doubleOrNull }!!, 0.0001)
        assertTrue(payload.settings.containsKey("blockUsers"))
    }

    @Test
    fun encodeBackup_excludesSensitiveFields() {
        val settings = linkedMapOf(
            "themeMode" to JsonPrimitive(0),
            "cid" to JsonPrimitive("secret-cid"),
            "cookie" to JsonPrimitive("ngaPassportCid=secret"),
            "accounts" to JsonArray(listOf(JsonPrimitive("secret-account"))),
            "lastCheckInByUid" to JsonObject(mapOf("123" to JsonPrimitive("2025-01-01"))),
        )
        val json = BackupService.encodeBackup(settings, emptyList(), "2025-01-01T00:00:00Z")
        assertFalse(json.contains("secret-cid"))
        assertFalse(json.contains("secret-account"))
        assertFalse(json.contains("lastCheckInByUid"))
        assertFalse(json.contains("\"cid\""))
        assertFalse(json.contains("\"cookie\""))

        val payload = BackupService.decodeBackup(json)
        assertFalse(payload.settings.containsKey("cid"))
        assertFalse(payload.settings.containsKey("cookie"))
        assertFalse(payload.settings.containsKey("accounts"))
        assertFalse(payload.settings.containsKey("lastCheckInByUid"))
        assertTrue(payload.settings.containsKey("themeMode"))
    }

    @Test
    fun decodeBackup_rejectsInvalidPayloads() {
        val invalid = listOf(
            "",
            "   ",
            "not-json",
            "[1,2,3]",
            "{\"app\":\"other\",\"version\":1}",
            "{\"app\":\"nga_material\"}",
            "{\"app\":\"nga_material\",\"version\":99}",
            "{\"app\":\"nga_material\",\"version\":0}",
            "{\"app\":\"nga_material\",\"version\":\"1\"}",
        )
        for (raw in invalid) {
            var thrown = false
            try {
                BackupService.decodeBackup(raw)
            } catch (e: BackupFormatException) {
                thrown = true
            }
            assertTrue("应拒绝: $raw", thrown)
        }
    }

    @Test
    fun decodeBackup_degradesWhenOptionalFieldsMissing() {
        val payload = BackupService.decodeBackup("{\"app\":\"nga_material\",\"version\":1}")
        assertEquals(1, payload.version)
        assertEquals("", payload.exportedAt)
        assertTrue(payload.settings.isEmpty())
        assertTrue(payload.favouriteForums.isEmpty())
    }

    @Test
    fun decodeBackup_clampsSettingsAndFixesDirtyForums() {
        val raw = """
            {
              "app": "nga_material",
              "version": 1,
              "exportedAt": "2025-01-01T00:00:00Z",
              "settings": {
                "fontScale": 9,
                "listFontScale": 0.1,
                "lineHeight": 0.1,
                "themeMode": 9,
                "colorPreset": -2,
                "autoCheckIn": 1,
                "autoCheckUpdate": 0,
                "cid": "should-drop"
              },
              "favouriteForums": [
                {"fid": 5, "name": "A", "type": 1},
                {"fid": 5, "name": "B", "type": 1},
                {"fid": "x", "name": "bad"},
                {"fid": 6, "name": ""},
                {"fid": 7, "name": "C"},
                "junk"
              ]
            }
        """.trimIndent()
        val payload = BackupService.decodeBackup(raw)
        val s = payload.settings
        assertEquals(1.45, (s["fontScale"] as JsonPrimitive).doubleOrNull!!, 0.0001)
        assertEquals(0.85, (s["listFontScale"] as JsonPrimitive).doubleOrNull!!, 0.0001)
        assertEquals(1.2, (s["lineHeight"] as JsonPrimitive).doubleOrNull!!, 0.0001)
        assertEquals(2, (s["themeMode"] as JsonPrimitive).intOrNull)
        assertEquals(0, (s["colorPreset"] as JsonPrimitive).intOrNull)
        assertEquals(true, (s["autoCheckIn"] as JsonPrimitive).booleanOrNull)
        assertEquals(false, (s["autoCheckUpdate"] as JsonPrimitive).booleanOrNull)
        assertFalse(s.containsKey("cid"))

        assertEquals(2, payload.favouriteForums.size)
        assertEquals(Forum(5, "A", 1), payload.favouriteForums[0])
        assertEquals(Forum(7, "C", 0), payload.favouriteForums[1])
    }

    @Test
    fun decodeBackup_handlesNonObjectSettingsAndNonArrayForums() {
        val raw = "{\"app\":\"nga_material\",\"version\":1,\"settings\":\"oops\",\"favouriteForums\":{\"fid\":1}}"
        val payload = BackupService.decodeBackup(raw)
        assertTrue(payload.settings.isEmpty())
        assertTrue(payload.favouriteForums.isEmpty())
    }

    @Test
    fun decodeBackup_skipsInvalidForumsIndividually() {
        val raw = "{\"app\":\"nga_material\",\"version\":1," +
            "\"favouriteForums\":[{\"fid\":1,\"name\":\"保留\",\"type\":0},{\"fid\":\"1\",\"name\":\"丢弃\"}]}"
        val payload = BackupService.decodeBackup(raw)
        assertEquals(1, payload.favouriteForums.size)
        assertEquals("保留", payload.favouriteForums[0].name)
        assertNotNull(payload.settings)
        assertNull(payload.settings["fontScale"])
    }

    @Test
    fun sanitizeSettings_clampsAndFiltersForbiddenKeys() {
        val input = mapOf(
            "fontScale" to JsonPrimitive(2.0),
            "lineHeight" to JsonPrimitive(5.0),
            "themeMode" to JsonPrimitive(5),
            "CID" to JsonPrimitive("x"),
            "my_cookie_value" to JsonPrimitive("y"),
            "custom" to JsonPrimitive("keep"),
        )
        val out = BackupService.sanitizeSettings(input)
        assertEquals(1.45, (out["fontScale"] as JsonPrimitive).doubleOrNull!!, 0.0001)
        assertEquals(1.9, (out["lineHeight"] as JsonPrimitive).doubleOrNull!!, 0.0001)
        assertEquals(2, (out["themeMode"] as JsonPrimitive).intOrNull)
        assertFalse(out.containsKey("CID"))
        assertFalse(out.containsKey("my_cookie_value"))
        assertEquals("keep", (out["custom"] as JsonPrimitive).content)
    }
}
