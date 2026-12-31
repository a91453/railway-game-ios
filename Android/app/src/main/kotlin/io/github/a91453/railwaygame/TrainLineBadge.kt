package io.github.a91453.railwaygame

import kotlin.math.abs

/**
 * Decision 1421: a train's badge names the line it really runs on. What
 * GameCore says of a train's line comes from [GameCoreNative.trainFollow]
 * (asked by the train's number) and from a station's arrivals; the list of
 * trains on the track ([GameCoreNative.trains3d]) does not carry it. Where
 * no line is known the badge is the train's own number, never a line's name
 * made up from it.
 */

/** A line's code as a badge shows it; a line without one shows the app's ([LineBadge]), else its own number. */
internal fun lineCodeLabel(line: LineSummary): String =
    line.code.ifBlank { line.automaticCode ?: "L${line.id}" }

/**
 * Decision 1907 (iOS decision 1903, `LineBadge`): the codes the app itself
 * gives lines the player gave none. Only Taiwan High Speed Rail has one.
 */
internal object LineBadge {
    /** "THSR" is longer than the three letters a line's code holds. */
    const val TAIWAN_HIGH_SPEED_CODE = "HSR"

    /** The operator's orange, which a high-speed line laid as Taiwan High Speed Rail has. */
    const val TAIWAN_HIGH_SPEED_RGB = 0xDB5009

    /** The app's own colours of the lines the player gave none, as iOS's `LineBadge.automaticColors`. */
    val AUTOMATIC_COLORS = listOf(0x1273E0, 0x219E5C, 0xE08514, 0x7A47D1, 0x0D99B8, 0xD93D3D)

    /** [rgb] where it is a colour, else the app's own for the line of ID [id]. */
    fun colorOf(id: Long, rgb: Int): Int =
        if (rgb in 0..0xFFFFFF) rgb else AUTOMATIC_COLORS[abs(id % AUTOMATIC_COLORS.size).toInt()]

    /**
     * [lines] with [LineSummary.automaticCode] set: the first high-speed line
     * of the operator's colour and no code of its own, unless another line's
     * own code is [TAIWAN_HIGH_SPEED_CODE], so no two lines are given the same.
     */
    fun withAutomaticCodes(lines: List<LineSummary>): List<LineSummary> {
        if (lines.any { it.code == TAIWAN_HIGH_SPEED_CODE }) return lines
        val at = lines.indexOfFirst { it.isHighSpeed && it.colorRgb == TAIWAN_HIGH_SPEED_RGB && it.code.isBlank() }
        if (at < 0) return lines
        return lines.mapIndexed { i, line -> if (i == at) line.copy(automaticCode = TAIWAN_HIGH_SPEED_CODE) else line }
    }
}

/** What a train's badge says. */
internal sealed interface TrainBadge {
    val label: String

    /** The line the train runs on: its code and its colour ([colorRgb], `null` for a line with none). */
    data class OnLine(val lineIndex: Int, override val label: String, val colorRgb: Int?) : TrainBadge

    /** No line is known for the train (it has none, or none was told yet): its own number. */
    data class OwnNumber(val trainId: Long) : TrainBadge {
        override val label: String get() = "T$trainId"
    }
}

internal object TrainLineBadgeResolver {
    /** GameCore's line index of a train on no line. */
    const val NO_LINE = -1

    /**
     * The line index GameCore gave for train [trainId], `null` when none was
     * told: from [followed] when it is that very train (read each tick), else
     * from [trainLines] ([TrainLineDirectory]). Another train's [followed]
     * state is never used.
     */
    fun lineIndexOf(trainId: Long, followed: TrainFollowState?, trainLines: Map<Long, Int>): Int? =
        if (followed != null && followed.trainId == trainId) followed.lineIndex else trainLines[trainId]

    /**
     * Train [trainId]'s badge: line [lineIndex] of [lines] when there is such
     * a line, else the train's own number (no line known, a train on no
     * line, or an index the line list does not have).
     */
    fun resolve(trainId: Long, lineIndex: Int?, lines: List<LineSummary>): TrainBadge {
        if (lineIndex == null || lineIndex < 0) return TrainBadge.OwnNumber(trainId)
        val line = lines.getOrNull(lineIndex)?.takeIf { it.index == lineIndex }
            ?: lines.firstOrNull { it.index == lineIndex }
            ?: return TrainBadge.OwnNumber(trainId)
        return TrainBadge.OnLine(lineIndex, lineCodeLabel(line), line.colorRgb.takeIf { it >= 0 })
    }
}

/**
 * Which line each train on the track runs on, asked of GameCore by the
 * train's number a few trains at a time: [newPerPass] trains not asked yet,
 * and [refreshPerPass] of the others in turn (a train's line can change),
 * so a pass costs the same however many trains there are. A train that left
 * the track is forgotten. One thread uses it (the GameCore thread); the
 * screen reads [snapshot]s.
 */
internal class TrainLineDirectory(
    private val newPerPass: Int = 128,
    private val refreshPerPass: Int = 32,
) {
    private val lineOf = HashMap<Long, Int>()
    private var refreshFrom = 0

    /** Another world: nothing known of its trains. `true` when something was forgotten. */
    fun clear(): Boolean {
        refreshFrom = 0
        if (lineOf.isEmpty()) return false
        lineOf.clear()
        return true
    }

    /**
     * One pass over the first [count] trains of [trains3d]. [lineIndexOfTrain]
     * is GameCore's answer for a train's number: its line's index,
     * [TrainLineBadgeResolver.NO_LINE] for a train on no line, `null` when
     * the train is not on the track. `true` when what is known changed.
     */
    fun update(trains3d: FloatArray, count: Int, lineIndexOfTrain: (Long) -> Int?): Boolean {
        val rows = minOf(count, trains3d.size / GameCoreNative.TRAIN_3D_STRIDE).coerceAtLeast(0)
        var changed = false
        val onTrack = HashSet<Long>(rows * 2)
        for (row in 0 until rows) onTrack.add(trainIdAt(trains3d, row))
        if (lineOf.keys.retainAll(onTrack)) changed = true
        if (rows == 0) return changed

        var asked = 0
        val askedNow = HashSet<Long>()
        for (row in 0 until rows) {
            if (asked >= newPerPass) break
            val id = trainIdAt(trains3d, row)
            if (lineOf.containsKey(id)) continue
            asked += 1
            val line = lineIndexOfTrain(id) ?: continue
            lineOf[id] = line
            askedNow.add(id)
            changed = true
        }

        var refreshed = 0
        var row = refreshFrom % rows
        var looked = 0
        while (refreshed < refreshPerPass && looked < rows) {
            val id = trainIdAt(trains3d, row)
            val known = lineOf[id]
            // Not the ones asked a moment ago in this very pass.
            if (known != null && id !in askedNow) {
                refreshed += 1
                val line = lineIndexOfTrain(id)
                if (line == null) {
                    lineOf.remove(id)
                    changed = true
                } else if (line != known) {
                    lineOf[id] = line
                    changed = true
                }
            }
            row = (row + 1) % rows
            looked += 1
        }
        refreshFrom = row
        return changed
    }

    /** What is known now, for another thread to read. */
    fun snapshot(): Map<Long, Int> = HashMap(lineOf)
}
