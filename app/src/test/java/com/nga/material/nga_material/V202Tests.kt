package com.nga.material.nga_material

import com.nga.material.nga_material.core.runCatchingCancellable
import com.nga.material.nga_material.core.nga.BbCodeParser
import com.nga.material.nga_material.core.nga.EmoticonRepository
import kotlinx.coroutines.CancellationException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class V202Tests {

    @Test
    fun cleanCommentContent_stripsReplyToHeaderAndBr() {
        val raw = "[b]Reply to [tid=43661042]Topic[/tid] Post by [uid=11222313]sepline[/uid] (2025-03-28 08:13)[/b]<br/><br/>起个中文名字吧"
        assertEquals("起个中文名字吧", BbCodeParser.cleanCommentContent(raw))
    }

    @Test
    fun findByCode_resolvesAcPantingToOfficialUrl() {
        val emo = EmoticonRepository.findByCode("[s:ac:喘]")
        assertNotNull(emo)
        assertTrue(emo!!.url.endsWith("https://img4.nga.cn/ngabbs/post/smile/ac17.png"))
    }

    @Test(expected = CancellationException::class)
    fun runCatchingCancellable_rethrowsCancellationException() {
        runCatchingCancellable { throw CancellationException("cancel") }
    }
}
