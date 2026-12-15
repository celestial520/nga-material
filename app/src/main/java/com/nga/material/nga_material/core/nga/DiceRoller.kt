package com.nga.material.nga_material.core.nga

import kotlin.math.abs

/**
 * NGA `[dice]...[/dice]` 确定性骰子引擎，1:1 对齐 v1.1.22 dice_roller.dart 与网页端公式。
 */
class DiceContext(
    val authorId: Int,
    val topicId: Int,
    val postId: Int,
    val seedOffset: Int = 0,
) {
    private var rndSeed: Int? = null

    private fun ensureSeed(): Int {
        val current = rndSeed
        if (current != null && current != 0) return current
        var seed = authorId + topicId + postId
        if (topicId > 10246184 || postId > 200188932) seed += seedOffset
        if (seed == 0) seed = abs((System.currentTimeMillis() % 10000L).toInt()).coerceAtLeast(1)
        rndSeed = seed
        return seed
    }

    private fun nextSeed(): Int {
        val current = ensureSeed().toLong()
        val next = ((current * 9301L + 49297L) % 233280L).toInt()
        rndSeed = next
        return next
    }

    fun nextRoll(faces: Int): Int = ((nextSeed().toLong() * faces) / 233280L).toInt() + 1
}

data class DiceResult(
    val original: String,
    val expanded: String,
    val total: String,
)

object DiceRoller {
    private val pattern = Regex("""(\+)(\d{0,10})(?:(d)(\d{1,10}))?""", RegexOption.IGNORE_CASE)

    fun roll(expression: String, context: DiceContext): DiceResult {
        if (expression.trim().isEmpty()) {
            return DiceResult(original = expression, expanded = "", total = "ERROR")
        }
        val working = "+$expression"
        val matches = pattern.findAll(working).toList()
        val output = StringBuilder()
        var cursor = 0
        var sum = 0
        var hasError = false

        for (match in matches) {
            output.append(working, cursor, match.range.first)
            val digitsToken = match.groupValues[2]
            val hasDice = match.groupValues[3].isNotEmpty()
            val facesToken = match.groupValues[4]
            val diceCount = digitsToken.toIntOrNull() ?: if (hasDice) 1 else 0

            if (!hasDice) {
                output.append('+').append(diceCount)
                sum += diceCount
            } else {
                val faces = facesToken.toIntOrNull()
                if (faces == null || faces <= 0) {
                    hasError = true
                    output.append("+INVALID")
                } else if (diceCount > 10 || faces > 100000) {
                    hasError = true
                    output.append("+OUT OF LIMIT")
                } else {
                    for (i in 0 until diceCount) {
                        val value = context.nextRoll(faces)
                        output.append('+').append('d').append(facesToken).append('(').append(value).append(')')
                        sum += value
                    }
                }
            }
            cursor = match.range.last + 1
        }
        output.append(working, cursor, working.length)
        var expanded = output.toString()
        if (expanded.isNotEmpty()) expanded = expanded.substring(1)

        return DiceResult(
            original = expression,
            expanded = expanded,
            total = if (hasError) "ERROR" else sum.toString(),
        )
    }
}
