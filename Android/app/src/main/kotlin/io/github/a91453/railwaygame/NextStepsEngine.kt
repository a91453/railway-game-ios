package io.github.a91453.railwaygame

import kotlin.math.max
import kotlin.math.min

/*
 * Decision 2223: a managed game's next steps, iOS's `NextSteps.swift` (decision
 * 292): what a railway is made of, a line, a day that pays, a second line, a
 * second train and a station two lines share. Nothing is paid for them, every
 * step is read from the world as it is, and nothing is saved. iOS's sixth, half
 * the residents reached, is not here: the C interface does not give the coverage.
 */

/** One of the next steps, in the order they are shown. */
internal enum class NextStep(val target: Long) {
    FIRST_LINE(1),

    /** A day settled at midnight with more coming in than its running costs. */
    PROFITABLE_DAY(1),
    SECOND_LINE(2),

    /** Two trains on one line. */
    SECOND_TRAIN(2),

    /** A station two lines call at, where passengers change trains. */
    TRANSFER_STATION(1),
}

/** How far one step has come. */
internal data class NextStepProgress(val step: NextStep, val value: Long) {
    val target: Long get() = step.target
    val isMet: Boolean get() = value >= target

    /** No more than the [target], for the text and the bar. */
    val shown: Long get() = min(max(value, 0), target)
    val fraction: Float get() = shown.toFloat() / target
}

internal object NextStepsEngine {
    /**
     * The steps of a managed game with [lines], freight ones not counted; `null`
     * for a game without goals, or while its [economy] is not known. [stops] are
     * each line's by its id. Of the days settled only the last is known here.
     */
    fun steps(economy: WorldEconomySummary?, lines: List<LineSummary>, stops: Map<Long, MiniMapLineStops>): List<NextStepProgress>? {
        if (economy == null || !economy.managementMode) return null
        val passenger = lines.filter { !it.isFreight }
        val linesAt = HashMap<Int, Int>()
        for (line in passenger) stops[line.id]?.stationIndices.orEmpty().toSet().forEach { linesAt.merge(it, 1, Int::plus) }
        return NextStep.entries.map { step ->
            NextStepProgress(
                step,
                when (step) {
                    NextStep.FIRST_LINE, NextStep.SECOND_LINE -> passenger.size.toLong()
                    NextStep.PROFITABLE_DAY -> if (economy.yesterdayNetCents > 0) 1 else 0
                    NextStep.SECOND_TRAIN -> passenger.maxOfOrNull { it.assignedTrains.toLong() } ?: 0
                    NextStep.TRANSFER_STATION -> if (linesAt.values.any { it >= 2 }) 1 else 0
                },
            )
        }
    }
}
