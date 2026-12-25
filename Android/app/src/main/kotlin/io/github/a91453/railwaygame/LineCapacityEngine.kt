package io.github.a91453.railwaygame

/*
 * Decision 2192 (Android port of Stage V4c, decision 62): conservative
 * meet-to-meet single-track capacity layout, shared opposing-lap ring segment
 * detection, per-block nominal resource work and minimum headway profiles, and
 * overflow-free 128-bit daily utilization (`usage`) — a 1:1 port of
 * `Sources/GameCore/Railway/LineCapacity.swift`.
 *
 * Pure values, whole numbers only: uses decision 2166's [WideInteger] for exact
 * 128-bit full-width multiplication and division. All new types are nested
 * inside [LineCapacityEngine] to guarantee zero top-level symbol collisions.
 * GameCore remains the sole authority for a running game; change iOS first
 * (tests lock the Swift source).
 */

/** Single-track meet-to-meet capacity planning rules (`LineCapacity.swift`). */
internal object LineCapacityEngine {
    /** Minutes in a day (`GameTime.minutesPerDay`). */
    const val MINUTES_PER_DAY: Long = 24L * 60L

    /** Minimum headway in minutes (`ServiceLine.minimumHeadwayMinutes`). */
    const val MINIMUM_HEADWAY_MINUTES: Long = 2L

    /** Meet clearance added per reached passing endpoint (`30` seconds). */
    const val PASSING_MEET_CLEARANCE_SECONDS: Long = 30L

    /** Single-track blocks cut at double track or usable passing stations (`LineCapacityLayout`). */
    data class LineCapacityLayout(
        val blocks: List<List<Int>>,
        val passing: Set<Int>,
    )

    /** Nominal resource work and minimum headway of one service (`ServiceCapacityProfile`). */
    data class ServiceCapacityProfile(
        /** Seconds one complete nominal round trip occupies each single-track block; 0 on double track. */
        val work: List<Long>,
        val minimumHeadway: Long,
        val hasSingleTrack: Boolean,
    ) {
        /**
         * Maximum trains this service can run (`ServiceCapacityProfile.maximum(roundTrip:ring:)`).
         * A controlled single-track ring can have a zero paired maximum.
         */
        fun maximum(roundTrip: Long, ring: Boolean): Int {
            val quotient = roundTrip / minimumHeadway
            val raw = if (ring && hasSingleTrack) quotient else maxOf(1L, quotient)
            val each = raw.coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong()).toInt()
            return if (ring) Math.multiplyExact(each, 2) else each
        }

        companion object {
            /**
             * `ceil(work * minutesPerDay / headway)` without 64-bit product
             * overflow (`ServiceCapacityProfile.usage(_:headway:)`).
             */
            fun usage(work: Long, headway: Long): Long {
                if (work <= 0L) return 0L
                require(headway >= 0L) { "headway must be non-negative" }
                val product = WideInteger.product(work.toULong(), MINUTES_PER_DAY.toULong())
                val divisor = headway.toULong()
                if (product.high >= divisor) return Long.MAX_VALUE
                val answer = WideInteger.divideFullWidth(product.high, product.low, divisor)
                if (answer.quotient >= Long.MAX_VALUE.toULong()) return Long.MAX_VALUE
                val rounded = answer.quotient + if (answer.remainder == 0uL) 0uL else 1uL
                return if (rounded > Long.MAX_VALUE.toULong()) Long.MAX_VALUE else rounded.toLong()
            }
        }
    }

    /** Service line snapshot read by [LineCapacityEngine] (`ServiceLine`). */
    data class ServiceLineSnapshot(
        val id: Long,
        val stops: List<StationID>,
        val isRing: Boolean = false,
        val trains: List<TrainID> = emptyList(),
        val patternCalls: List<List<Int>> = emptyList(),
        val patternTrains: List<List<TrainID>> = emptyList(),
    ) {
        fun callsOfService(service: Int): List<Int> =
            if (service == 0) stops.indices.toList() else patternCalls[service - 1]
    }

    /** World snapshot read by [LineCapacityEngine]. */
    data class WorldSnapshot(
        val isTrafficControlEnabled: Boolean = false,
        val trainLengths: Map<TrainID, Long> = emptyMap(),
        val edgeLengths: Map<TrackEdgeID, Long> = emptyMap(),
    )

    /** External routing and parallel-track callbacks for [LineCapacityEngine]. */
    interface CapacityOps {
        fun berths(of: StationID, length: Long): List<EmptyRunPlatBerth>

        fun hasPath(from: TrainPosition, toStation: StationID, length: Long): Boolean

        fun parallelTracks(between: StationID, and: StationID): Int

        fun journey(
            of: ServiceLineSnapshot,
            service: Int,
            direction: EmptyRunPlatRingDirection = EmptyRunPlatRingDirection.INNER,
        ): LineJourneyEngine.LineJourney?

        fun trafficStretches(from: TrainPosition, along: EmptyRunPlatPath): List<TrackStretch>

        fun placementAfter(
            placement: LineRunsEngine.TrainPlacement,
            path: EmptyRunPlatPath,
        ): LineRunsEngine.TrainPlacement
    }

    /** `GameWorld.capacityProfiles(of:journeys:)`. */
    fun capacityProfiles(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        journeys: List<LineJourneyEngine.LineJourney?>,
        ops: CapacityOps,
    ): List<ServiceCapacityProfile?> {
        val layout = capacityLayout(world, line, ops)
        if (layout.blocks.isEmpty()) return List(journeys.size) { null }
        val outer = if (line.isRing) ops.journey(line, 0, EmptyRunPlatRingDirection.OUTER) else null
        return journeys.mapIndexed { service, journey ->
            journey?.let { capacityProfile(line, service, it, layout, outer) }
        }
    }

    /**
     * Cuts the line into single-track blocks at double track or usable passing
     * stations (`GameWorld.capacityLayout(of:)`).
     */
    fun capacityLayout(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        ops: CapacityOps,
    ): LineCapacityLayout {
        val n = if (line.isRing) line.stops.size else line.stops.size - 1
        if (!world.isTrafficControlEnabled) return LineCapacityLayout(emptyList(), emptySet())
        val allTrains = line.trains + line.patternTrains.flatten()
        val length = allTrains.mapNotNull { world.trainLengths[it] }.maxOrNull() ?: 0L
        val passing = HashSet<Int>()
        for (i in line.stops.indices) {
            val previous = if (i > 0) i - 1 else if (line.isRing) line.stops.size - 1 else 1
            val next = if (i + 1 < line.stops.size) i + 1 else if (line.isRing) 0 else i - 1
            val stationBerths = ops.berths(line.stops[i], length)
            fun reaches(neighbor: Int): Set<TrackEdgeID> =
                stationBerths.mapNotNullTo(HashSet()) { berth ->
                    val position = TrainPosition.OnEdge(berth.traversal, berth.offset)
                    if (ops.hasPath(position, line.stops[neighbor], length)) {
                        TrackEdgeID.edge(berth.traversal.edge)
                    } else {
                        null
                    }
                }
            val usable = reaches(previous).intersect(reaches(next))
            if (usable.size >= 2) passing += i
        }
        val sharedRing = if (line.isRing) ringSharedCapacitySegments(world, line, ops) else emptySet()
        val single = BooleanArray(n) { i ->
            (i in sharedRing) || ops.parallelTracks(line.stops[i], line.stops[(i + 1) % line.stops.size]) == 1
        }
        val parent = IntArray(n) { it }
        fun root(start: Int): Int {
            var idx = start
            while (parent[idx] != idx) idx = parent[idx]
            return idx
        }
        for (i in 1 until n) {
            if (single[i - 1] && single[i] && i !in passing) {
                parent[root(i)] = root(i - 1)
            }
        }
        if (line.isRing && single[0] && single[n - 1] && 0 !in passing) {
            parent[root(n - 1)] = root(0)
        }
        val groups = HashMap<Int, MutableList<Int>>()
        for (i in 0 until n) {
            if (single[i]) groups.getOrPut(root(i)) { ArrayList() }.add(i)
        }
        return LineCapacityLayout(
            blocks = groups.values.sortedBy { it[0] },
            passing = passing,
        )
    }

    private data class PhysicalSpan(val edge: TrackEdgeID, val start: Long, val end: Long)

    private fun ringSharedCapacitySegments(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        ops: CapacityOps,
    ): Set<Int> {
        val inner = ops.journey(line, 0, EmptyRunPlatRingDirection.INNER)
        val outer = ops.journey(line, 0, EmptyRunPlatRingDirection.OUTER)
        if (inner == null || outer == null) return line.stops.indices.toSet()
        fun ranges(lap: LineJourneyEngine.LineJourney, isOuter: Boolean): Map<Int, List<PhysicalSpan>> {
            val result = HashMap<Int, List<PhysicalSpan>>()
            var place = LineRunsEngine.TrainPlacement(position = lap.start, trailEdges = emptyList(), length = 0L)
            for (leg in lap.legs) {
                val index = if (isOuter) leg.to else leg.from
                result[index] = ops.trafficStretches(place.position, leg.path).mapNotNull { stretch ->
                    if (stretch.to <= stretch.from) return@mapNotNull null
                    val edgeId = TrackEdgeID.edge(stretch.traversal.edge)
                    val edgeLength = world.edgeLengths.getValue(edgeId)
                    if (stretch.traversal.direction == InterlockingDirection.FORWARD) {
                        PhysicalSpan(edgeId, stretch.from, stretch.to)
                    } else {
                        PhysicalSpan(
                            edgeId,
                            Math.subtractExact(edgeLength, stretch.to),
                            Math.subtractExact(edgeLength, stretch.from),
                        )
                    }
                }
                place = ops.placementAfter(place, leg.path)
            }
            return result
        }
        val a = ranges(inner, isOuter = false)
        val b = ranges(outer, isOuter = true)
        return line.stops.indices.filterTo(HashSet()) { index ->
            val xs = a[index].orEmpty()
            val ys = b[index].orEmpty()
            xs.any { x -> ys.any { y -> x.edge == y.edge && x.start < y.end && y.start < x.end } }
        }
    }

    /** Computes nominal work per segment and minimum headway (`GameWorld.capacityProfile`). */
    fun capacityProfile(
        line: ServiceLineSnapshot,
        service: Int,
        journey: LineJourneyEngine.LineJourney,
        layout: LineCapacityLayout,
        outer: LineJourneyEngine.LineJourney? = null,
    ): ServiceCapacityProfile {
        val n = if (line.isRing) line.stops.size else line.stops.size - 1
        val work = LongArray(n)
        val calls = line.callsOfService(service)
        fun segments(leg: LineJourneyEngine.LineLeg, isOuter: Boolean): List<Int> {
            if (!line.isRing) return (minOf(leg.from, leg.to) until maxOf(leg.from, leg.to)).toList()
            if (isOuter) return listOf((leg.from - 1 + n) % n)
            return listOf(leg.from)
        }
        fun addSaturating(a: Long, b: Long): Long =
            LineRunsEngine.addReportingOverflow(a, b) ?: Long.MAX_VALUE
        val firstCall = calls.first()
        val lastCall = calls.last()
        for (block in layout.blocks) {
            val set = block.toSet()
            var seconds = 0L
            for (call in layout.passing) {
                if (!line.isRing && call !in firstCall..lastCall) continue
                val touches = if (line.isRing) {
                    ((call - 1 + n) % n) in set || (call % n) in set
                } else {
                    (call > 0 && (call - 1) in set) || (call < n && call in set)
                }
                if (touches) seconds = addSaturating(seconds, PASSING_MEET_CLEARANCE_SECONDS)
            }
            for (leg in journey.legs) {
                if (segments(leg, isOuter = false).any { it in set }) {
                    seconds = addSaturating(seconds, leg.seconds)
                }
            }
            if (line.isRing) {
                if (outer != null) {
                    for (leg in outer.legs) {
                        if (segments(leg, isOuter = true).any { it in set }) {
                            seconds = addSaturating(seconds, leg.seconds)
                        }
                    }
                } else {
                    seconds = Long.MAX_VALUE
                }
            }
            for (call in calls) {
                if (call in layout.passing) continue
                val before = (call - 1 + n) % n
                val after = call % n
                val touches = if (line.isRing) {
                    before in set || after in set
                } else {
                    (call > 0 && (call - 1) in set) || (call < n && call in set)
                }
                if (!touches) continue
                val terminal = !line.isRing && (call == firstCall || call == lastCall)
                val dwell = if (terminal) {
                    journey.terminalDwellSeconds
                } else {
                    Math.multiplyExact(2L, journey.dwellSeconds)
                }
                seconds = addSaturating(seconds, dwell)
            }
            val crossed = journey.legs.any { leg -> segments(leg, isOuter = false).any { it in set } }
            if (!crossed) continue
            for (segment in block) {
                work[segment] = seconds
            }
        }
        val longest = work.maxOrNull() ?: 0L
        val minutes = longest / 60L + if (longest % 60L == 0L) 0L else 1L
        return ServiceCapacityProfile(
            work = work.toList(),
            minimumHeadway = maxOf(MINIMUM_HEADWAY_MINUTES, minutes),
            hasSingleTrack = longest > 0L,
        )
    }
}
