package com.nga.material.nga_material

import com.nga.material.nga_material.core.nga.NameUtils
import com.nga.material.nga_material.core.nga.NgaHtmlTopicParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class NameUtilsTest {

    @Test
    fun decodeCookieUsername_decodesGb18030UrlEncodedName() {
        assertEquals("曾经蔚蓝melody", NameUtils.decodeCookieUsername("%D4%F8%BE%AD%CE%B5%C0%B6melody"))
    }

    @Test
    fun decodeCookieUsername_keepsPlainNameWithPlus() {
        assertEquals("plain+name", NameUtils.decodeCookieUsername("plain+name"))
    }

    @Test
    fun formatDisplayName_decodesAnonyNameToSixChineseChars() {
        val result = NameUtils.formatDisplayName("#anony_23c42a343003349f2a42362a34343434")
        assertEquals(6, result.length)
        assertFalse(result.startsWith("#anony_"))
        assertTrueAllChinese(result)
    }

    @Test
    fun formatDisplayName_handlesNullAndEmptyAsAnonymous() {
        assertEquals("匿名用户", NameUtils.formatDisplayName(null))
        assertEquals("匿名用户", NameUtils.formatDisplayName(""))
    }

    @Test
    fun formatDisplayName_keepsShortAnonyAndNormalNames() {
        assertEquals("#anony_abc", NameUtils.formatDisplayName("#anony_abc"))
        assertEquals("普通用户", NameUtils.formatDisplayName("普通用户"))
    }

    @Test
    fun unescapeHtml_decodesCommonEntities() {
        assertEquals("A & B \"C\" 'D'", NgaHtmlTopicParser.unescapeHtml("A &amp; B &quot;C&quot; &#39;D&#39;"))
    }

    private fun assertTrueAllChinese(value: String) {
        org.junit.Assert.assertTrue(
            "应全为汉字: $value",
            value.all { it.code in 0x4E00..0x9FFF },
        )
    }
}
