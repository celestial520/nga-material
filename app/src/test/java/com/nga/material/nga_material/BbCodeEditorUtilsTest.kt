package com.nga.material.nga_material

import com.nga.material.nga_material.core.nga.BbCodeEditorUtils
import com.nga.material.nga_material.core.nga.TextEditValue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class BbCodeEditorUtilsTest {

    @Test
    fun wrapSelection_wrapsSelectedTextAndMovesCursorToEnd() {
        val result = BbCodeEditorUtils.wrapSelectionWithTag(
            TextEditValue("hello world", 0, 5),
            "[b]",
            "[/b]",
        )
        assertEquals("[b]hello[/b] world", result.text)
        assertEquals(12, result.selectionBase)
        assertEquals(12, result.selectionExtent)
        assertTrue(result.isCollapsed)
    }

    @Test
    fun wrapSelection_handlesReversedSelection() {
        val result = BbCodeEditorUtils.wrapSelectionWithTag(
            TextEditValue("hello world", 5, 0),
            "[b]",
            "[/b]",
        )
        assertEquals("[b]hello[/b] world", result.text)
        assertEquals(12, result.selectionBase)
    }

    @Test
    fun wrapSelection_withoutSelectionPlacesCursorInsideTags() {
        val result = BbCodeEditorUtils.wrapSelectionWithTag(
            TextEditValue("abc", 3, 3),
            "[b]",
            "[/b]",
        )
        assertEquals("abc[b][/b]", result.text)
        assertEquals(6, result.selectionBase)
        assertEquals(6, result.selectionExtent)
    }

    @Test
    fun wrapSelection_withPlaceholderSelectsPlaceholder() {
        val result = BbCodeEditorUtils.wrapSelectionWithTag(
            TextEditValue("abc", 1, 1),
            "[url=]",
            "[/url]",
            placeholder = "链接",
        )
        assertEquals("a[url=]链接[/url]bc", result.text)
        assertEquals(7, result.selectionBase)
        assertEquals(9, result.selectionExtent)
        assertEquals("链接", result.text.substring(result.selectionBase, result.selectionExtent))
    }

    @Test
    fun wrapSelection_handlesInvalidSelectionMinusOne() {
        val result = BbCodeEditorUtils.wrapSelectionWithTag(
            TextEditValue("abc", -1, -1),
            "[b]",
            "[/b]",
        )
        assertEquals("abc[b][/b]", result.text)
        assertEquals(6, result.selectionBase)
    }

    @Test
    fun wrapSelection_clampsOutOfBoundsSelection() {
        val result = BbCodeEditorUtils.wrapSelectionWithTag(
            TextEditValue("abc", 0, 999),
            "[b]",
            "[/b]",
        )
        assertEquals("[b]abc[/b]", result.text)
        assertEquals(10, result.selectionBase)
    }

    @Test
    fun insertSnippetAtCursor_replacesRangeAndMovesCursor() {
        val result = BbCodeEditorUtils.insertSnippetAtCursor(
            TextEditValue("hello", 2, 4),
            "X",
        )
        assertEquals("heXo", result.text)
        assertEquals(3, result.selectionBase)
        assertEquals(3, result.selectionExtent)
    }

    @Test
    fun buildLinkBbCode_trimsAndHandlesEmpty() {
        assertEquals("[url=https://a.com]标题[/url]", BbCodeEditorUtils.buildLinkBbCode(" https://a.com ", " 标题 "))
        assertEquals("[url]https://a.com[/url]", BbCodeEditorUtils.buildLinkBbCode(" https://a.com "))
        assertEquals("", BbCodeEditorUtils.buildLinkBbCode("   ", "标题"))
    }

    @Test
    fun buildCollapseOpenTag_sanitizesBracketsAndBlank() {
        assertEquals("[collapse=标题x]", BbCodeEditorUtils.buildCollapseOpenTag(" 标题]x "))
        assertEquals("[collapse]", BbCodeEditorUtils.buildCollapseOpenTag("   "))
        assertEquals("[collapse]", BbCodeEditorUtils.buildCollapseOpenTag("]"))
        assertEquals("[collapse=剧透]", BbCodeEditorUtils.buildCollapseOpenTag("剧透"))
    }
}
