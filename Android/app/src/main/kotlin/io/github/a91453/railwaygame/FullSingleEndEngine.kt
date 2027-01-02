package io.github.a91453.railwaygame

/*
 * Decision 2152 (Android port of decision 1911): holding a service before a
 * single-track terminal section whose end platforms and intermediate loops are
 * already full, a 1:1 port of `Sources/GameCore/Railway/FullSingleEnd.swift`
 * over plain values.
 *
 * With block sections enabled, when a double-track line with runs ends in
 * single track, a service setting off toward that end within
 * [FullSingleEndEngine.SET_OFF_REACH] of the single track waits if the trains
 * at the end, bound for it, or running beyond its current stop leave no track
 * for it at the end or at any intermediate passing loop.
 *
 * GameCore stays the sole authority for a running game. Whole numbers only;
 * where Swift traps on 64-bit overflow this throws [ArithmeticException].
 * Change iOS first: tests lock the Swift source.
 */

/** Execution phase of a train (`TrainExecution`). */
internal sealed interface FullSingleExecution {
    data class WaitingAtStop(val stop: Int, val cycle: Long) : FullSingleExecution

    data class TravellingToStop(val stop: Int, val cycle: Long) : FullSingleExecution
}

/** One entry of a train's timetable (`ScheduledStop`, station field). */
internal data class FullSingleStop(val station: Long)

/** Movement edges of a train (`TrainMovement.edges`). */
internal data class FullSingleMovement(val edges: List<Long> = emptyList())

/** A train snapshot as read by full-single-end rules (`Train`). */
internal data class FullSingleTrain(
    val id: Long,
    val length: Long,
    val isPlaced: Boolean,
    val isDeadheading: Boolean = false,
    val execution: FullSingleExecution? = null,
    val movement: FullSingleMovement = FullSingleMovement(),
    val timetable: List<FullSingleStop> = emptyList(),
)

/** A service line snapshot as read by full-single-end rules (`ServiceLine`). */
internal data class FullSingleLine(
    val id: Long,
    val stops: List<Long>,
    val trains: List<Long> = emptyList(),
    val patternTrains: List<List<Long>> = emptyList(),
    val hasRuns: Boolean = false,
    val isRing: Boolean = false,
    /** Precomputed `GameWorld.singleHops(of:memo:)`, one entry per hop between consecutive stops. */
    val singleHops: List<Boolean> = emptyList(),
) {
    fun containsTrain(trainId: Long): Boolean = trainId in trains || patternTrains.any { trainId in it }
}

/** World snapshot read by full-single-end rules (`GameWorld`). */
internal data class FullSingleWorld(
    val blockSections: Boolean,
    val trains: List<FullSingleTrain>,
    val lines: List<FullSingleLine> = emptyList(),
    /** Bridge edges of the track graph (`GameWorld.singleTrack(memo:)`). */
    val singleTrackEdges: Set<Long> = emptySet(),
) {
    fun assignedLine(trainId: Long): FullSingleLine? = lines.firstOrNull { it.containsTrain(trainId) }
}

/** External station, berth and body queries evaluated by GameCore. */
internal interface FullSingleOps {
    /** `stationsStoppedAt(by: id)`. */
    fun stationsStoppedAt(trainId: Long): List<Long>

    /** `isSingleLine(line, length: length, memo:)`. */
    fun isSingleLine(line: FullSingleLine, length: Long): Boolean

    /** `berths(of: station, length: length).map(\.traversal.edge)`. */
    fun berthEdges(station: Long, length: Long): List<Long>

    /** `bodyStretches(of: train)`. */
    fun bodyStretches(train: FullSingleTrain): List<BlockSectionsStretch>
}

/** Full single-track terminal hold rules (decision 1911). */
internal object FullSingleEndEngine {
    /** How far ahead single track must start for the hold to apply: 28 km (`GameWorld.setOffReach`). */
    const val SET_OFF_REACH: Long = ApproachLockingEngine.SET_OFF_REACH

    /** Minimum contiguous single track length counting as single track: 1 km (`GameWorld.singleHopTrack`). */
    const val SINGLE_HOP_TRACK: Long = 1_000L * 64L

    /**
     * Decision 1911: with block sections on, returns the train at or bound for
     * the single-track end that keeps [candidate] from setting off along
     * [stretches], or `null` when [candidate] may go
     * (`GameWorld.trainFillingTheEnd(of:along:memo:)`).
     */
    fun trainFillingTheEnd(
        world: FullSingleWorld,
        candidate: FullSingleTrain,
        stretches: List<BlockSectionsStretch>,
        ops: FullSingleOps,
    ): Long? {
        if (!world.blockSections) return null
        val exec = candidate.execution as? FullSingleExecution.TravellingToStop ?: return null
        if (exec.stop !in candidate.timetable.indices) return null
        if (candidate.isDeadheading) return null
        val line = world.assignedLine(candidate.id) ?: return null
        if (!line.hasRuns || line.isRing || line.stops.size <= 2) return null
        val hereId = ops.stationsStoppedAt(candidate.id).firstOrNull() ?: return null
        val here = line.stops.indexOf(hereId)
        if (here < 0) return null
        val call = line.stops.indexOf(candidate.timetable[exec.stop].station)
        if (call < 0 || call == here) return null
        val lastStation = candidate.timetable.lastOrNull()?.station ?: return null
        val last = line.stops.indexOf(lastStation)
        if (last < 0) return null
        val step = if (call > here) 1 else -1
        val end = if (step > 0) line.stops.size - 1 else 0
        if ((last - here) * step <= 0) return null
        // Where the single track that reaches the end begins.
        val single = line.singleHops
        var begins = end
        while (begins != here && single[minOf(begins, begins - step)]) {
            begins -= step
        }
        if (begins == end || (call - begins) * step < 0 || ops.isSingleLine(line, candidate.length)) return null
        val near = distanceToSingleTrack(stretches, world.singleTrackEdges) ?: return null
        if (near > SET_OFF_REACH) return null

        fun tracks(place: Int): Set<Long> = ops.berthEdges(line.stops[place], candidate.length).toSet()

        val platforms = tracks(end)
        if (platforms.isEmpty()) return null
        var waiting = 0
        var place = call
        while (if (step > 0) place < end else place > end) {
            waiting += maxOf(0, tracks(place).size - 1)
            place += step
        }

        var standing: Long? = null
        var coming: Long? = null
        var ahead = 0
        for (other in world.trains) {
            if (other.id == candidate.id || !other.isPlaced) continue
            val berth = if (other.execution != null) other.movement.edges.lastOrNull() else null
            if (berth != null && berth in platforms) {
                coming = coming ?: other.id
                ahead += 1
            } else if (ops.bodyStretches(other).any { it.traversal.edge in platforms }) {
                standing = standing ?: other.id
                ahead += 1
            } else if (goesOn(world, other, beyond = here, by = step, of = line, ops = ops)) {
                ahead += 1
            }
        }
        val first = standing ?: coming ?: return null
        if (ahead + 1 <= platforms.size + waiting) return null
        return first
    }

    /**
     * Distance along [stretches] to the start of the first contiguous single-track
     * piece strictly longer than [SINGLE_HOP_TRACK], or `null` when none exists
     * (`GameWorld.distanceToSingleTrack(along:memo:)`).
     */
    fun distanceToSingleTrack(stretches: List<BlockSectionsStretch>, singleTrackEdges: Set<Long>): Long? {
        var way = 0L
        var piece = 0L
        for (stretch in stretches) {
            val length = Math.subtractExact(stretch.to, stretch.from)
            way = Math.addExact(way, length)
            piece = if (stretch.traversal.edge in singleTrackEdges) Math.addExact(piece, length) else 0L
            if (piece > SINGLE_HOP_TRACK) return Math.subtractExact(way, piece)
        }
        return null
    }

    /**
     * Whether [train] of [line] runs along it by [by] (+1 or -1) with its next
     * call beyond stop index [beyond], and does not stand aside at a loop no
     * nearer the end (decision 2565: it comes after the train that asks)
     * (`GameWorld.goesOn(_:beyond:by:of:memo:)`).
     */
    fun goesOn(
        world: FullSingleWorld,
        train: FullSingleTrain,
        beyond: Int,
        by: Int,
        of: FullSingleLine,
        ops: FullSingleOps,
    ): Boolean {
        val call: Int
        val isWaiting: Boolean
        when (val exec = train.execution) {
            is FullSingleExecution.TravellingToStop -> {
                if (train.movement.edges.isEmpty()) {
                    val aside = ops.stationsStoppedAt(train.id).firstNotNullOfOrNull { stop -> of.stops.indexOf(stop).takeIf { it >= 0 } }
                    if (aside != null && (aside - beyond) * by <= 0) return false
                }
                call = exec.stop
                isWaiting = false
            }
            is FullSingleExecution.WaitingAtStop -> {
                call = exec.stop
                isWaiting = true
            }
            null -> return false
        }

        fun place(stop: Int): Int? =
            if (stop in train.timetable.indices) {
                of.stops.indexOf(train.timetable[stop].station).takeIf { it >= 0 }
            } else {
                null
            }

        val at = place(call) ?: return false
        if ((at - beyond) * by <= 0) return false
        if (world.assignedLine(train.id)?.id != of.id) return false
        if (isWaiting) {
            val last = place(train.timetable.size - 1) ?: return false
            return (last - at) * by > 0
        }
        val next = place(call + 1)
        if (next != null) return (next - at) * by > 0
        val previous = place(call - 1) ?: return false
        return (at - previous) * by > 0
    }
}
