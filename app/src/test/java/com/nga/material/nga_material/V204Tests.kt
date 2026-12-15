package com.nga.material.nga_material

import com.nga.material.nga_material.core.nga.NgaJsonFix
import com.nga.material.nga_material.data.BlockInfoData
import com.nga.material.nga_material.data.parseJsonObject
import com.nga.material.nga_material.data.repositories.ForumRepository
import com.nga.material.nga_material.data.repositories.UserRepository
import com.nga.material.nga_material.ui.components.normalizeImageUrl
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * v2.0.4 全量 1:1 对标 v1.1.22 的专项回归测试。
 */
class V204Tests {

    // ---- 模块 2 Bug 1：图片 URL 规范化 ----

    @Test
    fun normalizeImageUrl_relativeMonPath_resolvesToAttachmentsCdn() {
        assertEquals(
            "https://img.nga.178.com/attachments/mon_202612/15/a.jpg",
            normalizeImageUrl("./mon_202612/15/a.jpg"),
        )
    }

    @Test
    fun normalizeImageUrl_absoluteAttachmentsPath_usesAttachmentsCdn() {
        assertEquals(
            "https://img.nga.178.com/attachments/mon_202612/15/b.png",
            normalizeImageUrl("/attachments/mon_202612/15/b.png"),
        )
    }

    @Test
    fun normalizeImageUrl_protocolRelative_becomesHttps() {
        assertEquals(
            "https://img.nga.178.com/attachments/mon_x/c.gif",
            normalizeImageUrl("//img.nga.178.com/attachments/mon_x/c.gif"),
        )
    }

    @Test
    fun normalizeImageUrl_oldDomain_isRewritten() {
        assertEquals(
            "http://img.nga.178.com/attachments/mon_x/d.jpg",
            normalizeImageUrl("http://img.ngacn.cc/attachments/mon_x/d.jpg"),
        )
    }

    // ---- 模块 2 Bug 2：云端收藏嵌套 JSON 对象解析 ----

    @Test
    fun parseCloudFavourite_nestedDataZeroObject_parsesForums() {
        val raw = """{"data":{"0":{"0":{"fid":7,"name":"\u827e\u6cfd\u62c9\u65af\u8bae\u4e8b\u5385"},"1":{"stid":-7,"name":"\u5927\u6f26\u6da1"},"2":{"fid":650,"name":"\u539f\u795e"}}}}"""
        val forums = ForumRepository.parseCloudFavouriteJson(raw)
        assertEquals(3, forums.size)
        assertEquals(7, forums[0].fid)
        assertEquals("艾泽拉斯议事厅", forums[0].name)
        assertEquals(-7, forums[1].fid)
        assertEquals(1, forums[1].type)
        assertEquals(650, forums[2].fid)
    }

    @Test
    fun parseCloudFavourite_deduplicatesByKey() {
        val raw = """{"data":{"0":{"a":{"fid":7,"name":"A"},"b":{"fid":7,"name":"A"}}}}"""
        val forums = ForumRepository.parseCloudFavouriteJson(raw)
        assertEquals(1, forums.size)
    }

    // ---- 模块 2 Bug 3：用户信息顶层 data -> "0" 解包 ----

    @Test
    fun unwrapDataObject_nestedDataZero_returnsInnerObject() {
        val root = parseJsonObject("""{"data":{"0":{"username":"\u4e3b\u697c","uid":10001}}}""")!!
        val obj = UserRepository.unwrapDataObject(root)
        assertEquals("\u4e3b\u697c", obj["username"].toString().trim('"'))
    }

    @Test
    fun unwrapDataObject_bareObject_withoutData_returnsItself() {
        val root = parseJsonObject("""{"username":"guest","uid":0}""")!!
        val obj = UserRepository.unwrapDataObject(root)
        assertEquals("guest", obj["username"].toString().trim('"'))
    }

    // ---- JSON 清洗（对标 v1.1.22 code_utils.dart） ----

    @Test
    fun ngaJsonFix_parsesUnquotedKeysAndTrailingCommas() {
        val obj = NgaJsonFix.parseCleanObject("{username:'test', uid:10001, postnum:20,}")
        assertTrue(obj != null)
        assertEquals("test", obj!!["username"].toString().trim('\'').trim('"'))
    }

    @Test
    fun ngaJsonFix_extractOuterJsonObject_handlesNoise() {
        val extracted = NgaJsonFix.extractOuterJsonObject("commonui.userInfo.setAll({\"a\":{\"x\":1},\"b\":2});")
        assertTrue(extracted.startsWith("{"))
        assertTrue(extracted.endsWith("}"))
    }

    // ---- 模块 3：云端黑名单序列化往返 ----

    @Test
    fun blockInfoData_roundTrip_preservesUsersAndWords() {
        val info = BlockInfoData(blockUserList = listOf("10001", "10002"), blockWordList = listOf("广告", "赌博"))
        val raw = info.toData()
        val restored = BlockInfoData.parse(raw)
        assertEquals(info.blockUserList, restored.blockUserList)
        assertEquals(info.blockWordList, restored.blockWordList)
    }
}
