package com.nga.material.nga_material

import com.nga.material.nga_material.core.DownloadMirror
import com.nga.material.nga_material.core.nga.BbBlock
import com.nga.material.nga_material.core.nga.BbCodeParser
import com.nga.material.nga_material.core.nga.BbParseContext
import com.nga.material.nga_material.core.nga.BbSpanType
import com.nga.material.nga_material.core.nga.BbTextAlign
import com.nga.material.nga_material.core.nga.DiceContext
import com.nga.material.nga_material.core.nga.DiceRoller
import com.nga.material.nga_material.core.nga.NgaCrypt
import com.nga.material.nga_material.core.nga.NgaDomains
import com.nga.material.nga_material.core.nga.NgaHtmlTopicParser
import com.nga.material.nga_material.data.Topic
import com.nga.material.nga_material.data.repositories.UpdateRepository
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Base64

class V205ParityTests {

    @Test
    fun ngaDomains_normalizeAndResolveNoimgAndAvatars() {
        assertEquals("https://img4.nga.cn/ngabbs/a.png", NgaDomains.normalizeImageUrl("http://img4.ngacn.cc/ngabbs/a.png"))
        assertEquals("https://img.nga.cn/attachments/mon_202501/01/test.png", NgaDomains.normalizeImageUrl("mon_202501/01/test.png"))
        assertEquals("https://img.nga.cn/attachments/mon_202311/15/foo.jpg", NgaDomains.resolveNoimgUrl("foo.jpg", 1700000000L))
        assertNull(NgaDomains.parseAvatarUrl("?|0"))
        assertEquals(
            "https://img4.nga.cn/ngabbs/nga_classic/avatar/.a/123.png",
            NgaDomains.parseAvatarUrl("?|0|.a/123.png"),
        )
        assertEquals(
            "https://img.nga.cn/attachments/mon_202501/01/av.jpg",
            NgaDomains.parseAvatarUrl("http://img.nga.178.com/attachments/mon_202501/01/av.jpg"),
        )
    }

    @Test
    fun diceRoller_producesDeterministicSumAndDetails() {
        val ctx = DiceContext(authorId = 10001, topicId = 20002, postId = 30003)
        val r = DiceRoller.roll("2d6+3", ctx)
        assertNotNull(r.total.toIntOrNull())
        assertTrue(r.total.toInt() in 5..15)
        assertTrue(r.expanded.contains("d6("))
        assertTrue(r.expanded.endsWith("+3"))

        val err = DiceRoller.roll("20d6", DiceContext(1, 2, 3))
        assertEquals("ERROR", err.total)
    }

    @Test
    fun ngaCrypt_roundTripAsciiAndUnicode() {
        val secret = "secret_pw"
        val plain = "Hello 测试密码 123!"
        val cipher = NgaCrypt.encrypt(secret, plain)
        assertTrue(NgaCrypt.isValidCipher(cipher))
        assertEquals(plain, NgaCrypt.decrypt(secret, cipher))
    }

    @Test
    fun bbCodeParser_handlesNestedColorsAndAlignedImages() {
        val raw = "[align=center][img]./mon_202612/15/pic.jpg[/img]\n[color=red]A [color=blue]B[/color] C[/color][/align]"
        val blocks = BbCodeParser.parse(raw)
        assertEquals(2, blocks.size)
        assertEquals(BbBlock.Image("https://img.nga.cn/attachments/mon_202612/15/pic.jpg"), blocks[0])
        val rich = blocks[1] as BbBlock.Rich
        assertEquals(BbTextAlign.CENTER, rich.textAlign)
        assertEquals("A B C", rich.text)
        assertTrue(rich.spans.any { it.type == BbSpanType.COLOR && it.value == "red" && it.start == 0 && it.end == 5 })
        assertTrue(rich.spans.any { it.type == BbSpanType.COLOR && it.value == "blue" && it.start == 2 && it.end == 3 })
    }

    @Test
    fun bbCodeParser_handlesLesserNukeCryptDictTableListAlbumHeadlineAndLinks() {
        val cipher = NgaCrypt.encrypt("abc", "secret body")
        val raw = """
            [headline][hltxt]头条标题[/hltxt] 副标题[/headline]
            [album=截图集][url]./mon_202612/15/a.png[/url][/album]
            [table][tr=th][td]列A[/td][td]列B[/td][/tr][tr][td]1[/td][td]2[/td][/tr][/table]
            [list=1][*]第一条[*]第二条[/list]
            [dict][专有名词]词条解释内容[/dict]这里出现专有名词。
            [crypt]$cipher[/crypt]
            [dice]1d100[/dice]
            [tid=12345]帖子链接[/tid] [@张三]
        """.trimIndent()
        val ctx = BbParseContext(authorId = 10001, tid = 12345, pid = 67890)
        val blocks = BbCodeParser.parse(raw, ctx)
        assertTrue(blocks.any { it is BbBlock.Headline })
        assertTrue(blocks.any { it is BbBlock.Album && it.title == "截图集" && it.blocks.any { b -> b is BbBlock.Image } })
        val table = blocks.firstOrNull { it is BbBlock.TableBlock } as? BbBlock.TableBlock
        assertNotNull(table)
        assertEquals(2, table!!.rows.size)
        assertTrue(table.rows[0].isHeader)
        assertTrue(blocks.any { it is BbBlock.ListBlock && it.ordered && it.items.size == 2 })
        assertTrue(blocks.any { it is BbBlock.Crypt && it.cipher == cipher })
        val allRichSpans = blocks.filterIsInstance<BbBlock.Rich>().flatMap { it.spans }
        assertTrue(allRichSpans.any { it.type == BbSpanType.DICT && it.value.contains("词条解释内容") })
        assertTrue(allRichSpans.any { it.type == BbSpanType.DICE })
        assertTrue(allRichSpans.any { it.type == BbSpanType.LINK && it.value.contains("read.php?tid=12345") })
        assertTrue(allRichSpans.any { it.type == BbSpanType.LINK && it.value.contains("username=") })

        val nuked = BbCodeParser.parse("[lessernuke2]违规内容[/lessernuke2]")
        assertEquals(1, nuked.size)
        val collapse = nuked[0] as BbBlock.Collapse
        assertEquals("用户在主题中被处罚", collapse.title)
    }

    @Test
    fun bbCodeParser_trimLeadingNewlinesShiftsSpanIndicesSafely() {
        val raw = "\n\n\n[b]加粗词[/b]普通\n\n"
        val blocks = BbCodeParser.parse(raw)
        assertEquals(1, blocks.size)
        val rich = blocks[0] as BbBlock.Rich
        assertEquals("加粗词普通", rich.text)
        val bold = rich.spans.first { it.type == BbSpanType.BOLD }
        assertEquals(0, bold.start)
        assertEquals(3, bold.end)
    }

    @Test
    fun topic_decodesMiscByteAndTypeFlags() {
        // bytes: [1, 0, 0, 0, (1 | 32 = 33 -> red + bold)]
        val encoded = Base64.getEncoder().encodeToString(byteArrayOf(1, 0, 0, 0, 33))
        val topic = Topic(
            tid = 1,
            subject = "测试",
            typeFlags = Topic.MASK_TYPE_LOCK or Topic.MASK_TYPE_ATTACHMENT or Topic.MASK_TYPE_ASSEMBLE,
            topicMisc = encoded,
        )
        assertTrue(topic.isLocked)
        assertTrue(topic.effectiveHasAttachment)
        assertTrue(topic.isAssemble)
        assertEquals("red|B", topic.effectiveTitleFont)
    }

    @Test
    fun htmlTopicParser_resolvesCommentAuthorsAndGroups() {
        val html = """
            <html><body>
            <div id="postsubject0">主楼标题</div>
            <div id="postcontent0">主楼正文</div>
            <div id="comment_for_123456">
              <div id="postcomment_9001">一条贴条</div>
              <div id="commentInfo_9001"><span title="reply time">2026-12-15 10:00</span></div>
              <div id="commentposterinfo_9001">评论者</div>
            </div>
            <div id="postsign0"></div>
            <script>
            commonui.userInfo.setAll({
              "__GROUPS": {"1":{"0":"管理员"}},
              "10001": {"username":"楼主君","avatar":"av_a.jpg","groupid":1},
              "10002": {"username":"回复者","avatar":"http://img.ngacn.cc/attachments/mon_1/a.png"}
            });
            var __PAGE = {1:1, 2:1, 3:20};
            commonui.postArg.proc('0','x','y','postcontent0','a','b','c','d','e','f','123456','0','g','10001','1700000000','0,0,0');
            commonui.postArg.proc('_9001','x','y','postcontent0','a','b','c','d','e','f','9001','1','g','10002','1700000200','0,1,0');
            </script>
            </body></html>
        """.trimIndent()
        val data = NgaHtmlTopicParser.parseTopicHtml(html, tid = 100)!!
        assertEquals("管理员", data.groupList["1"])
        val comments = data.replies.first().comments
        assertEquals(1, comments.size)
        assertEquals("回复者", comments[0].authorName)
        assertEquals("https://img.nga.cn/attachments/mon_1/a.png", comments[0].authorAvatar)
    }

    @Test
    fun downloadMirrorAndUpdateVersionCheck_workCaseInsensitively() {
        assertEquals(DownloadMirror.DIRECT, DownloadMirror.fromName("direct"))
        assertEquals(DownloadMirror.DIRECT, DownloadMirror.fromName("DIRECT"))
        assertEquals(DownloadMirror.GHFAST, DownloadMirror.fromName("ghFast"))
        assertEquals(DownloadMirror.GHIPROXY, DownloadMirror.fromName("ghProxy"))
        assertEquals(DownloadMirror.GHFAST, DownloadMirror.fromName("unknown"))
        assertTrue(UpdateRepository.isNewerVersion("v2.0.5", "2.0.4"))
        assertFalse(UpdateRepository.isNewerVersion("v2.0.4", "2.0.4"))
    }
}
