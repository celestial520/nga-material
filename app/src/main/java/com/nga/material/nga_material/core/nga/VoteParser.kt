package com.nga.material.nga_material.core.nga

import kotlin.math.floor

data class VoteOption(
    val id: String,
    val title: String,
    val votes: Int = 0,
    val betAmount: Int = 0,
    val voterCount: Int = 0,
)

data class VoteData(
    val options: List<VoteOption>,
    val maxSelect: Int = 1,
    val type: Int = 0,
    val end: Long = 0L,
    val opt: Int = 0,
    val done: Boolean = false,
) {
    val hasOptions: Boolean get() = options.isNotEmpty()
    val isMultiSelect: Boolean get() = maxSelect > 1
    val isClosed: Boolean get() = end > 0 && end * 1000L <= System.currentTimeMillis()
    val totalVotes: Int get() = options.sumOf { if (it.votes > 0) it.votes else 0 }
    val totalVoters: Int get() = options.maxOfOrNull { it.voterCount } ?: 0

    fun percentOf(option: VoteOption): Double {
        val total = totalVotes
        if (total <= 0) return 0.0
        return floor(option.votes.toDouble() / total * 1000.0) / 10.0
    }
}

/** NGA 投票串解码器：`键~值~键~值...`。 */
object VoteParser {
    private val optionIdRegex = Regex("^\\d+$")
    private val statKeyRegex = Regex("^_(\\d+)$")

    fun parse(raw: String?): VoteData? {
        if (raw.isNullOrBlank()) return null
        val parts = raw.split("~")
        if (parts.size < 2) return null

        val titles = LinkedHashMap<String, String>()
        val stats = LinkedHashMap<String, VoteOption>()
        var maxSelect = 1
        var type = 0
        var end = 0L
        var opt = 0
        var done = false

        var i = 0
        while (i + 1 < parts.size) {
            val key = parts[i].trim()
            val value = parts[i + 1].trim()
            if (key.isNotEmpty()) {
                if (optionIdRegex.matches(key)) {
                    titles[key] = value
                } else {
                    val statMatch = statKeyRegex.matchEntire(key)
                    if (statMatch != null) {
                        val id = statMatch.groupValues[1]
                        val nums = value.split(",")
                        val votes = nums.getOrNull(0)?.trim()?.toIntOrNull() ?: 0
                        val bet = nums.getOrNull(1)?.trim()?.toIntOrNull() ?: 0
                        val voter = nums.getOrNull(2)?.trim()?.toIntOrNull() ?: 0
                        stats[id] = VoteOption(id, titles[id] ?: "", votes, bet, voter)
                    } else {
                        when (key) {
                            "max_select" -> maxSelect = value.toIntOrNull() ?: 1
                            "type" -> type = value.toIntOrNull() ?: 0
                            "end" -> end = value.toLongOrNull() ?: 0L
                            "opt" -> opt = value.toIntOrNull() ?: 0
                            "done" -> done = value == "1" || value.equals("true", ignoreCase = true)
                        }
                    }
                }
            }
            i += 2
        }

        val options = ArrayList<VoteOption>()
        for ((id, title) in titles) {
            val stat = stats[id]
            options.add(
                VoteOption(
                    id = id,
                    title = title,
                    votes = stat?.votes ?: 0,
                    betAmount = stat?.betAmount ?: 0,
                    voterCount = stat?.voterCount ?: 0,
                )
            )
        }
        for ((id, stat) in stats) {
            if (!titles.containsKey(id)) options.add(stat)
        }
        options.sortBy { it.id.toIntOrNull() ?: 0 }

        val data = VoteData(
            options = options,
            maxSelect = if (maxSelect < 1) 1 else maxSelect,
            type = type,
            end = end,
            opt = opt,
            done = done,
        )
        return if (data.hasOptions) data else null
    }

    fun mergeVotes(raw: String?, votedIds: List<String>): String {
        if (raw.isNullOrEmpty() || votedIds.isEmpty()) return raw ?: ""
        val data = parse(raw) ?: return raw
        val parts = raw.split("~").toMutableList()
        val voted = votedIds.toSet()
        val updatedIds = HashSet<String>()
        var i = 0
        while (i + 1 < parts.size) {
            val key = parts[i].trim()
            val statMatch = statKeyRegex.matchEntire(key)
            if (statMatch != null) {
                val id = statMatch.groupValues[1]
                if (voted.contains(id)) {
                    updatedIds.add(id)
                    val nums = parts[i + 1].split(",").toMutableList()
                    val oldVotes = nums.getOrNull(0)?.trim()?.toIntOrNull() ?: 0
                    val votes = oldVotes + 1
                    if (nums.isEmpty()) {
                        parts[i + 1] = votes.toString()
                    } else {
                        nums[0] = votes.toString()
                        if (nums.size > 2) {
                            nums[2] = (data.totalVoters + 1).toString()
                        }
                        parts[i + 1] = nums.joinToString(",")
                    }
                }
            }
            i += 2
        }
        for (id in voted) {
            if (updatedIds.contains(id)) continue
            parts.add("_$id")
            parts.add("1,0,${data.totalVoters + 1}")
        }
        return parts.joinToString("~")
    }
}
