package io.github.a91453.railwaygame

import kotlin.math.roundToInt
import kotlin.math.roundToLong

/**
 * Decision 1715: the fleet overview of the train list (iOS `FleetOverviewSheet`),
 * worked out from what the screen already has each tick: the trains on the
 * track ([WorldFrame.trains3d], [GameCoreNative.TRAIN_3D_STRIDE] floats each,
 * the state at offset 5: bit 1 moving, bit 2 running empty), the line each
 * train runs on ([TrainLineBadgeResolver.lineIndexOf]) and the lines
 * ([GameSession.lines]). Pure Kotlin: no Android, no GameCore call.
 */

/** One train on the track, as the overview counts it. */
data class FleetTrain(
    val trainId: Long,
    /** The line index GameCore gave, `null` when none is known yet. */
    val lineIndex: Int?,
    /** On its way (bit 1 of the state); a train not moving is at a station or held. */
    val moving: Boolean,
    /** Running empty (bit 2 of the state). */
    val deadhead: Boolean,
)

/** One line's trains on the track. */
data class FleetLineSummary(
    val lineIndex: Int,
    val lineId: Long,
    val name: String,
    val code: String,
    /** `0xRRGGBB`, or -1 for a line with no colour. */
    val colorRgb: Int,
    val totalTrains: Int,
    val movingTrains: Int,
    val stoppedTrains: Int,
    /** The trains' numbers in track order, moving ones first: the first is the one to follow. */
    val trainIds: List<Long>,
) {
    /** Share of the line's trains that are moving, 0–100 (0 with no train). */
    val movingPercent: Int get() = FleetOverviewMath.percent(movingTrains, totalTrains)

    /** The train a tap follows: the first moving one, else the first one, `null` with none. */
    val followTargetId: Long? get() = trainIds.firstOrNull()
}

/** The whole network's fleet at one tick. */
data class FleetOverview(
    val totalTrains: Int,
    val movingTrains: Int,
    val stoppedTrains: Int,
    /** Lines with at least one train on the track. */
    val activeLines: Int,
    /** `movingTrains / totalTrains`, always in `0..1` (0 with no train). */
    val utilization: Float,
    /** Every line of the list, in its order, with or without trains. */
    val lines: List<FleetLineSummary>,
    /** Trains whose line is not known (none told yet, on no line, or a line the list lacks), moving ones first. */
    val unassignedTrainIds: List<Long>,
    /** How many of [unassignedTrainIds] are moving. */
    val unassignedMovingTrains: Int = 0,
) {
    val utilizationPercent: Int get() = (utilization * 100f).roundToInt().coerceIn(0, 100)

    companion object {
        val EMPTY = FleetOverview(0, 0, 0, 0, 0f, emptyList(), emptyList())
    }
}

object FleetOverviewMath {
    /** The filter of the train list that keeps trains of no known line. */
    const val FILTER_NO_LINE: Int = TrainLineBadgeResolver.NO_LINE

    private const val STATE_OFFSET = 5

    /** How many whole rows of [trains3d] there are among the first [count]. */
    fun rowCount(trains3d: FloatArray, count: Int): Int =
        minOf(count, trains3d.size / GameCoreNative.TRAIN_3D_STRIDE).coerceAtLeast(0)

    /** The state bits of row [row]; 0 for a value that is not a number. */
    fun stateAt(trains3d: FloatArray, row: Int): Int {
        val raw = trains3d[row * GameCoreNative.TRAIN_3D_STRIDE + STATE_OFFSET]
        return if (raw.isFinite()) raw.roundToLong().toInt() else 0
    }

    /** `moving / total` kept in `0..1`; 0 with no train, never NaN. */
    fun utilization(moving: Int, total: Int): Float {
        if (total <= 0) return 0f
        val ratio = moving.toFloat() / total.toFloat()
        return if (ratio.isFinite()) ratio.coerceIn(0f, 1f) else 0f
    }

    /** `part / total` as a whole percentage, 0–100. */
    fun percent(part: Int, total: Int): Int = (utilization(part, total) * 100f).roundToInt().coerceIn(0, 100)

    /** The trains of the first [count] rows; [lineOf] answers a train's line by its number. */
    fun readTrains(trains3d: FloatArray, count: Int, lineOf: (Long) -> Int?): List<FleetTrain> {
        val rows = rowCount(trains3d, count)
        return List(rows) { row ->
            val id = trainIdAt(trains3d, row)
            val state = stateAt(trains3d, row)
            FleetTrain(
                trainId = id,
                lineIndex = lineOf(id)?.takeIf { it >= 0 },
                moving = (state and 1) != 0,
                deadhead = (state and 2) != 0,
            )
        }
    }

    /** The overview of [trains] over [lines]: a train on a line the list does not have counts as unassigned. */
    fun summarize(lines: List<LineSummary>, trains: List<FleetTrain>): FleetOverview {
        if (lines.isEmpty() && trains.isEmpty()) return FleetOverview.EMPTY
        val known = HashSet<Int>(lines.size * 2)
        for (line in lines) known.add(line.index)
        val byLine = HashMap<Int, MutableList<FleetTrain>>()
        val unassignedMoving = ArrayList<Long>()
        val unassignedStopped = ArrayList<Long>()
        var moving = 0
        for (train in trains) {
            if (train.moving) moving += 1
            val index = train.lineIndex
            if (index == null || index !in known) {
                (if (train.moving) unassignedMoving else unassignedStopped).add(train.trainId)
            } else {
                byLine.getOrPut(index) { ArrayList() }.add(train)
            }
        }
        val seen = HashSet<Int>()
        val summaries = ArrayList<FleetLineSummary>(lines.size)
        for (line in lines) {
            // A list naming one index twice is shown once.
            if (!seen.add(line.index)) continue
            val onLine = byLine[line.index].orEmpty()
            val lineMoving = onLine.count { it.moving }
            summaries.add(
                FleetLineSummary(
                    lineIndex = line.index,
                    lineId = line.id,
                    name = line.name,
                    code = lineCodeLabel(line),
                    colorRgb = line.colorRgb,
                    totalTrains = onLine.size,
                    movingTrains = lineMoving,
                    stoppedTrains = onLine.size - lineMoving,
                    trainIds = onLine.filter { it.moving }.map { it.trainId } +
                        onLine.filterNot { it.moving }.map { it.trainId },
                ),
            )
        }
        val total = trains.size
        return FleetOverview(
            totalTrains = total,
            movingTrains = moving,
            stoppedTrains = total - moving,
            activeLines = summaries.count { it.totalTrains > 0 },
            utilization = utilization(moving, total),
            lines = summaries,
            unassignedTrainIds = unassignedMoving + unassignedStopped,
            unassignedMovingTrains = unassignedMoving.size,
        )
    }

    /** [summarize] straight from a frame's rows. */
    fun summarize(
        lines: List<LineSummary>,
        trains3d: FloatArray,
        count: Int,
        lineOf: (Long) -> Int?,
    ): FleetOverview = summarize(lines, readTrains(trains3d, count, lineOf))

    /**
     * The rows of [trains3d] the list shows under filter [lineIndex]: every row
     * for `null`, the trains of no known line for [FILTER_NO_LINE], else the
     * trains of that line (none for a line no train runs on). With
     * [knownLines], a train on a line not in it counts as of no known line,
     * as [summarize] counts it.
     */
    fun filterRows(
        trains3d: FloatArray,
        count: Int,
        lineIndex: Int?,
        lineOf: (Long) -> Int?,
        knownLines: Set<Int>? = null,
    ): IntArray {
        val rows = rowCount(trains3d, count)
        if (lineIndex == null) return IntArray(rows) { it }
        val out = IntArray(rows)
        var kept = 0
        for (row in 0 until rows) {
            val line = lineOf(trainIdAt(trains3d, row))?.takeIf { it >= 0 }
            val unknown = line == null || (knownLines != null && line !in knownLines)
            val match = if (lineIndex < 0) unknown else line == lineIndex
            if (match) out[kept++] = row
        }
        return out.copyOf(kept)
    }
}
