package com.nga.material.nga_material

import com.nga.material.nga_material.core.AppLogger
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AppLoggerTest {

    @Test
    fun ringBuffer_keepsLatest200OnOverflow() {
        AppLogger.clear()
        for (i in 0 until 250) {
            AppLogger.log("ERROR", "HTTP", "msg-$i")
        }
        val entries = AppLogger.entries()
        assertEquals(AppLogger.MAX_ENTRIES, entries.size)
        // FIFO：写入 0..249 共 250 条，保留最新 200 条即 msg-50 .. msg-249
        assertEquals("msg-50", entries.first().message)
        assertEquals("msg-249", entries.last().message)
        assertFalse(entries.any { it.message == "msg-0" })
    }

    @Test
    fun exportAll_containsTagAndMessage_andClearEmpties() {
        AppLogger.clear()
        AppLogger.error("PARSE", "解析失败", IllegalStateException("boom"))
        val exported = AppLogger.exportAll()
        assertTrue(exported.contains("PARSE"))
        assertTrue(exported.contains("解析失败"))
        assertTrue(exported.contains("boom"))

        AppLogger.clear()
        assertTrue(AppLogger.entries().isEmpty())
        assertEquals("", AppLogger.exportAll().lineSequence().filter { it.contains("PARSE") }.joinToString())
    }

    @Test
    fun sanitizeSecrets_masksCookies() {
        AppLogger.clear()
        AppLogger.log("HTTP", "REQ", "Cookie: ngaPassportCid=ABCDEFG; ngaPassportUid=123")
        val msg = AppLogger.entries().single().message
        assertFalse(msg.contains("ABCDEFG"))
        assertFalse(msg.contains("123"))
        assertTrue(msg.contains("***"))
    }
}
