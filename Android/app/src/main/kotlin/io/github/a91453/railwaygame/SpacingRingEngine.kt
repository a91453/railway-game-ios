package io.github.a91453.railwaygame

/*
 * Decision 2152 (Android port of decision 805): detecting and breaking wait
 * rings under non-traffic-control run spacing, a 1:1 port of
 * `Sources/GameCore/Railway/SpacingRing.swift` over plain values.
 *
 * With traffic control off and at least one line running real timetables,
 * trains that stand with zero clearance form a directed hold graph (out-degree
 * at most 1). Any directed cycle is a ring, canonicalised from its lowest train
 * ID and ordered by that ID. Each minute, one train per ring whose hold is an
 * order-only rule (PASSING first, then ONCOMING_NEARER, lowest ID first) is
 * allowed to proceed if waiving its holder yields positive clearance within its
 * minute reach. All trains in rings plus those transitively held behind them
 * are reported by [SpacingRingEngine.spacingDeadlock].
 *
 * GameCore stays the sole authority for a running game. Whole numbers only;
 * no floating point. Change iOS first: tests lock the Swift source.
 */

/** Why a train of a line with real runs is held with traffic control off (`SpacingHold`). */
internal enum class SpacingRingHold {
    /** Behind the tail of a train ahead going the same way. */
    BEHIND,

    /** Leaving its platform, letting a faster train behind pass first. */
    PASSING,

    /** Short of track a train coming the other way is already on. */
    ONCOMING_ON_TRACK,

    /** Short of track a train coming the other way is nearer to; neither is on it. */
    ONCOMING_NEARER,
    ;

    /** Whether this hold is purely an order of going (`SpacingHold.isOrderOnly`). */
    val isOrderOnly: Boolean get() = this == PASSING || this == ONCOMING_NEARER
}

/** Who holds a standing train and why (`(by: TrainID, why: SpacingHold)`). */
internal data class SpacingRingStand(
    val by: Long,
    val why: SpacingRingHold,
)

/** Result of `GameWorld.heldUp(_:within:near:ways:waiving:)`. */
internal data class SpacingRingHeldUp(
    val clear: Long,
    val by: Long,
    val why: SpacingRingHold,
)

/** Execution phase of a train (`TrainExecution`). */
internal sealed interface SpacingRingExecution {
    data class WaitingAtStop(val stop: Int, val cycle: Long) : SpacingRingExecution

    data class TravellingToStop(val stop: Int, val cycle: Long) : SpacingRingExecution
}

/** A train snapshot as read by spacing-ring rules (`Train`). */
internal data class SpacingRingTrain(
    val id: Long,
    val isPlaced: Boolean,
    val movementRate: Long,
    val execution: SpacingRingExecution? = null,
)

/** World snapshot read by spacing-ring rules (`GameWorld`). */
internal data class SpacingRingWorld(
    val isTrafficControlEnabled: Boolean,
    /** Whether `lines.contains { !$0.runs.isEmpty }`. */
    val hasLineWithRuns: Boolean,
    val trains: List<SpacingRingTrain>,
) {
    /** `GameWorld.spacingApplies`. */
    val spacingApplies: Boolean get() = !isTrafficControlEnabled && hasLineWithRuns

    fun train(id: Long): SpacingRingTrain? = trains.firstOrNull { it.id == id }
}

/** External spacing clearance query (`GameWorld.heldUp(_:within:near:ways:waiving:)`). */
internal interface SpacingRingOps {
    fun heldUp(train: SpacingRingTrain, within: Long, waiving: Long? = null): SpacingRingHeldUp?
}

/** Spacing wait-ring detection, release selection and deadlock queries (decision 805). */
internal object SpacingRingEngine {
    /**
     * Decision 805: travelling placed trains with positive rate standing at
     * zero clearance, each mapped to its holder and reason
     * (`GameWorld.spacingStands(near:ways:)`).
     */
    fun spacingStands(world: SpacingRingWorld, ops: SpacingRingOps): Map<Long, SpacingRingStand> {
        if (!world.spacingApplies) return emptyMap()
        val stands = LinkedHashMap<Long, SpacingRingStand>()
        for (train in world.trains) {
            if (!train.isPlaced || train.movementRate <= 0L) continue
            if (train.execution !is SpacingRingExecution.TravellingToStop) continue
            val held = ops.heldUp(train, within = 1L, waiving = null) ?: continue
            if (held.clear != 0L) continue
            stands[train.id] = SpacingRingStand(held.by, held.why)
        }
        return stands
    }

    /**
     * Decision 805: directed cycles in [stands], each rotated to start at its
     * lowest train ID, sorted by that lowest train ID
     * (`GameWorld.spacingRings(in:)`).
     */
    fun spacingRings(stands: Map<Long, SpacingRingStand>): List<List<Long>> {
        val rings = ArrayList<List<Long>>()
        val seen = HashSet<Long>()
        for (start in stands.keys.sorted()) {
            if (start in seen) continue
            val walk = ArrayList<Long>()
            var at = start
            while (stands[at] != null && at !in seen) {
                seen.add(at)
                walk.add(at)
                at = stands.getValue(at).by
            }
            val first = walk.indexOf(at)
            if (first < 0) continue
            val ring = walk.subList(first, walk.size)
            var lowest = 0
            for (i in 1 until ring.size) {
                if (ring[i] < ring[lowest]) lowest = i
            }
            val rotated = ArrayList<Long>(ring.size)
            for (i in lowest until ring.size) rotated.add(ring[i])
            for (i in 0 until lowest) rotated.add(ring[i])
            rings.add(rotated)
        }
        rings.sortBy { it[0] }
        return rings
    }

    /**
     * Decision 805: chooses at most one train per ring in [stands] whose turn
     * holder is waived for this minute, preferring [SpacingRingHold.PASSING]
     * (ascending ID) then [SpacingRingHold.ONCOMING_NEARER] (ascending ID),
     * provided its [reach] is positive and waiving its holder leaves positive
     * clearance (`GameWorld.releasesFromRings(_:near:ways:reach:)`).
     */
    fun releasesFromRings(
        world: SpacingRingWorld,
        stands: Map<Long, SpacingRingStand>,
        ops: SpacingRingOps,
        reach: (SpacingRingTrain) -> Long,
    ): Map<Long, Long> {
        if (stands.size <= 1) return emptyMap()
        val waived = LinkedHashMap<Long, Long>()
        for (ring in spacingRings(stands)) {
            val passing = ring.filter { stands[it]?.why == SpacingRingHold.PASSING }.sorted()
            val oncomingNearer = ring.filter { stands[it]?.why == SpacingRingHold.ONCOMING_NEARER }.sorted()
            val order = passing + oncomingNearer
            for (id in order) {
                val train = world.train(id) ?: continue
                val holder = stands[id]?.by ?: continue
                val far = reach(train)
                if (far <= 0L) continue
                val held = ops.heldUp(train, within = far, waiving = holder)
                if (held != null && held.clear <= 0L) continue
                waived[id] = holder
                break
            }
        }
        return waived
    }

    /**
     * Decision 805: trains stuck in rings or transitively held behind any train
     * in a ring, mapped to their holder (`GameWorld.spacingDeadlock()`).
     */
    fun spacingDeadlock(world: SpacingRingWorld, ops: SpacingRingOps): Map<Long, Long> {
        if (!world.spacingApplies) return emptyMap()
        val stands = spacingStands(world, ops)
        val stuck = HashSet<Long>()
        for (ring in spacingRings(stands)) {
            stuck.addAll(ring)
        }
        if (stuck.isEmpty()) return emptyMap()
        var grew = true
        while (grew) {
            grew = false
            for ((id, hold) in stands) {
                if (id !in stuck && hold.by in stuck) {
                    stuck.add(id)
                    grew = true
                }
            }
        }
        val result = LinkedHashMap<Long, Long>(stuck.size)
        for (id in stuck) {
            result[id] = stands.getValue(id).by
        }
        return result
    }
}
