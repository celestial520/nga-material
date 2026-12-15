package com.nga.material.nga_material

import com.nga.material.nga_material.core.nga.VoteParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VoteParserTest {

    @Test
    fun parse_readsOptionsStatsAndMetadata() {
        val raw = "1~选项A~2~选项B~max_select~2~type~1~end~1800000000~opt~0~done~0~_1~3,0,5~_2~7,0,9"
        val data = VoteParser.parse(raw)
        assertNotNull(data)
        data!!
        assertEquals(2, data.options.size)
        assertEquals("1", data.options[0].id)
        assertEquals("选项A", data.options[0].title)
        assertEquals(3, data.options[0].votes)
        assertEquals(5, data.options[0].voterCount)
        assertEquals(7, data.options[1].votes)
        assertEquals(9, data.options[1].voterCount)
        assertEquals(2, data.maxSelect)
        assertEquals(1, data.type)
        assertEquals(1800000000L, data.end)
        assertTrue(data.isMultiSelect)
        assertFalse(data.done)
        assertEquals(10, data.totalVotes)
        assertEquals(9, data.totalVoters)
    }

    @Test
    fun percentOf_usesOneDecimalFloor() {
        val data = VoteParser.parse("1~A~2~B~_1~1,0,1~_2~2,0,2")!!
        assertEquals(33.3, data.percentOf(data.options[0]), 0.0001)
        assertEquals(66.6, data.percentOf(data.options[1]), 0.0001)
    }

    @Test
    fun percentOf_zeroWhenNoVotes() {
        val data = VoteParser.parse("1~A~2~B")!!
        assertEquals(0, data.totalVotes)
        assertEquals(0.0, data.percentOf(data.options[0]), 0.0001)
    }

    @Test
    fun parse_handlesStatsBeforeTitles() {
        val raw = "_1~5,0,2~_2~5,0,3~1~标题一~2~标题二~max_select~2"
        val data = VoteParser.parse(raw)!!
        assertEquals(2, data.options.size)
        assertEquals("标题一", data.options[0].title)
        assertEquals(5, data.options[0].votes)
        assertEquals("标题二", data.options[1].title)
        assertEquals(5, data.options[1].votes)
        assertEquals(10, data.totalVotes)
        assertEquals(3, data.totalVoters)
    }

    @Test
    fun parse_returnsNullForMalformedOrEmpty() {
        assertNull(VoteParser.parse(null))
        assertNull(VoteParser.parse(""))
        assertNull(VoteParser.parse("abc"))
        assertNull(VoteParser.parse("max_select~2~type~1"))
        val statOnly = VoteParser.parse("_1~1,0,1")
        assertNotNull(statOnly)
        assertEquals(1, statOnly!!.options.size)
        assertEquals("", statOnly.options[0].title)
    }

    @Test
    fun mergeVotes_incrementsOnlyVotedOptions() {
        val raw = "1~A~2~B~_1~3,0,5~_2~7,0,9"
        val merged = VoteParser.mergeVotes(raw, listOf("1"))
        val data = VoteParser.parse(merged)!!
        assertEquals(4, data.options[0].votes)
        assertEquals(10, data.options[0].voterCount)
        assertEquals(7, data.options[1].votes)
        assertEquals(9, data.options[1].voterCount)
        assertEquals(11, data.totalVotes)
    }

    @Test
    fun mergeVotes_appendsMissingStatEntry() {
        val merged = VoteParser.mergeVotes("1~A~2~B", listOf("2"))
        assertEquals("1~A~2~B~_2~1,0,1", merged)
    }

    @Test
    fun mergeVotes_returnsOriginalWhenNothingToDo() {
        val raw = "1~A~2~B"
        assertEquals(raw, VoteParser.mergeVotes(raw, emptyList()))
        assertEquals("", VoteParser.mergeVotes(null, listOf("1")))
    }
}
