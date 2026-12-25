package io.github.a91453.railwaygame

/*
 * Decision 2152 (Android port of decisions 204, 280, 497, 556, 735 and 1254):
 * read-only classification of departures held by missing route or full depot,
 * plus long-stranded train detection, a 1:1 port of
 * `Sources/GameCore/Railway/HeldDeparture.swift` over plain values.
 *
 * GameCore stays the sole authority for a running game. Nothing here mutates
 * world state. Whole numbers only; where Swift traps on 64-bit overflow this
 * throws [ArithmeticException]. Change iOS first: tests lock the Swift source.
 */

/** Why a train stands where it is although its departure is due (`HeldDeparture`). */
internal sealed interface HeldDeparture {
    /** Its service is due to leave and no way leads on to the next call at [to]. */
    data class NoRoute(val to: Long) : HeldDeparture

    /** Its line would send it into [depot], whose fitting sidings are all full. */
    data class DepotFull(val depot: Long) : HeldDeparture
}

/** Execution phase of a train (`TrainExecution`). */
internal sealed interface HeldDepExecution {
    data class WaitingAtStop(val stop: Int, val cycle: Long) : HeldDepExecution

    data class TravellingToStop(val stop: Int, val cycle: Long) : HeldDepExecution
}

/** One entry of a train's timetable (`ScheduledStop`, station and departure). */
internal data class HeldDepStop(
    val station: Long,
    val departure: GameTime,
)

/** A timetable call by stop index and cycle (`Train.call(after:cycle:)`). */
internal data class HeldDepCall(val stop: Int, val cycle: Long)

/** A train snapshot as read by held-departure and stranding queries (`Train`). */
internal data class HeldDepTrain(
    val id: Long,
    val isPlaced: Boolean,
    val execution: HeldDepExecution? = null,
    /** `train.times?.closing`: when doors started closing at the stop. */
    val closingTime: GameTime? = null,
    val timetable: List<HeldDepStop> = emptyList(),
    val timetablePeriod: Long? = null,
) {
    /** `Train.scheduledDeparture(of:cycle:)`. */
    fun scheduledDeparture(stop: Int, cycle: Long): GameTime {
        val departure = timetable[stop].departure
        val period = timetablePeriod ?: return departure
        if (cycle <= 0L) return departure
        return GameTime(Math.addExact(departure.seconds, Math.multiplyExact(cycle, period)))
    }

    /** `Train.call(after:cycle:)`. */
    fun callAfter(stop: Int, cycle: Long): HeldDepCall? {
        if (stop + 1 < timetable.size) return HeldDepCall(stop + 1, cycle)
        val period = timetablePeriod ?: return null
        val lastCycle = Math.subtractExact(Long.MAX_VALUE, timetable.last().departure.seconds) / period
        return if (cycle < lastCycle) HeldDepCall(0, Math.addExact(cycle, 1L)) else null
    }
}

/** Direction around a ring line (`RingDirection`). */
internal enum class HeldDepRingDirection {
    INNER,
    OUTER,
}

/** A dispatch stream of a service line (`DispatchStream`). */
internal data class HeldDepDispatchStream(
    val service: Int,
    val direction: HeldDepRingDirection? = null,
)

/** A service line snapshot as read by depot-full checks (`ServiceLine`). */
internal data class HeldDepLine(
    val id: Long,
    val trains: List<Long> = emptyList(),
    val patternTrains: List<List<Long>> = emptyList(),
    val depots: List<Long> = emptyList(),
    val hasRuns: Boolean = false,
    val isRing: Boolean = false,
) {
    val serviceCount: Int get() = 1 + patternTrains.size

    fun trainsOfService(service: Int): List<Long> = if (service == 0) trains else patternTrains[service - 1]

    /** `ServiceLine.dispatchStreams`. */
    val dispatchStreams: List<HeldDepDispatchStream>
        get() = if (isRing) {
            HeldDepRingDirection.entries.map { HeldDepDispatchStream(service = 0, direction = it) }
        } else {
            (0 until serviceCount).map { HeldDepDispatchStream(service = it, direction = null) }
        }
}

/** A train waiting for its route under traffic control (`RouteWait`, decision 64). */
internal data class HeldDepRouteWait(
    val train: Long,
    val holder: Long,
    val contested: List<ApproachLockingResource> = emptyList(),
    val isDeadlocked: Boolean = false,
)

/** Combined result of `GameWorld.heldDeparturesAndRouteWaits()` (decision 1254). */
internal data class HeldDepSnapshot(
    val held: Map<Long, HeldDeparture>,
    val waits: List<HeldDepRouteWait>,
)

/** World snapshot read by held-departure and stranded-train rules (`GameWorld`). */
internal data class HeldDepWorld(
    val isTrafficControlEnabled: Boolean,
    val now: GameTime,
    val trains: List<HeldDepTrain>,
    val lines: List<HeldDepLine> = emptyList(),
) {
    fun train(id: Long): HeldDepTrain? = trains.firstOrNull { it.id == id }

    fun line(id: Long): HeldDepLine? = lines.firstOrNull { it.id == id }

    /** `GameWorld.assignedLine(of:)`. */
    fun assignedLine(trainId: Long): Long? =
        lines.firstOrNull { line -> (0 until line.serviceCount).any { trainId in line.trainsOfService(it) } }?.id
}

/** External routing, traffic-wait and depot queries evaluated by GameCore. */
internal interface HeldDepOps {
    /** `isStranded(_:memo:)`. */
    fun isStranded(train: HeldDepTrain): Boolean

    /** `currentTrafficWait(train, plan: trafficPlan(memo:), memo:) != nil`. */
    fun hasCurrentTrafficWait(train: HeldDepTrain): Boolean

    /** `departureRequest(of: train, memo:) != nil`. */
    fun hasDepartureRequest(train: HeldDepTrain): Boolean

    /** `routeWaits(memo:)`. */
    fun routeWaits(): List<HeldDepRouteWait>

    /** `runDepotEntryCandidates(of: line, memo:)`: indices into `world.trains`. */
    fun runDepotEntryCandidates(line: HeldDepLine): List<Int>

    /** `depotEntryCandidates(of: line, stream, memo:)`: indices into `world.trains`. */
    fun depotEntryCandidates(line: HeldDepLine, stream: HeldDepDispatchStream): List<Int>

    /** `emptyRun(of: line, for: train, to: line.depots, paths:)?.deadhead?.to`. */
    fun emptyRunDepot(line: HeldDepLine, train: HeldDepTrain): Long?

    /** `depotHasRoom(depot, for: train, paths:)`. */
    fun depotHasRoom(depot: Long, train: HeldDepTrain): Boolean

    /** `otherDepotRun(of: line, for: train, besides: depot, memo:) != nil`. */
    fun hasOtherDepotRun(line: HeldDepLine, train: HeldDepTrain, besides: Long): Boolean
}

/** Held-departure and stranded-train classification rules (decisions 497, 735 and 1254). */
internal object HeldDepartureEngine {
    /**
     * Decision 735: how long past timetabled departure a train standing with no
     * departure request counts as stranded: 1,800 seconds (30 minutes,
     * `GameWorld.strandedAfter`).
     */
    const val STRANDED_AFTER: Long = 1_800L

    /** Door closing time in whole seconds (`ServiceDwell.doorClosing`, 9 s). */
    const val DOOR_CLOSING: Long = 9L

    /** `GameWorld.saturating(_:plus:)`. */
    fun saturatingPlus(time: GameTime, seconds: Long): GameTime {
        val sum = time.seconds + seconds
        val overflow = (time.seconds xor sum) and (seconds xor sum) < 0L
        return GameTime(if (overflow) (if (seconds < 0L) Long.MIN_VALUE else Long.MAX_VALUE) else sum)
    }

    /** `GameWorld.departureDue(of:)`. */
    fun departureDue(train: HeldDepTrain): GameTime? {
        if (train.execution !is HeldDepExecution.WaitingAtStop) return null
        val closing = train.closingTime ?: return null
        return saturatingPlus(closing, DOOR_CLOSING)
    }

    /** Why train [id] stands held although due to go, or `null` (`GameWorld.heldDeparture(of:)`). */
    fun heldDeparture(world: HeldDepWorld, id: Long, ops: HeldDepOps): HeldDeparture? {
        val train = world.train(id) ?: return null
        stranding(train, ops)?.let { return HeldDeparture.NoRoute(it) }
        return waitsForDepotRoom(world, train, ops)?.let { HeldDeparture.DepotFull(it) }
    }

    /** [heldDeparture] of every held train together (`GameWorld.heldDepartures()`). */
    fun heldDepartures(world: HeldDepWorld, ops: HeldDepOps): Map<Long, HeldDeparture> {
        val held = LinkedHashMap<Long, HeldDeparture>()
        for (train in world.trains) {
            stranding(train, ops)?.let { held[train.id] = HeldDeparture.NoRoute(it) }
        }
        if (!world.isTrafficControlEnabled) return held
        for (line in world.lines) {
            if (line.depots.isEmpty()) continue
            for (index in depotCandidates(line, ops)) {
                val train = world.trains[index]
                if (held[train.id] != null) continue
                fullDepot(train, line, ops)?.let { held[train.id] = HeldDeparture.DepotFull(it) }
            }
        }
        return held
    }

    /**
     * Decision 1254: evaluates [heldDepartures] and `routeWaits` together
     * against a single shared query context (`GameWorld.heldDeparturesAndRouteWaits()`).
     */
    fun heldDeparturesAndRouteWaits(world: HeldDepWorld, ops: HeldDepOps): HeldDepSnapshot {
        val held = heldDepartures(world, ops)
        val waits = ops.routeWaits()
        return HeldDepSnapshot(held, waits)
    }

    /**
     * Decision 735: trains standing at a stop half an hour or more past
     * timetabled departure, doors closed, with no traffic wait and no departure
     * request, in ascending train ID order (`GameWorld.strandedTrains()`).
     */
    fun strandedTrains(world: HeldDepWorld, ops: HeldDepOps): List<Long> =
        world.trains.filter { isStrandedLong(world, it, ops) }.map { it.id }.sorted()

    /** Whether [train] qualifies as long-stranded (`GameWorld.isStrandedLong(_:memo:)`). */
    fun isStrandedLong(world: HeldDepWorld, train: HeldDepTrain, ops: HeldDepOps): Boolean {
        val exec = train.execution as? HeldDepExecution.WaitingAtStop ?: return false
        if (!train.isPlaced) return false
        val threshold = saturatingPlus(train.scheduledDeparture(exec.stop, exec.cycle), STRANDED_AFTER)
        if (world.now < threshold) return false
        val due = departureDue(train) ?: return false
        if (due > world.now) return false
        if (ops.hasCurrentTrafficWait(train)) return false
        return !ops.hasDepartureRequest(train)
    }

    /** The depot [train] is waiting for room in under traffic control (`GameWorld.waitsForDepotRoom(_:memo:)`). */
    fun waitsForDepotRoom(world: HeldDepWorld, train: HeldDepTrain, ops: HeldDepOps): Long? {
        if (!world.isTrafficControlEnabled || train.execution != null) return null
        val lineId = world.assignedLine(train.id) ?: return null
        val line = world.line(lineId) ?: return null
        if (line.depots.isEmpty()) return null
        val index = world.trains.indexOfFirst { it.id == train.id }
        if (index < 0) return null
        if (index !in depotCandidates(line, ops)) return null
        return fullDepot(train, line, ops)
    }

    private fun stranding(train: HeldDepTrain, ops: HeldDepOps): Long? {
        if (!ops.isStranded(train)) return null
        val exec = train.execution as? HeldDepExecution.WaitingAtStop ?: return null
        val next = train.callAfter(exec.stop, exec.cycle) ?: return null
        return train.timetable[next.stop].station
    }

    private fun depotCandidates(line: HeldDepLine, ops: HeldDepOps): List<Int> =
        if (line.hasRuns) {
            ops.runDepotEntryCandidates(line)
        } else {
            line.dispatchStreams.flatMap { ops.depotEntryCandidates(line, it) }
        }

    private fun fullDepot(train: HeldDepTrain, line: HeldDepLine, ops: HeldDepOps): Long? {
        val depot = ops.emptyRunDepot(line, train) ?: return null
        if (ops.depotHasRoom(depot, train)) return null
        if (ops.hasOtherDepotRun(line, train, besides = depot)) return null
        return depot
    }
}
