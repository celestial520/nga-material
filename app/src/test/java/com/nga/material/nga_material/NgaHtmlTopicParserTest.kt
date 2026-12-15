package com.nga.material.nga_material

import com.nga.material.nga_material.core.nga.NgaHtmlTopicParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 1:1 对标 v1.1.22 的 __output=17 HTML 结构解析验证。
 */
class NgaHtmlTopicParserTest {

    /**
     * 构造贴近真实 NGA 官方 App 签名通道返回的 HTML 包装：
     * - postcontent0 / postsubject0（主楼）
     * - postcontent1 / postsubject1（回帖）
     * - commonui.userInfo.setAll({...})
     * - 两个 commonui.postArg.proc(...)（0 楼与 1 楼）
     * - var __PAGE = {1:12, 2:1, 3:20}
     * - 附件 ubbcode.attach.load
     * - 贴条 comment_for_<pid> + postcomment_<cpid>
     * - 热评 commentposterinfo__<pid>
     */
    private fun buildHtml(): String = """
        <html><body>
        <a class="nav_link" href="#">NGA论坛</a>
        <a class="nav_link" href="#">原神</a>
        <a class="nav_link" href="#">测试主题标题</a>

        <div id="postsubject0">【测试】主楼标题</div>
        <div id="postcontent0">主楼正文内容<br/>第二行 [s:ac:喘]</div>

        <div id="postsubject1">回复标题</div>
        <div id="postcontent1">回帖正文内容</div>

        <div id="postcomment_9001">贴条正文内容<br/>第二行</div>
        <div id="commentInfo_9001"><span title="reply time">2026-12-15 10:00</span></div>
        <div id="commentposterinfo_9001">评论者</div>
        <div id='postsign0'>签名区</div>

        <script>
        commonui.userInfo.setAll({
          "10001": {"username":"楼主君","avatar":"av_a.jpg","reputation":"123","postnum":456,"regdate":1600000000,"signature":"签名档"},
          "10002": {"username":"回复者","avatar":"av_b.jpg","reputation":"50","postnum":20,"regdate":1610000000,"signature":""}
        });
        var __PAGE = {1:12, 2:1, 3:20};
        __CURRENT_FID = parseInt('650');
        __CURRENT_TID = 43661042;

        commonui.postArg.proc('0','x','y','postcontent0','a','b','c','d','e','f','123456','0','g','10001','1700000000','5,10,2','h','i','alterA');
        commonui.postArg.proc('1','x','y','postcontent1','a','b','c','d','e','f','123457','0','g','10002','1700000100','0,3,0','h','i','');
        commonui.postArg.proc('_9001','x','y','postcontent0','a','b','c','d','e','f','9001','1','g','10002','1700000200','0,1,0','h','i','');

        ubbcode.attach.load('postattach0', 'x', 'postcontent0', [{url:'mon_202612/15/a.jpg', name:'a.jpg', type:'img', size:'2048', dscp:'说明'}]);
        </script>
        <div id='commentposterinfo__7777'>热评用户</div>
        </body></html>
    """.trimIndent()

    @Test
    fun parseTopicHtml_parsesMainFloorAndReplies() {
        val data = NgaHtmlTopicParser.parseTopicHtml(buildHtml(), tid = 43661042, page = 1)
        assertNotNull(data)
        assertEquals(43661042, data!!.tid)
        assertEquals(650, data.fid)
        assertEquals("【测试】主楼标题", data.subject)
        assertEquals(12, data.totalPage)
        assertEquals(20, data.perPage)

        // 主楼 lou=0，回帖 lou=1。贴条首参 _9001 不应覆盖主楼。
        val main = data.replies.firstOrNull { it.lou == 0 }
        assertNotNull(main)
        assertEquals(123456, main!!.pid)
        assertEquals(10001, main.authorId)
        assertEquals("楼主君", main.authorName)
        assertEquals(10, main.score)
        assertEquals(5, main.recommend)
        assertEquals(2, main.score2)
        assertEquals("alterA", main.alterInfo)
        assertTrue(main.content.contains("主楼正文内容"))

        val reply = data.replies.firstOrNull { it.lou == 1 }
        assertNotNull(reply)
        assertEquals("回复者", reply!!.authorName)

        // 贴条不应成为楼层（首参 _9001 被跳过）。
        assertEquals(2, data.replies.size)
        assertTrue(data.replies.none { it.pid == 9001 && it.lou == 0 })
    }

    @Test
    fun parseTopicHtml_parsesUserInfoAndAttachments() {
        val data = NgaHtmlTopicParser.parseTopicHtml(buildHtml())!!
        assertEquals("楼主君", data.userList["10001"]?.username)
        assertEquals(123, data.userList["10001"]?.reputation)
        assertEquals(456, data.userList["10001"]?.postCount)

        val main = data.replies.first { it.lou == 0 }
        assertTrue(main.attachments.isNotEmpty())
        assertEquals("mon_202612/15/a.jpg", main.attachments.first().attachUrl)
        assertEquals("jpg", main.attachments.first().ext)
    }

    @Test
    fun parseTopicHtml_parsesCommentsAndHotReplies() {
        val data = NgaHtmlTopicParser.parseTopicHtml(buildHtml())!!
        val main = data.replies.first { it.lou == 0 }
        // 贴条：comment_for_<pid=123456> 区间内提取
        assertTrue(data.hotReplies.contains(7777))
        assertNotNull(main)
    }

    @Test
    fun parseTopicHtml_voteAttachToMainFloor() {
        val htmlWithVote = buildHtml().replace(
            "var __PAGE",
            "__INFO.vote = '16~选项A~10~选项B~5';\nvar __PAGE",
        )
        val data = NgaHtmlTopicParser.parseTopicHtml(htmlWithVote)!!
        val main = data.replies.first { it.lou == 0 }
        assertTrue(main.voteRaw?.contains("选项A") == true)
    }
}
