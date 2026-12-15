package com.nga.material.nga_material

import com.nga.material.nga_material.core.nga.ThreadTreeBuilder
import com.nga.material.nga_material.data.Reply
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ThreadTreeBuilderTest {

    private fun reply(pid: Int, lou: Int, authorId: Int, content: String = ""): Reply =
        Reply(
            pid = pid,
            lou = lou,
            authorId = authorId,
            authorName = "user$authorId",
            content = content,
        )

    private fun quote(pid: Int, tid: Int = 999): String =
        "[quote][pid=$pid,$tid,0]Reply[/pid] 引用内容[/quote]"

    @Test
    fun extractPrimaryQuoteRef_parsesQuoteForms() {
        val normal = ThreadTreeBuilder.extractPrimaryQuoteRef(
            "[quote][pid=100,999,0]Reply[/pid] 内容[/quote]",
            currentTid = 999,
        )!!
        assertEquals(100, normal.targetPid)
        assertEquals(999, normal.targetTid)
        assertFalse(normal.isMainFloor)
        assertFalse(normal.crossTopic)

        val replyTo = ThreadTreeBuilder.extractPrimaryQuoteRef(
            "[b]Reply to [pid=200,999,3]Reply[/pid][/b] text",
            currentTid = 999,
        )!!
        assertEquals(200, replyTo.targetPid)
        assertEquals(999, replyTo.targetTid)

        val tidRef = ThreadTreeBuilder.extractPrimaryQuoteRef(
            "[tid=999]标题[/tid]",
            currentTid = 999,
        )!!
        assertEquals(999, tidRef.targetTid)
        assertTrue(tidRef.isMainFloor)
        assertFalse(tidRef.crossTopic)

        val mainFloor = ThreadTreeBuilder.extractPrimaryQuoteRef(
            "[pid=0,999,1]Reply[/pid]",
            currentTid = 999,
        )!!
        assertNull(mainFloor.targetPid)
        assertEquals(999, mainFloor.targetTid)
        assertTrue(mainFloor.isMainFloor)

        val cross = ThreadTreeBuilder.extractPrimaryQuoteRef(
            "[pid=100,777,0]Reply[/pid]",
            currentTid = 999,
        )!!
        assertTrue(cross.crossTopic)
        assertNull(ThreadTreeBuilder.extractPrimaryQuoteRef("没有引用", currentTid = 999))
    }

    @Test
    fun buildThreadTree_pinsMainFloor() {
        val data = ThreadTreeBuilder.buildThreadTree(
            replies = listOf(
                reply(1, 0, 1, "主楼正文"),
                reply(2, 1, 2, "沙发"),
            ),
            currentTid = 999,
        )
        assertNotNull(data.mainFloor)
        assertEquals(1, data.mainFloor!!.pid)
        assertEquals(1, data.rootCount)
        assertEquals(2, data.roots[0].reply.pid)
        assertEquals(0, data.descendantCount)
        assertFalse(data.isEmpty)
    }

    @Test
    fun buildThreadTree_flattensDescendantsUnderRoot() {
        val data = ThreadTreeBuilder.buildThreadTree(
            replies = listOf(
                reply(10, 1, 1, "根楼层"),
                reply(11, 2, 2, quote(10)),
                reply(12, 3, 3, quote(11)),
            ),
            currentTid = 999,
        )
        assertEquals(1, data.rootCount)
        val root = data.roots[0]
        assertEquals(10, root.reply.pid)
        assertEquals(2, root.children.size)
        assertEquals(2, data.descendantCount)

        val childA = root.children[0]
        assertEquals(11, childA.reply.pid)
        assertEquals(10, childA.parentPid)
        assertEquals(1, childA.parentAuthor)

        val childB = root.children[1]
        assertEquals(12, childB.reply.pid)
        assertEquals(11, childB.parentPid)
        assertEquals(2, childB.parentAuthor)
    }

    @Test
    fun buildThreadTree_promotesOrphanCrossSelfAndCycleRoots() {
        val data = ThreadTreeBuilder.buildThreadTree(
            replies = listOf(
                reply(20, 1, 1, quote(9999)),
                reply(21, 2, 2, quote(10, tid = 777)),
                reply(22, 3, 3, quote(22)),
                reply(23, 4, 4, quote(24)),
                reply(24, 5, 5, quote(23)),
            ),
            currentTid = 999,
        )
        assertEquals(5, data.rootCount)
        assertEquals(setOf(20, 21, 22, 23, 24), data.roots.map { it.reply.pid }.toSet())
        assertEquals(0, data.descendantCount)
    }

    @Test
    fun buildThreadTree_onlyAuthorKeepsOpAndPromotesChildren() {
        val data = ThreadTreeBuilder.buildThreadTree(
            replies = listOf(
                reply(30, 1, 1, "楼主回复"),
                reply(31, 2, 2, quote(30)),
                reply(32, 3, 1, quote(31)),
            ),
            currentTid = 999,
            onlyAuthorId = 1,
        )
        assertEquals(2, data.rootCount)
        assertEquals(setOf(30, 32), data.roots.map { it.reply.pid }.toSet())
        assertEquals(0, data.descendantCount)
    }

    @Test
    fun rootNode_collapsesOnlyWhenMoreThanThreeChildren() {
        val fourChildren = listOf(reply(40, 1, 1, "根")) +
            (41..44).map { pid -> reply(pid, pid - 39, 2, quote(40)) }
        val four = ThreadTreeBuilder.buildThreadTree(fourChildren, currentTid = 999).roots[0]
        assertTrue(four.collapsedByDefault)
        assertEquals(2, four.visibleCount)
        assertEquals(2, four.visibleChildren.size)
        assertEquals(2, four.hiddenCount)

        val threeChildren = listOf(reply(50, 1, 1, "根")) +
            (51..53).map { pid -> reply(pid, pid - 49, 2, quote(50)) }
        val three = ThreadTreeBuilder.buildThreadTree(threeChildren, currentTid = 999).roots[0]
        assertFalse(three.collapsedByDefault)
        assertEquals(3, three.visibleCount)
        assertEquals(3, three.visibleChildren.size)
        assertEquals(0, three.hiddenCount)
    }
}
