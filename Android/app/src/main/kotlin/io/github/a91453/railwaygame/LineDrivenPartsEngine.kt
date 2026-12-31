package io.github.a91453.railwaygame

/*
 * Decision 2180 (Android port of decisions 1050 and 1139): what parts of a
 * line's service can be driven when its whole round trip cannot, and the
 * broken legs between them with their arriving placements, a 1:1 port of
 * `Sources/GameCore/Railway/LineDrivenParts.swift`.
 *
 * Pure values, whole numbers only: GameCore stays the sole authority for a
 * running game. Change iOS first: the tests lock the Swift source.
 */

/** One leg of a line's journey (`LineLeg`). */
internal data class LineDrivenLeg(
    val from: Int,
    val to: Int,
    val path: EmptyRunPlatPath,
    val seconds: Long,
)

/** A service's driven journey (`LineJourney`). */
internal data class LineDrivenJourney(
    val start: TrainPosition,
    val legs: List<LineDrivenLeg>,
    val roundTripSeconds: Long,
    val isRing: Boolean = false,
    val intermediateTurnbacks: List<Int> = emptyList(),
    val dwellSeconds: Long = RealisticOperationEngine.DEFAULT_DWELL_SECONDS,
    val terminalDwellSeconds: Long = RealisticOperationEngine.TERMINAL_DWELL_MINUTES * GameTime.SECONDS_PER_MINUTE,
) {
    /** Round trip in whole minutes, rounded up (`LineJourney.roundTripMinutes`). */
    val roundTripMinutes: Long
        get() {
            val minute = GameTime.SECONDS_PER_MINUTE
            return roundTripSeconds / minute + if (roundTripSeconds % minute == 0L) 0L else 1L
        }
}

/** Where a train stands and how its body lies (`TrainPlacement`). */
internal data class LineDrivenPlacement(
    val position: TrainPosition,
    val trailEdges: List<Long> = emptyList(),
    val length: Long = 0L,
)

/**
 * The parts of a line's service that can be driven, and the legs between them
 * that cannot (`LineDrivenParts`, decision 1050).
 */
internal data class LineDrivenParts(
    val journeys: List<LineDrivenJourney>,
    val broken: List<Leg>,
) {
    /** One leg a train of the service cannot drive (`LineDrivenParts.Leg`). */
    data class Leg(
        val from: Int,
        val to: Int,
    )
}

/** Combined result of `GameWorld.drivenParts(of:service:)` (decisions 1050 and 1139). */
internal data class LineDrivenResult(
    val parts: LineDrivenParts,
    val arrivals: Map<LineDrivenParts.Leg, LineDrivenPlacement>,
)

/** What [LineDrivenPartsEngine] reads of a service line (`ServiceLine`). */
internal data class LineDrivenLine(
    val id: Long,
    val stops: List<Long>,
    val isRing: Boolean = false,
    val isFreight: Boolean = false,
    val performance: RollingStockPerformance = RollingStockPerformance.STANDARD,
    val dwellSeconds: Long? = null,
    val patternCalls: List<List<Int>> = emptyList(),
    val routesByService: Map<Int, List<EmptyRunPlatRoutePreference>> = emptyMap(),
) {
    /** `ServiceLine.service(_:)`: 0 for line's own service, `pattern + 1` for pattern, else `null`. */
    fun service(pattern: Int?): Int? = when {
        pattern == null -> 0
        pattern in patternCalls.indices -> pattern + 1
        else -> null
    }

    /** `ServiceLine.calls(ofService:)`. */
    fun calls(ofService: Int): List<Int> =
        if (ofService == 0) stops.indices.toList() else patternCalls[ofService - 1]

    /** `ServiceLine.ringCalls(.inner)`. */
    fun ringCallsInner(): List<Int> =
        if (stops.isEmpty()) emptyList() else stops.indices.toList() + 0

    /** `ServiceLine.routes(ofService:)`. */
    fun routes(ofService: Int): List<EmptyRunPlatRoutePreference> =
        routesByService[ofService].orEmpty()

    /** Projection to [RealisticOpLine] for dwell and planned-leg calculations. */
    fun asRealisticOpLine(): RealisticOpLine =
        RealisticOpLine(performance = performance, dwellSeconds = dwellSeconds, isFreight = isFreight)
}

/** World snapshot read by [LineDrivenPartsEngine] (`GameWorld`). */
internal data class LineDrivenWorld(
    val network: EmptyRunPlatNetwork,
    val lines: List<LineDrivenLine>,
    val isTrafficControlEnabled: Boolean = false,
    val realisticOperation: Boolean = false,
) {
    fun line(id: Long): LineDrivenLine? = lines.firstOrNull { it.id == id }
}

/** External routing callbacks evaluated by GameCore for [LineDrivenPartsEngine]. */
internal interface LineDrivenOps {
    /** Whole-service journey (`GameWorld.journey(of:service:)`), or `null` if any leg cannot be driven. */
    fun journey(line: LineDrivenLine, service: Int): LineDrivenJourney?

    /** Round trip over a sub-run of calls (`GameWorld.roundTrip(of:calling:routes:)`). */
    fun roundTrip(
        line: LineDrivenLine,
        calling: List<Int>,
        routes: List<EmptyRunPlatRoutePreference>,
    ): LineDrivenJourney?

    /** Directed leg path (`GameWorld.linePath(_:from:to:start:length:routes:)`). */
    fun linePath(
        line: LineDrivenLine,
        from: Int,
        to: Int,
        start: TrainPosition,
        length: Long,
        routes: List<EmptyRunPlatRoutePreference>,
    ): EmptyRunPlatPath?

    /** Curve speed limits along [along] below [below] km/h (`GameWorld.speedLimits(from:along:below:)`). */
    fun speedLimits(
        from: LineDrivenPlacement,
        along: EmptyRunPlatPath,
        below: Long,
    ): List<TrackSpeedLimit> = emptyList()
}

/** Drivable parts and broken-leg rules of decisions 1050 and 1139 (`LineDrivenParts.swift`). */
internal object LineDrivenPartsEngine {
    private data class DrivenOut(
        val start: LineDrivenPlacement,
        val legs: List<LineDrivenLeg>,
        val turnbacks: List<Int>,
        val end: LineDrivenPlacement,
    )

    /**
     * What of line [lineId]'s own service, or its pattern at [pattern], can be
     * driven on this map; `null` if the line or pattern does not exist
     * (`GameWorld.lineDrivenParts(_:pattern:)`).
     */
    fun lineDrivenParts(
        world: LineDrivenWorld,
        lineId: Long,
        pattern: Int? = null,
        ops: LineDrivenOps,
    ): LineDrivenParts? {
        val line = world.line(lineId) ?: return null
        val service = line.service(pattern) ?: return null
        return drivenParts(world, line, service, ops).parts
    }

    /**
     * [lineDrivenParts] of [line]'s [service], together with the arriving
     * placement at the first station of each broken leg a train drove into
     * (`GameWorld.drivenParts(of:service:)`).
     */
    fun drivenParts(
        world: LineDrivenWorld,
        line: LineDrivenLine,
        service: Int,
        ops: LineDrivenOps,
    ): LineDrivenResult {
        ops.journey(line, service)?.let { whole ->
            return LineDrivenResult(LineDrivenParts(journeys = listOf(whole), broken = emptyList()), emptyMap())
        }
        val routes = line.routes(service)
        val calls = if (line.isRing) line.ringCallsInner() else line.calls(service)
        if (calls.size < 2) {
            return LineDrivenResult(LineDrivenParts(journeys = emptyList(), broken = emptyList()), emptyMap())
        }
        val journeys = mutableListOf<LineDrivenJourney>()
        val broken = mutableListOf<LineDrivenParts.Leg>()
        val arrivals = LinkedHashMap<LineDrivenParts.Leg, LineDrivenPlacement>()
        fun breaks(from: Int, to: Int, arrival: LineDrivenPlacement? = null) {
            val leg = LineDrivenParts.Leg(from = from, to = to)
            if (leg !in broken) {
                broken += leg
                if (arrival != null) arrivals[leg] = arrival
            }
        }
        var first = 0
        while (first < calls.size - 1) {
            val run = calls.subList(first, calls.size)
            var best: DrivenOut? = null
            for (berth in world.network.berths(line.stops[run[0]], length = 0L)) {
                val start = LineDrivenPlacement(
                    position = TrainPosition.OnEdge(berth.traversal, berth.offset),
                    trailEdges = emptyList(),
                    length = 0L,
                )
                val out = driveOut(world, line, run, start, routes, ops)
                if (out.legs.size > (best?.legs?.size ?: 0)) best = out
            }
            val out = best
            if (out == null) {
                breaks(run[0], run[1])
                first += 1
                continue
            }
            val reached = first + out.legs.size
            if (reached < calls.size - 1) {
                breaks(calls[reached], calls[reached + 1], arrival = out.end)
            }
            val subCalls = calls.subList(first, reached + 1)
            val roundTrip = if (!line.isRing) ops.roundTrip(line, subCalls, routes) else null
            if (roundTrip != null) {
                journeys += roundTrip
            } else {
                journeys += oneWay(world, out, line)
                if (!line.isRing) {
                    val back = driveOut(
                        world = world,
                        line = line,
                        calls = subCalls.asReversed(),
                        start = turnedRound(world.network, out.end),
                        routes = routes,
                        ops = ops,
                    )
                    if (back.legs.isNotEmpty()) journeys += oneWay(world, back, line)
                    if (first + back.legs.size < reached) {
                        breaks(
                            calls[reached - back.legs.size],
                            calls[reached - back.legs.size - 1],
                            arrival = back.end,
                        )
                    }
                }
            }
            first = reached
        }
        return LineDrivenResult(LineDrivenParts(journeys = journeys, broken = broken), arrivals)
    }

    private fun oneWay(world: LineDrivenWorld, out: DrivenOut, line: LineDrivenLine): LineDrivenJourney {
        // Matches Swift's exact `reduce(0) { $0.addingReportingOverflow($1.seconds).overflow ? $0 : $0 + $1.seconds }`.
        var seconds = 0L
        for (leg in out.legs) {
            val sum = seconds + leg.seconds
            val overflow = ((seconds xor sum) and (leg.seconds xor sum)) < 0L
            if (!overflow) seconds = sum
        }
        val realisticWorld = RealisticOpWorld(realisticOperation = world.realisticOperation)
        return LineDrivenJourney(
            start = out.start.position,
            legs = out.legs,
            roundTripSeconds = seconds,
            isRing = true,
            intermediateTurnbacks = out.turnbacks,
            dwellSeconds = RealisticOperationEngine.dwellSeconds(realisticWorld, line.asRealisticOpLine()),
        )
    }

    private fun driveOut(
        world: LineDrivenWorld,
        line: LineDrivenLine,
        calls: List<Int>,
        start: LineDrivenPlacement,
        routes: List<EmptyRunPlatRoutePreference>,
        ops: LineDrivenOps,
    ): DrivenOut {
        val legs = mutableListOf<LineDrivenLeg>()
        val turnbacks = mutableListOf<Int>()
        var end = start
        val realisticWorld = RealisticOpWorld(realisticOperation = world.realisticOperation)
        val realisticLine = line.asRealisticOpLine()
        for (i in 0 until calls.size - 1) {
            val from = calls[i]
            val to = calls[i + 1]
            var placement = end
            var chosen = ops.linePath(line, from, to, placement.position, placement.length, routes)
            var turns = false
            if (chosen == null && world.isTrafficControlEnabled && legs.isNotEmpty()) {
                val reverse = turnedRound(world.network, placement)
                val path = ops.linePath(line, from, to, reverse.position, reverse.length, routes)
                if (path != null) {
                    placement = reverse
                    chosen = path
                    turns = true
                }
            }
            val path = chosen ?: break
            var seconds = 0L
            if (path.distance > 0L) {
                val limits = ops.speedLimits(placement, path, line.performance.topSpeed)
                val least = RealisticOperationEngine.plannedSeconds(
                    world = realisticWorld,
                    length = path.distance,
                    line = realisticLine,
                    limits = limits,
                ) ?: break
                seconds = least
            }
            if (turns) turnbacks += legs.size
            legs += LineDrivenLeg(from = from, to = to, path = path, seconds = seconds)
            end = placementAfter(world.network, placement, path)
        }
        return DrivenOut(start = start, legs = legs, turnbacks = turnbacks, end = end)
    }

    private fun turnedRound(network: EmptyRunPlatNetwork, placement: LineDrivenPlacement): LineDrivenPlacement {
        val onEdge = placement.position as TrainPosition.OnEdge
        val reversed = network.turnedRound(
            EmptyRunPlatPlacement(
                position = EmptyRunPlatPosition(onEdge.traversal, onEdge.offset),
                trailEdges = placement.trailEdges,
                length = placement.length,
            ),
        )
        return LineDrivenPlacement(
            position = TrainPosition.OnEdge(reversed.position.traversal, reversed.position.offset),
            trailEdges = reversed.trailEdges,
            length = reversed.length,
        )
    }

    private fun placementAfter(
        network: EmptyRunPlatNetwork,
        placement: LineDrivenPlacement,
        path: EmptyRunPlatPath,
    ): LineDrivenPlacement {
        val onEdge = placement.position as TrainPosition.OnEdge
        val moved = network.placementAfter(
            EmptyRunPlatPlacement(
                position = EmptyRunPlatPosition(onEdge.traversal, onEdge.offset),
                trailEdges = placement.trailEdges,
                length = placement.length,
            ),
            path,
        )
        return LineDrivenPlacement(
            position = TrainPosition.OnEdge(moved.position.traversal, moved.position.offset),
            trailEdges = moved.trailEdges,
            length = moved.length,
        )
    }
}
