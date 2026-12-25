package io.github.a91453.railwaygame

/*
 * Decision 2150 (Android port of decision 172): the flexible dispatch outlook
 * and deadhead distance rules of `Sources/GameCore/Railway/FlexDispatch.swift`,
 * rule for rule, over plain values.
 *
 * With flexible dispatch on, a headway line can send trains from either end
 * (or any stop on a ring), and a train standing elsewhere runs empty to the
 * nearer end first — or is reported stranded if no end can be reached.
 *
 * GameCore stays the only authority for a running game. Nothing here reads or
 * changes a world. Where Swift traps on integer overflow this throws
 * [ArithmeticException]. Change iOS first: the tests read the Swift source.
 */

/** Where a line's train will be sent out from next (`TrainDispatchPlan`, decision 172). */
internal sealed interface TrainDispatchPlan {
    /** From the line's first stop, or on a ring from the stop it stands at. */
    data object FromFirstStop : TrainDispatchPlan

    /** From the line's last stop: its trip goes back along the line first. */
    data object FromLastStop : TrainDispatchPlan

    /** Stands off the line's ends: runs empty to [to] first, then enters service. */
    data class RunsEmpty(val to: Long) : TrainDispatchPlan

    /** Cannot be sent out: not at a station or no line end is reachable. */
    data object Stranded : TrainDispatchPlan
}

/** Next dispatch outlook for one train on a line (`TrainDispatchOutlook`, decision 172). */
internal data class TrainDispatchOutlook(
    val train: Long,
    val isRunning: Boolean,
    val plan: TrainDispatchPlan,
)

/** A further service pattern on a line, as read by flexible dispatch outlook. */
internal data class FlexDispPattern(
    val calls: List<Int>,
    val trains: List<Long> = emptyList(),
)

/** A station's plan position for straight-line end proximity (`Station.point`). */
internal data class FlexDispStation(
    val id: Long,
    val x: Long,
    val y: Long,
)

/** A service line snapshot as read by flexible dispatch rules (`ServiceLine`). */
internal data class FlexDispLine(
    val id: Long,
    val stops: List<Long>,
    val trains: List<Long> = emptyList(),
    val patterns: List<FlexDispPattern> = emptyList(),
    val isRing: Boolean = false,
    val hasRuns: Boolean = false,
    val deadheadDistance: Long = 0L,
) {
    /** Every train assigned to this line (own service or any pattern), in ascending ID order. */
    val assignedTrains: List<Long>
        get() = (trains + patterns.flatMap { it.trains }).sorted()

    /** Indices into [stops] called at by [ofService] (`ServiceLine.calls(ofService:)`). */
    fun calls(ofService: Int): List<Int> =
        if (ofService == 0) stops.indices.toList() else patterns[ofService - 1].calls

    /** Service index [trainId] runs in (`ServiceLine.dispatchStream(of:)?.service`). */
    fun serviceOf(trainId: Long): Int? {
        if (isRing) return if (trainId in trains) 0 else null
        if (trainId in trains) return 0
        for ((index, pattern) in patterns.withIndex()) {
            if (trainId in pattern.trains) return index + 1
        }
        return null
    }
}

/** A train snapshot as read by [FlexDispatchEngine.lineDispatchOutlook]. */
internal data class FlexDispTrain(
    val id: Long,
    val isRunning: Boolean = false,
    val isPlaced: Boolean = true,
    val timetableLastStation: Long? = null,
    val stoppedAtStations: Set<Long> = emptySet(),
)

/** World snapshot read and transformed by flexible dispatch rules. */
internal data class FlexDispWorld(
    val flexDispatch: Boolean = false,
    val stations: List<FlexDispStation> = emptyList(),
    val lines: List<FlexDispLine> = emptyList(),
    val trains: List<FlexDispTrain> = emptyList(),
) {
    /** Straight-line squared distance between two stations (`GameWorld.squaredDistance(from:to:)`). */
    fun squaredDistance(from: Long, to: Long): Long? {
        val a = stations.firstOrNull { it.id == from } ?: return null
        val b = stations.firstOrNull { it.id == to } ?: return null
        val dx = Math.subtractExact(a.x, b.x)
        val dy = Math.subtractExact(a.y, b.y)
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
    }
}

/** The flexible dispatch outlook rules of decision 172 (`FlexDispatch.swift`). */
internal object FlexDispatchEngine {
    /** Pure-value toggle mirroring `GameWorld.setFlexDispatch(_:)`. */
    fun setFlexDispatch(world: FlexDispWorld, enabled: Boolean): FlexDispWorld =
        if (enabled == world.flexDispatch) world else world.copy(flexDispatch = enabled)

    /**
     * For each train assigned to line [lineId], in ascending ID order, where
     * it will be sent out from next (`GameWorld.lineDispatchOutlook(_:)`).
     *
     * For an idle placed train standing off both ends, [deadheadDestination]
     * supplies `deadheadTrip(of:service:for:)?.deadhead?.to` from track
     * pathfinding; `null` reports [TrainDispatchPlan.Stranded].
     */
    fun lineDispatchOutlook(
        world: FlexDispWorld,
        lineId: Long,
        deadheadDestination: (FlexDispLine, Int, FlexDispTrain) -> Long? = { _, _, _ -> null },
    ): List<TrainDispatchOutlook> {
        if (!world.flexDispatch) return emptyList()
        val line = world.lines.firstOrNull { it.id == lineId } ?: return emptyList()
        if (line.hasRuns) return emptyList()

        val outlook = mutableListOf<TrainDispatchOutlook>()
        for (trainId in line.assignedTrains) {
            val train = world.trains.firstOrNull { it.id == trainId } ?: continue
            val service = line.serviceOf(trainId) ?: continue
            val calls = line.calls(service)
            val first = line.stops[calls.first()]
            val last = line.stops[calls.last()]
            val plan: TrainDispatchPlan = if (train.isRunning) {
                val end = train.timetableLastStation ?: continue
                when {
                    line.isRing || end == first -> TrainDispatchPlan.FromFirstStop
                    end == last -> TrainDispatchPlan.FromLastStop
                    else -> TrainDispatchPlan.RunsEmpty(to = nearerEnd(world, end, first, last))
                }
            } else if (!train.isPlaced) {
                continue
            } else if (first in train.stoppedAtStations || (line.isRing && line.stops.any { it in train.stoppedAtStations })) {
                TrainDispatchPlan.FromFirstStop
            } else if (last in train.stoppedAtStations) {
                TrainDispatchPlan.FromLastStop
            } else {
                val target = deadheadDestination(line, service, train)
                if (target != null) TrainDispatchPlan.RunsEmpty(to = target) else TrainDispatchPlan.Stranded
            }
            outlook += TrainDispatchOutlook(train = trainId, isRunning = train.isRunning, plan = plan)
        }
        return outlook
    }

    /** The end ([first] or [last]) nearer to [station] by straight line; [first] on ties or unknown stations. */
    fun nearerEnd(world: FlexDispWorld, station: Long, first: Long, last: Long): Long {
        val toFirst = world.squaredDistance(station, first) ?: return first
        val toLast = world.squaredDistance(station, last) ?: return first
        return if (toLast < toFirst) last else first
    }

    /** Total empty-run distance in world units for line [lineId], or `null` if unknown (`GameWorld.lineDeadheadDistance(_:)`). */
    fun lineDeadheadDistance(world: FlexDispWorld, lineId: Long): Long? =
        world.lines.firstOrNull { it.id == lineId }?.deadheadDistance
}
