package io.github.a91453.railwaygame

/*
 * Decision 2153 (Android port of decisions 1286 and 1398): the empty-run own
 * platform and lane-aware berth rules of
 * `Sources/GameCore/Railway/EmptyRunPlatforms.swift`, rule for rule, over plain
 * values.
 *
 * An empty run to a stop of its line keeps to the line's own platforms where
 * the line names platform lists (decision 740):
 * 1. At a stop a list of the line leads into, only the platforms its legs into
 *    that stop name.
 * 2. At a stop no list leads into, where every leg on from it has a list, only
 *    a berth from which a listed platform can be reached as standing or turned
 *    round.
 *
 * On a line with lanes (decision 1304, decision 1398), both rules narrow to
 * the preferences taken by the lane of the run the empty run is for, and empty
 * run departures are tried platform by platform rather than edge by edge.
 *
 * GameCore stays the only authority for a running game. Nothing here reads or
 * changes a world; all arithmetic uses exact 64-bit integers. Change iOS first:
 * the tests lock the Swift source.
 */

// region Shared track, berth, path and timetable value types (decision 2153)

/** Which of a line's lanes a run or route preference belongs to (`RunLane`, decision 1304). */
internal enum class EmptyRunPlatLane(override val rawValue: String) : MultiRegionRawValue {
    LOCAL("local"),
    EXPRESS("express"),
}

/** Which way round a ring line runs (`RingDirection`, decision 49). */
internal enum class EmptyRunPlatRingDirection(override val rawValue: String) : MultiRegionRawValue {
    INNER("inner"),
    OUTER("outer"),
}

/** A station's platform along one edge, measured from the edge's `from` node (`TrackPlatform`). */
internal data class EmptyRunPlatPlatform(
    val station: Long,
    val edge: Long,
    val start: Long,
    val end: Long,
) : Comparable<EmptyRunPlatPlatform>, MultiRegionEncodable {
    val length: Long get() = end - start

    override fun compareTo(other: EmptyRunPlatPlatform): Int =
        compareValuesBy(this, other, EmptyRunPlatPlatform::edge, EmptyRunPlatPlatform::start, EmptyRunPlatPlatform::end, EmptyRunPlatPlatform::station)

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "station" to MultiRegionJson.number(station),
        "edge" to MultiRegionJson.number(edge),
        "start" to MultiRegionJson.number(start),
        "end" to MultiRegionJson.number(end),
    )

    companion object {
        /** Decodes `{"station", "edge", "start", "end"}` with `edge >= 1`, matching `TrackPlatform.init(from:)`. */
        fun fromJson(json: JsonValue): EmptyRunPlatPlatform {
            val members = MultiRegionJsonObject(json)
            val station = members.long("station")
            val edge = members.long("edge")
            if (edge < 1L) throw MultiRegionDecodingException("A platform's edge number starts at 1.")
            return EmptyRunPlatPlatform(
                station = station,
                edge = edge,
                start = members.long("start"),
                end = members.long("end"),
            )
        }
    }
}

/** A preferred physical path and platform list for one directed leg (`LineRoutePreference`, decisions 61, 740, 1304). */
internal data class EmptyRunPlatRoutePreference(
    val from: Int,
    val to: Int,
    val tracks: List<InterlockingTraversal> = emptyList(),
    val platform: EmptyRunPlatPlatform,
    val alternates: List<EmptyRunPlatPlatform> = emptyList(),
    val lane: EmptyRunPlatLane? = null,
) : MultiRegionEncodable {
    /** `[platform] + alternates` when [alternates] is non-empty, else `null` (`LineRoutePreference.platformList`). */
    val platformList: List<EmptyRunPlatPlatform>?
        get() = if (alternates.isEmpty()) null else listOf(platform) + alternates

    /** Whether [alternates] satisfies decision 740's list rules (`LineRoutePreference.hasValidAlternates`). */
    val hasValidAlternates: Boolean
        get() = alternates.size <= MAXIMUM_ALTERNATES &&
            alternates.all {
                it.station == platform.station && it != platform && it.start >= 0L && it.end > it.start && it.edge >= 1L
            } &&
            alternates.toSet().size == alternates.size

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "from" to MultiRegionJson.number(from.toLong()),
        "to" to MultiRegionJson.number(to.toLong()),
        "tracks" to JsonValue.Array(
            tracks.map {
                MultiRegionJson.obj(
                    "edge" to MultiRegionJson.number(it.edge),
                    "forward" to JsonValue.Bool(it.direction == InterlockingDirection.FORWARD),
                )
            },
        ),
        "platform" to platform.toJson(),
        "alternates" to if (alternates.isNotEmpty()) MultiRegionJson.array(alternates) else null,
        "lane" to lane?.let { MultiRegionJson.text(it.rawValue) },
    )

    companion object {
        /** Maximum alternate platforms after the primary platform (`LineRoutePreference.maximumAlternates`). */
        const val MAXIMUM_ALTERNATES: Int = 3

        /** Decodes `LineRoutePreference` JSON with Swift's validation rules. */
        fun fromJson(json: JsonValue): EmptyRunPlatRoutePreference {
            val members = MultiRegionJsonObject(json)
            val tracks = members.list("tracks") { item ->
                val obj = MultiRegionJsonObject(item)
                val edge = obj.long("edge")
                if (edge < 1L) throw MultiRegionDecodingException("Track IDs start at 1.")
                InterlockingTraversal(
                    edge = edge,
                    direction = if (obj.bool("forward")) InterlockingDirection.FORWARD else InterlockingDirection.BACKWARD,
                )
            }
            val from = members.int("from")
            val to = members.int("to")
            val platform = EmptyRunPlatPlatform.fromJson(members.value("platform"))
            val alternates = if ("alternates" in members.keys) {
                members.list("alternates", EmptyRunPlatPlatform::fromJson)
            } else {
                emptyList()
            }
            val lane = members.optional("lane")?.let { MultiRegionJson.asEnum<EmptyRunPlatLane>(it) }
            val pref = EmptyRunPlatRoutePreference(from, to, tracks, platform, alternates, lane)
            if (from < 0 || to < 0 || from == to || platform.start < 0L || platform.end <= platform.start ||
                (tracks.isNotEmpty() && tracks.last().edge != platform.edge)
            ) {
                throw MultiRegionDecodingException("A preference needs distinct nonnegative calls and a platform on its last track.")
            }
            if (!pref.hasValidAlternates) {
                throw MultiRegionDecodingException("A preference's other platforms are at most three of its platform's station, each once.")
            }
            return pref
        }
    }
}

/** A stopping point for a train on a platform (`GameWorld.Berth`). */
internal data class EmptyRunPlatBerth(
    val traversal: InterlockingTraversal,
    val offset: Long,
)

/** Where a placed train's head stands on an edge (`TrainPosition.onEdge`). */
internal data class EmptyRunPlatPosition(
    val traversal: InterlockingTraversal,
    val offset: Long,
) : MultiRegionEncodable {
    val isWellFormed: Boolean get() = traversal.edge >= 1L && offset >= 0L

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "onEdge" to MultiRegionJson.obj(
            "edge" to MultiRegionJson.number(traversal.edge),
            "direction" to MultiRegionJson.text(traversal.direction.rawValue),
            "offset" to MultiRegionJson.number(offset),
        ),
    )

    companion object {
        /** Decodes `{"onEdge": {"edge", "direction", "offset"}}`, matching `TrainPosition.init(from:)`. */
        fun fromJson(json: JsonValue): EmptyRunPlatPosition {
            val outer = MultiRegionJsonObject(json)
            if (outer.keys.size != 1) throw MultiRegionDecodingException("A train position needs exactly one key, \"onEdge\".")
            val key = outer.keys.first()
            if (key == "atNode" || key == "onLink") {
                throw MultiRegionDecodingException(
                    "A train on the grid (\"$key\") is no longer supported: the grid was removed in Stage F3c. Only a save made by hand could hold one.",
                )
            }
            if (key != "onEdge") throw MultiRegionDecodingException("A train position needs exactly one key, \"onEdge\".")
            val inner = MultiRegionJsonObject(outer.value("onEdge"))
            val directionText = inner.text("direction")
            val direction = InterlockingDirection.entries.firstOrNull { it.rawValue == directionText }
                ?: throw MultiRegionDecodingException("\"$directionText\" is not a direction.")
            val pos = EmptyRunPlatPosition(
                traversal = InterlockingTraversal(inner.long("edge"), direction),
                offset = inner.long("offset"),
            )
            if (!pos.isWellFormed) {
                throw MultiRegionDecodingException("A position on the track network needs an edge from 1 and an offset of 0 or more.")
            }
            return pos
        }
    }
}

/** Head position, trailing body edges (nearest first) and train length (`TrainPlacement`). */
internal data class EmptyRunPlatPlacement(
    val position: EmptyRunPlatPosition,
    val trailEdges: List<Long>,
    val length: Long,
)

/** A path along track traversals after the current edge (`TrainPath`). */
internal data class EmptyRunPlatPath(
    val traversals: List<InterlockingTraversal>,
    val end: Long?,
    val distance: Long,
)

/** A stretch along one edge in traversal direction (`TrackStretch`). */
internal data class EmptyRunPlatStretch(
    val traversal: InterlockingTraversal,
    val from: Long,
    val to: Long,
)

/** Result of `routeStretches(of:)`. */
internal data class EmptyRunPlatRouteStretches(
    val stretches: List<EmptyRunPlatStretch>,
    val moves: Boolean,
)

/** One call of a train's timetable (`ScheduledStop`). */
internal data class EmptyRunPlatScheduledStop(
    val station: Long,
    val arrival: GameTime,
    val departure: GameTime,
    val reverses: Boolean = false,
)

/** Active timetable execution state (`TimetableExecution`). */
internal sealed interface EmptyRunPlatExecution : MultiRegionEncodable {
    val stop: Int
    val cycle: Long

    data class WaitingAtStop(override val stop: Int, override val cycle: Long = 0L) : EmptyRunPlatExecution
    data class TravellingToStop(override val stop: Int, override val cycle: Long = 0L) : EmptyRunPlatExecution

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "phase" to MultiRegionJson.text(if (this is WaitingAtStop) "waiting" else "travelling"),
        "stop" to MultiRegionJson.number(stop.toLong()),
        "cycle" to if (cycle > 0L) MultiRegionJson.number(cycle) else null,
    )

    companion object {
        /** Decodes `{"phase": "waiting" | "travelling", "stop": Int, "cycle"?: Int64}` matching `TimetableExecution`. */
        fun fromJson(json: JsonValue): EmptyRunPlatExecution {
            val members = MultiRegionJsonObject(json)
            val phase = members.text("phase")
            val stop = members.int("stop")
            val cycle = if ("cycle" in members.keys) members.long("cycle") else 0L
            if (stop < 0) throw MultiRegionDecodingException("A timetable index cannot be negative.")
            if (cycle < 0L) throw MultiRegionDecodingException("A timetable cycle cannot be negative.")
            return when (phase) {
                "waiting" -> WaitingAtStop(stop, cycle)
                "travelling" -> TravellingToStop(stop, cycle)
                else -> throw MultiRegionDecodingException("Unknown service phase \"$phase\".")
            }
        }
    }
}

/** Actual service timing state used for lateness calculation (`ServiceTimes`). */
internal data class EmptyRunPlatServiceTimes(
    val arrival: GameTime,
    val exchangeEnd: GameTime? = null,
    val closing: GameTime? = null,
    val departure: GameTime? = null,
)

/** Track network plus sorted platforms (`RailwayNetwork` slice for decision 2153 engines). */
internal data class EmptyRunPlatNetwork(
    val track: InterlockingNetwork,
    val platforms: List<EmptyRunPlatPlatform> = emptyList(),
) {
    /** All platforms in canonical `TrackPlatform` ascending order. */
    private val orderedPlatforms: List<EmptyRunPlatPlatform> by lazy { platforms.sorted() }

    private val platformsByStation: Map<Long, List<EmptyRunPlatPlatform>> by lazy {
        orderedPlatforms.groupBy { it.station }
    }

    private val platformsByEdge: Map<Long, List<EmptyRunPlatPlatform>> by lazy {
        orderedPlatforms.groupBy { it.edge }
    }

    fun edge(id: Long): InterlockingEdge? = track.edge(id)

    fun node(id: Long): InterlockingNode? = track.node(id)

    fun platformsOf(station: Long): List<EmptyRunPlatPlatform> = platformsByStation[station].orEmpty()

    fun platformsOn(edge: Long): List<EmptyRunPlatPlatform> = platformsByEdge[edge].orEmpty()

    /** Berths of [station] that a train of [length] fits, forward then backward per platform (`GameWorld.berths(of:length:)`). */
    fun berths(ofStation: Long, length: Long): List<EmptyRunPlatBerth> =
        platformsOf(ofStation).flatMap { platform ->
            val edge = track.edge(platform.edge)
            if (platform.length >= length && edge != null) {
                listOf(
                    EmptyRunPlatBerth(InterlockingTraversal(platform.edge, InterlockingDirection.FORWARD), platform.end),
                    EmptyRunPlatBerth(InterlockingTraversal(platform.edge, InterlockingDirection.BACKWARD), edge.length - platform.start),
                )
            } else {
                emptyList()
            }
        }

    /** The traversal of [nextEdge] entered from [arrival], and its length, or `null` (`GameWorld.networkEntry(after:into:)`). */
    fun networkEntry(after: InterlockingTraversal, into: Long): Pair<InterlockingTraversal, Long>? {
        val arrivalEdge = track.edge(after.edge) ?: return null
        val nodeId = arrivalEdge.end(after.direction)
        val node = track.node(nodeId) ?: return null
        val exits = node.ends.firstOrNull { it.edge == after.edge }?.exits ?: return null
        if (into !in exits) return null
        val nextEdge = track.edge(into) ?: return null
        val traversal = nextEdge.traversalLeaving(nodeId) ?: return null
        return traversal to nextEdge.length
    }

    /** Traversals entered after the head's edge along [remainingEdges] (`GameWorld.pathAhead(of:)`). */
    fun pathAhead(position: EmptyRunPlatPosition?, remainingEdges: List<Long>): List<InterlockingTraversal> {
        var arrival = position?.traversal ?: return emptyList()
        val result = ArrayList<InterlockingTraversal>(remainingEdges.size)
        for (edge in remainingEdges) {
            val entry = networkEntry(arrival, edge) ?: break
            result.add(entry.first)
            arrival = entry.first
        }
        return result
    }

    /** Traversals behind [head] matching [trail] edges (`GameWorld.trailTraversals(behind:trail:)`). */
    fun trailTraversals(behind: InterlockingTraversal, trail: List<Long>): List<InterlockingTraversal>? {
        val headEdge = track.edge(behind.edge) ?: return null
        var node = edgeStart(headEdge, behind.direction)
        val traversals = ArrayList<InterlockingTraversal>(trail.size)
        for (id in trail) {
            val edge = track.edge(id) ?: return null
            val leaving = edge.traversalLeaving(node) ?: return null
            val traversal = reverseTraversal(leaving)
            traversals.add(traversal)
            node = edgeStart(edge, traversal.direction)
        }
        return traversals
    }

    /** Reverses [placement] where it stands (`GameWorld.turnedRound(_:)` / `reversedOnNetwork`). */
    fun turnedRound(placement: EmptyRunPlatPlacement): EmptyRunPlatPlacement {
        val traversal = placement.position.traversal
        val offset = placement.position.offset
        val trail = placement.trailEdges
        val length = placement.length
        val edgeLength = requireNotNull(track.edge(traversal.edge)) { "Unknown edge ${traversal.edge}." }.length
        if (length <= 0L) {
            return EmptyRunPlatPlacement(EmptyRunPlatPosition(reverseTraversal(traversal), edgeLength - offset), emptyList(), length)
        }
        val tailEdge = trailTraversals(traversal, trail)?.lastOrNull()
        if (tailEdge == null) {
            return EmptyRunPlatPlacement(EmptyRunPlatPosition(reverseTraversal(traversal), edgeLength - offset + length), emptyList(), length)
        }
        var before = offset
        for (i in 0 until trail.size - 1) {
            before = Math.addExact(before, requireNotNull(track.edge(trail[i])) { "Unknown edge ${trail[i]}." }.length)
        }
        val reversedTrail = trail.dropLast(1).reversed() + traversal.edge
        return EmptyRunPlatPlacement(EmptyRunPlatPosition(reverseTraversal(tailEdge), length - before), reversedTrail, length)
    }

    /** Updates [placement] after following [path] (`GameWorld.placement(_:after:)` / `networkTrail`). */
    fun placementAfter(placement: EmptyRunPlatPlacement, path: EmptyRunPlatPath): EmptyRunPlatPlacement {
        val traversal = placement.position.traversal
        val last = path.traversals.lastOrNull() ?: traversal
        val end = path.end ?: requireNotNull(track.edge(last.edge)) { "Unknown edge ${last.edge}." }.length
        val trail = networkTrail(traversal.edge, placement.trailEdges, path.traversals.map { it.edge }, end, placement.length)
        return EmptyRunPlatPlacement(EmptyRunPlatPosition(last, end), trail, placement.length)
    }

    /** Body trail edges after moving from [oldEdge] with [trail] through [entered] to [offset] (`GameWorld.networkTrail`). */
    fun networkTrail(oldEdge: Long, trail: List<Long>, entered: List<Long>, offset: Long, length: Long): List<Long> {
        if (length <= 0L) return emptyList()
        val history = ArrayList<Long>(trail.size + 1 + entered.size)
        history.addAll(trail.reversed())
        history.add(oldEdge)
        history.addAll(entered)
        history.removeAt(history.lastIndex)
        var covered = offset
        val result = ArrayList<Long>()
        for (edge in history.reversed()) {
            if (covered >= length) break
            result.add(edge)
            covered = Math.addExact(covered, requireNotNull(track.edge(edge)) { "Unknown edge $edge." }.length)
        }
        return result
    }

    /** Edge and chainage from `from` node where a spent-path train stands, or `null` (`GameWorld.standingPoint(of:)`). */
    fun standingPoint(position: EmptyRunPlatPosition?, remainingEdges: List<Long>, movementEnd: Long?): Pair<Long, Long>? {
        val pos = position ?: return null
        if (remainingEdges.isNotEmpty()) return null
        val edge = track.edge(pos.traversal.edge) ?: return null
        val expected = movementEnd ?: edge.length
        if (pos.offset != expected) return null
        val chainage = if (pos.traversal.direction == InterlockingDirection.FORWARD) pos.offset else edge.length - pos.offset
        return pos.traversal.edge to chainage
    }

    /** Sorted distinct station IDs the train is stopped at (`GameWorld.stationsStoppedAt(by:)`). */
    fun stationsStoppedAt(position: EmptyRunPlatPosition?, remainingEdges: List<Long>, movementEnd: Long?): List<Long> {
        val (edge, chainage) = standingPoint(position, remainingEdges, movementEnd) ?: return emptyList()
        return platformsOn(edge)
            .filter { it.start <= chainage && chainage <= it.end }
            .map { it.station }
            .distinct()
            .sorted()
    }

    /** Whether a train is stopped at [station] (`GameWorld.isStopped(_:at:)`). */
    fun isStopped(position: EmptyRunPlatPosition?, remainingEdges: List<Long>, movementEnd: Long?, station: Long): Boolean {
        val (edge, chainage) = standingPoint(position, remainingEdges, movementEnd) ?: return false
        return platformsOn(edge).any { it.station == station && it.start <= chainage && chainage <= it.end }
    }

    /** Stretches ahead along the train's path and whether it has positive movement (`GameWorld.routeStretches(of:)`). */
    fun routeStretches(position: EmptyRunPlatPosition?, remainingEdges: List<Long>, movementEnd: Long?): EmptyRunPlatRouteStretches {
        val pos = position ?: return EmptyRunPlatRouteStretches(emptyList(), moves = false)
        val length = track.edge(pos.traversal.edge)?.length ?: return EmptyRunPlatRouteStretches(emptyList(), moves = false)
        val ahead = pathAhead(pos, remainingEdges)
        val followed = ahead.size == remainingEdges.size
        fun lastStop(edgeLength: Long): Long = if (followed) movementEnd ?: edgeLength else edgeLength
        val last = ahead.lastOrNull()
        if (last == null) {
            val stop = lastStop(length)
            return EmptyRunPlatRouteStretches(
                listOf(EmptyRunPlatStretch(pos.traversal, pos.offset, maxOf(pos.offset, stop))),
                moves = stop > pos.offset,
            )
        }
        val stretches = ArrayList<EmptyRunPlatStretch>(ahead.size + 1)
        stretches.add(EmptyRunPlatStretch(pos.traversal, pos.offset, length))
        for (i in 0 until ahead.size - 1) {
            val next = ahead[i]
            stretches.add(EmptyRunPlatStretch(next, 0L, requireNotNull(track.edge(next.edge)).length))
        }
        stretches.add(EmptyRunPlatStretch(last, 0L, lastStop(requireNotNull(track.edge(last.edge)).length)))
        return EmptyRunPlatRouteStretches(stretches, moves = true)
    }

    /** Saturating length of the route ahead (`GameWorld.routeLength(of:)`). */
    fun routeLength(position: EmptyRunPlatPosition?, remainingEdges: List<Long>, movementEnd: Long?): Long {
        var left = 0L
        for (stretch in routeStretches(position, remainingEdges, movementEnd).stretches) {
            left = saturatingAdd(left, stretch.to - stretch.from)
        }
        return left
    }

    /** Stretches covered by a train's body from head back to tail (`GameWorld.bodyStretches(of:)`). */
    fun bodyStretches(position: EmptyRunPlatPosition?, trailEdges: List<Long>, length: Long): List<EmptyRunPlatStretch> {
        val pos = position ?: return emptyList()
        if (track.edge(pos.traversal.edge) == null) return emptyList()
        val stretches = ArrayList<EmptyRunPlatStretch>()
        stretches.add(EmptyRunPlatStretch(pos.traversal, maxOf(0L, pos.offset - length), pos.offset))
        var remaining = length - pos.offset
        for (behind in trailTraversals(pos.traversal, trailEdges).orEmpty()) {
            if (remaining <= 0L) break
            val edgeLength = requireNotNull(track.edge(behind.edge)).length
            stretches.add(EmptyRunPlatStretch(behind, maxOf(0L, edgeLength - remaining), edgeLength))
            remaining -= edgeLength
        }
        return stretches
    }

    companion object {
        fun reverseDirection(direction: InterlockingDirection): InterlockingDirection =
            if (direction == InterlockingDirection.FORWARD) InterlockingDirection.BACKWARD else InterlockingDirection.FORWARD

        fun reverseTraversal(traversal: InterlockingTraversal): InterlockingTraversal =
            InterlockingTraversal(traversal.edge, reverseDirection(traversal.direction))

        fun edgeStart(edge: InterlockingEdge, direction: InterlockingDirection): Long =
            if (direction == InterlockingDirection.FORWARD) edge.from else edge.to

        fun sumOrNull(a: Long, b: Long): Long? {
            val sum = a + b
            return if (((a xor sum) and (b xor sum)) < 0L) null else sum
        }

        fun saturatingAdd(a: Long, b: Long): Long {
            val sum = a + b
            val overflow = ((a xor sum) and (b xor sum)) < 0L
            return if (!overflow) sum else if (b < 0L) Long.MIN_VALUE else Long.MAX_VALUE
        }
    }
}

// endregion

// region EmptyRunPlatforms types

/** One call of a line run, in seconds of its service day (`LineRunTime`). */
internal data class EmptyRunPlatRunTime(val arrival: Long, val departure: Long)

/** Service-day departure hours filter (`LineRunHours`). */
internal data class EmptyRunPlatRunHours(val first: Long, val last: Long) {
    fun contains(run: EmptyRunPlatLineRun): Boolean {
        val departure = run.times[0].departure
        return first <= departure && departure <= last
    }
}

/** One run of a line's real timetable (`LineRun`, decisions 133, 535, 605, 1304). */
internal data class EmptyRunPlatLineRun(
    val from: Int,
    val to: Int,
    val times: List<EmptyRunPlatRunTime>,
    val days: Int = EVERY_DAY,
    val way: EmptyRunPlatRingDirection? = null,
    val passes: List<Int> = emptyList(),
    val lane: EmptyRunPlatLane? = null,
) {
    /** Calls along a non-ring line (`LineRun.calls`). */
    val calls: List<Int>
        get() {
            val along = if (from < to) (from..to).toList() else (to..from).reversed().toList()
            return if (passes.isEmpty()) along else along.filter { it !in passes }
        }

    /** Calls along a line with [stopCount] stops, supporting rings (`LineRun.calls(stopCount:)`). */
    fun calls(stopCount: Int): List<Int> {
        if (way == null || stopCount <= 0) return calls
        val along = stopsAlong(stopCount)
        return if (passes.isEmpty()) along else along.filter { it !in passes }
    }

    private fun stopsAlong(stopCount: Int): List<Int> {
        val ringWay = way
        if (ringWay == null || stopCount <= 0) return if (from < to) (from..to).toList() else (to..from).reversed().toList()
        val step = if (ringWay == EmptyRunPlatRingDirection.INNER) 1 else stopCount - 1
        val legs = ringLegs(from, to, ringWay, stopCount)
        return (0..legs).map { (from + it * step) % stopCount }
    }

    /** Last second any call of this run is timed at (`LineRun.lastSecond`). */
    val lastSecond: Long?
        get() {
            val first = times.firstOrNull() ?: return null
            var last = maxOf(first.arrival, first.departure)
            for (i in 1 until times.size) {
                last = maxOf(last, maxOf(times[i].arrival, times[i].departure))
            }
            return last
        }

    /** Whether this run runs on game [day] (`LineRun.runs(onDay:)`). */
    fun runsOnDay(day: Long): Boolean = (days and (1 shl weekday(day))) != 0

    /** First departure second on game [day] (`LineRun.start(onDay:)`). */
    fun startOnDay(day: Long): Long = Math.addExact(Math.multiplyExact(day, GameTime.SECONDS_PER_DAY), times[0].departure)

    companion object {
        const val EVERY_DAY: Int = 0b111_1111
        const val LATEST_DISPATCH: Long = 30L * GameTime.SECONDS_PER_MINUTE
        const val TERMINAL_MINIMUM_DWELL: Long = 42L

        /** Game day weekday: 0 Sunday .. 6 Saturday (`StationDemand.weekday(ofDay:)`). */
        fun weekday(day: Long): Int = (((day % 7L) + 8L) % 7L).toInt()

        fun ringLegs(from: Int, to: Int, way: EmptyRunPlatRingDirection, stopCount: Int): Int {
            val difference = if (way == EmptyRunPlatRingDirection.INNER) to - from else from - to
            val legs = ((difference % stopCount) + stopCount) % stopCount
            return if (legs == 0) stopCount else legs
        }

        /** Whether a run whose [lastSecond] is known fits in a clock on [onDay] (`LineRun.fits(lastSecond:onDay:)`). */
        fun fits(lastSecond: Long?, onDay: Long): Boolean {
            val base = try {
                Math.multiplyExact(onDay, GameTime.SECONDS_PER_DAY)
            } catch (_: ArithmeticException) {
                return false
            }
            if (lastSecond == null) return false
            val margin = Math.addExact(Math.addExact(Math.addExact(lastSecond, LATEST_DISPATCH), TERMINAL_MINIMUM_DWELL), 1L)
            return EmptyRunPlatNetwork.sumOrNull(base, margin) != null
        }
    }
}

/** Per-line run lookup index (`LineRunIndex`, decisions 1306 and 1404). */
internal class EmptyRunPlatLineRunIndex(val runs: List<EmptyRunPlatLineRun>) {
    val byFirstStop: Map<Int, List<Int>>
    val lastSeconds: List<Long?>

    init {
        val stops = HashMap<Int, MutableList<Int>>()
        for (index in runs.indices) {
            if (runs[index].times.isNotEmpty()) {
                stops.getOrPut(runs[index].from) { mutableListOf() }.add(index)
            }
        }
        byFirstStop = stops
        lastSeconds = runs.map { it.lastSecond }
    }
}

/** A service pattern on a line (`LinePattern`, slice read by empty-run platform rules). */
internal data class EmptyRunPlatPattern(
    val calls: List<Int>,
    val routePreferences: List<EmptyRunPlatRoutePreference> = emptyList(),
    val trains: List<Long> = emptyList(),
)

/** A service line snapshot as read by empty-run platform rules (`ServiceLine`). */
internal data class EmptyRunPlatLine(
    val id: Long,
    val stops: List<Long>,
    val routePreferences: List<EmptyRunPlatRoutePreference> = emptyList(),
    val patterns: List<EmptyRunPlatPattern> = emptyList(),
    val trains: List<Long> = emptyList(),
    val isRing: Boolean = false,
    val runs: List<EmptyRunPlatLineRun> = emptyList(),
    val runDays: List<Long?> = emptyList(),
    val runHours: EmptyRunPlatRunHours? = null,
) {
    val hasRuns: Boolean get() = runs.isNotEmpty()
    val serviceCount: Int get() = 1 + patterns.size

    fun sends(run: EmptyRunPlatLineRun): Boolean = runHours?.contains(run) ?: true

    fun routesOfService(service: Int): List<EmptyRunPlatRoutePreference> =
        if (service == 0) routePreferences else patterns[service - 1].routePreferences

    fun trainsOfService(service: Int): List<Long> =
        if (service == 0) trains else patterns[service - 1].trains

    fun callsOfService(service: Int): List<Int> =
        if (service == 0) stops.indices.toList() else patterns[service - 1].calls

    fun callsOf(run: EmptyRunPlatLineRun): List<Int> = run.calls(stops.size)

    fun ringCalls(direction: EmptyRunPlatRingDirection): List<Int> = when (direction) {
        EmptyRunPlatRingDirection.INNER -> stops.indices.toList() + 0
        EmptyRunPlatRingDirection.OUTER -> listOf(0) + (1 until stops.size).reversed() + 0
    }

    fun routeOrder(service: Int, direction: EmptyRunPlatRingDirection = EmptyRunPlatRingDirection.INNER): List<Int> {
        if (isRing) return ringCalls(direction)
        val calls = callsOfService(service)
        return calls + calls.dropLast(1).reversed()
    }

    fun runsLeaving(stop: Int, index: EmptyRunPlatLineRunIndex): List<Int> = index.byFirstStop[stop].orEmpty()
}

/** A train snapshot as read by empty-run platform rules (`Train`). */
internal data class EmptyRunPlatTrain(
    val id: Long,
    val length: Long = 0L,
    val position: EmptyRunPlatPosition? = null,
    val trailEdges: List<Long> = emptyList(),
    val movementRate: Long = 0L,
    val movementEdges: List<Long> = emptyList(),
    val movementCursor: Int = 0,
    val movementEnd: Long? = null,
    val timetable: List<EmptyRunPlatScheduledStop> = emptyList(),
    val timetablePeriod: Long? = null,
    val execution: EmptyRunPlatExecution? = null,
    val times: EmptyRunPlatServiceTimes? = null,
    val isDeadheading: Boolean = false,
) {
    val placement: EmptyRunPlatPlacement?
        get() = position?.let { EmptyRunPlatPlacement(it, trailEdges, length) }

    val remainingEdges: List<Long>
        get() = if (movementEdges.isEmpty()) emptyList() else movementEdges.subList(movementCursor, movementEdges.size)

    fun scheduledArrival(stop: Int, cycle: Long): GameTime {
        val arrival = timetable[stop].arrival
        val period = timetablePeriod
        return if (cycle > 0L && period != null) GameTime(arrival.seconds + cycle * period) else arrival
    }

    fun scheduledDeparture(stop: Int, cycle: Long): GameTime {
        val departure = timetable[stop].departure
        val period = timetablePeriod
        return if (cycle > 0L && period != null) GameTime(departure.seconds + cycle * period) else departure
    }

    fun callBefore(stop: Int, cycle: Long): Pair<Int, Long>? = when {
        stop > 0 -> (stop - 1) to cycle
        cycle > 0L -> (timetable.size - 1) to (cycle - 1L)
        else -> null
    }
}

/** World snapshot read by empty-run platform rules. */
internal data class EmptyRunPlatWorld(
    val network: EmptyRunPlatNetwork,
    /** Station ID -> `isDepot`; missing stations are absent (`station(id:) == nil`). */
    val stationIsDepot: Map<Long, Boolean>,
    val lines: List<EmptyRunPlatLine>,
    val trains: List<EmptyRunPlatTrain>,
    val now: GameTime,
    val isTrafficControlEnabled: Boolean,
) {
    private val trainIndicesById: Map<Long, Int> by lazy {
        val map = HashMap<Long, Int>(trains.size)
        for (i in trains.indices) map.putIfAbsent(trains[i].id, i)
        map
    }

    fun trainIndexFast(id: Long): Int? = trainIndicesById[id]

    fun trainById(id: Long): EmptyRunPlatTrain? = trainIndexFast(id)?.let { trains[it] }
}

internal data class EmptyRunPlatOwnBerthsKey(
    val line: Long,
    val station: Long,
    val length: Long,
    val lane: EmptyRunPlatLane?,
)

internal data class EmptyRunPlatLineAgainstKey(
    val line: Long,
    val length: Long,
)

internal data class EmptyRunPlatQueryKey(
    val start: InterlockingTraversal,
    val offset: Long,
    val station: Long,
    val length: Long,
    val eligible: Set<EmptyRunPlatBerth>,
    val keepingLeft: Boolean,
    val withLine: Long?,
)

/** Mutable per-step cache mirroring `GameWorld.PathMemo` for empty-run platform queries. */
internal class EmptyRunPlatMemo {
    val ownBerths: MutableMap<EmptyRunPlatOwnBerthsKey, Set<EmptyRunPlatBerth>?> = HashMap()
    val lanedLines: MutableMap<Long, Boolean> = HashMap()
    val against: MutableMap<EmptyRunPlatLineAgainstKey, Set<InterlockingTraversal>> = HashMap()
    val found: MutableMap<EmptyRunPlatQueryKey, EmptyRunPlatPath?> = HashMap()
    private val runIndexes: MutableMap<Long, EmptyRunPlatLineRunIndex> = HashMap()
    private var cachedLines: List<EmptyRunPlatLine>? = null
    private val trainLineIndices: MutableMap<Long, Int> = HashMap()

    fun runIndex(of: EmptyRunPlatLine): EmptyRunPlatLineRunIndex {
        val known = runIndexes[of.id]
        if (known != null && known.runs == of.runs) return known
        val created = EmptyRunPlatLineRunIndex(of.runs)
        runIndexes[of.id] = created
        return created
    }

    /** `TrainLineIndex.index(of:in:)`: first line index with the ID of the first line holding [trainId]. */
    fun assignedLineIndex(trainId: Long, lines: List<EmptyRunPlatLine>): Int? {
        if (cachedLines != lines) {
            trainLineIndices.clear()
            val firstById = HashMap<Long, Int>()
            for ((index, line) in lines.withIndex()) {
                val foundIndex = firstById.getOrPut(line.id) { index }
                for (service in 0 until line.serviceCount) {
                    for (t in line.trainsOfService(service)) {
                        trainLineIndices.putIfAbsent(t, foundIndex)
                    }
                }
            }
            cachedLines = lines
        }
        return trainLineIndices[trainId]
    }
}

/** World-derived pathfinding, direction, platform-list and rerouting callbacks for [EmptyRunPlatformsEngine]. */
internal interface EmptyRunPlatContext {
    fun path(
        from: EmptyRunPlatPosition,
        toStation: Long,
        length: Long,
        eligible: Set<EmptyRunPlatBerth>,
        keepingLeft: Boolean,
        memo: EmptyRunPlatMemo,
    ): EmptyRunPlatPath?

    fun oneWayAgainst(line: EmptyRunPlatLine, length: Long): Set<InterlockingTraversal>

    fun trafficPath(
        from: EmptyRunPlatPosition,
        toStation: Long,
        length: Long,
        eligible: Set<EmptyRunPlatBerth>,
        forbidden: Set<InterlockingTraversal>,
    ): EmptyRunPlatPath?

    fun platformList(train: EmptyRunPlatTrain, stop: Int, memo: EmptyRunPlatMemo): List<EmptyRunPlatPlatform>?

    fun rerouted(candidate: EmptyRunPlatTrain, along: EmptyRunPlatPath, stop: Int, cycle: Long): EmptyRunPlatTrain

    /** Defaults to computing lateness from [EmptyRunPlatWorld.now] and [EmptyRunPlatTrain.times] (`GameWorld.lateness(of:)`). */
    fun lateness(world: EmptyRunPlatWorld, trainId: Long): Long? =
        world.trainById(trainId)?.let { EmptyRunPlatformsEngine.lateness(it, world.now) }
}

// endregion

/** The empty-run own platform and lane rules of decisions 1286 and 1398 (`EmptyRunPlatforms.swift`). */
internal object EmptyRunPlatformsEngine {
    /**
     * Berths of [station] that an empty run of [line] (a train [length] long)
     * keeps to; `null` when it may stop at any (`GameWorld.ownBerths(of:at:length:lane:memo:)`).
     */
    fun ownBerths(
        world: EmptyRunPlatWorld,
        line: EmptyRunPlatLine,
        station: Long,
        length: Long,
        lane: EmptyRunPlatLane? = null,
        memo: EmptyRunPlatMemo,
        context: EmptyRunPlatContext,
    ): Set<EmptyRunPlatBerth>? {
        val key = EmptyRunPlatOwnBerthsKey(line.id, station, length, lane)
        if (key in memo.ownBerths) return memo.ownBerths[key]
        var worked = workedOutOwnBerths(world, line, station, length, lane, memo, context)
        if (lane != null) {
            val whole = ownBerths(world, line, station, length, lane = null, memo = memo, context = context)
            if (worked != null && whole != null) {
                val kept = worked.intersect(whole)
                worked = if (kept.isEmpty()) whole else kept
            } else if (worked == null) {
                worked = whole
            }
        }
        memo.ownBerths[key] = worked
        return worked
    }

    /**
     * [ownBerths] for [train]'s assigned line and (decision 1398) the lane of
     * the run its empty run to [station] is for; `null` for a train of no line
     * (`GameWorld.ownBerths(of:at:memo:)`).
     */
    fun ownBerths(
        world: EmptyRunPlatWorld,
        train: EmptyRunPlatTrain,
        station: Long,
        memo: EmptyRunPlatMemo,
        context: EmptyRunPlatContext,
    ): Set<EmptyRunPlatBerth>? {
        val index = memo.assignedLineIndex(train.id, world.lines) ?: return null
        val line = world.lines[index]
        val lane = emptyRunLane(world, train, line, station, memo, context)
        return ownBerths(world, line, station, train.length, lane, memo, context)
    }

    private fun workedOutOwnBerths(
        world: EmptyRunPlatWorld,
        line: EmptyRunPlatLine,
        station: Long,
        length: Long,
        lane: EmptyRunPlatLane?,
        memo: EmptyRunPlatMemo,
        context: EmptyRunPlatContext,
    ): Set<EmptyRunPlatBerth>? {
        val routes = ArrayList<EmptyRunPlatRoutePreference>()
        for (service in 0 until line.serviceCount) routes.addAll(line.routesOfService(service))
        if (routes.none { it.alternates.isNotEmpty() } || world.stationIsDepot[station] != false) return null
        val stops = line.stops.indices.filter { line.stops[it] == station }
        if (stops.isEmpty()) return null
        val all = world.network.berths(station, length)
        val into = routes.filter { it.to in stops }
        val taken = if (lane != null) preferences(routes, line, lane) else routes
        val own: List<EmptyRunPlatBerth>
        if (into.any { it.alternates.isNotEmpty() }) {
            // Rule 1: the platforms its legs into the stop name.
            val leading = if (lane == null) into else taken.filter { it.to in stops }
            val named = leading.flatMap { listOf(it.platform) + it.alternates }.toSet()
            own = all.filter { berth -> named.any { stands(world.network, berth, it) } }
        } else {
            // Rule 2: a way on to a platform of the list of a leg on.
            val ahead = HashMap<Long, MutableSet<EmptyRunPlatBerth>>()
            for ((from, to) in legsOn(line, stops, lane)) {
                val lists = taken.filter { it.from == from && it.to == to && it.alternates.isNotEmpty() }
                if (lists.isEmpty()) return null
                val named = lists.flatMap { listOf(it.platform) + it.alternates }.toSet()
                val next = line.stops[to]
                ahead.getOrPut(next) { HashSet() }
                    .addAll(world.network.berths(next, length).filter { berth -> named.any { stands(world.network, berth, it) } })
            }
            if (ahead.isEmpty()) return null
            val targets = ahead.entries.sortedBy { it.key }
            own = all.filter { berth ->
                val standing = EmptyRunPlatPlacement(EmptyRunPlatPosition(berth.traversal, berth.offset), emptyList(), length)
                val turned = world.network.turnedRound(standing)
                listOf(standing, turned).any { placement ->
                    targets.any { (nextStation, eligible) ->
                        context.path(placement.position, nextStation, length, eligible, keepingLeft = false, memo = memo) != null
                    }
                }
            }
        }
        if (own.isEmpty() || own.size >= all.size) return null
        return own.toSet()
    }

    /** Whether a train at [berth] stands at [platform] (`GameWorld.stands(_:at:)`). */
    fun stands(network: EmptyRunPlatNetwork, berth: EmptyRunPlatBerth, platform: EmptyRunPlatPlatform): Boolean {
        if (berth.traversal.edge != platform.edge) return false
        val edge = network.edge(platform.edge) ?: return false
        val expected = if (berth.traversal.direction == InterlockingDirection.FORWARD) platform.end else edge.length - platform.start
        return berth.offset == expected
    }

    /**
     * Preferences of [line] among [routes] taken by runs of [lane]
     * (`GameWorld.preferences(_:of:takenBy:)`, decision 1398).
     */
    fun preferences(
        routes: List<EmptyRunPlatRoutePreference>,
        line: EmptyRunPlatLine,
        lane: EmptyRunPlatLane,
    ): List<EmptyRunPlatRoutePreference> {
        val driven = HashSet<Pair<Int, Int>>()
        val seen = HashSet<List<Int>>()
        for (run in line.runs) {
            if (run.lane != lane) continue
            val calls = line.callsOf(run)
            if (!seen.add(calls)) continue
            for (i in 0 until calls.size - 1) {
                driven.add(calls[i] to calls[i + 1])
            }
        }
        val named = routes.filter { it.lane == lane }.map { it.from to it.to }.toSet()
        return routes.filter { route ->
            val leg = route.from to route.to
            leg in driven && (route.lane == lane || (route.lane == null && leg !in named))
        }
    }

    /** Whether [line] has runs, a laned run, and a laned preference (`GameWorld.hasLanes(_:memo:)`). */
    fun hasLanes(line: EmptyRunPlatLine, memo: EmptyRunPlatMemo): Boolean {
        memo.lanedLines[line.id]?.let { return it }
        val laned = line.hasRuns && line.routePreferences.any { it.lane != null } && line.runs.any { it.lane != null }
        memo.lanedLines[line.id] = laned
        return laned
    }

    /**
     * The lane of the run that [train] of [line] runs empty to [station] for
     * (`GameWorld.emptyRunLane(of:on:to:memo:)`, decision 1398).
     */
    fun emptyRunLane(
        world: EmptyRunPlatWorld,
        train: EmptyRunPlatTrain,
        line: EmptyRunPlatLine,
        station: Long,
        memo: EmptyRunPlatMemo,
        context: EmptyRunPlatContext,
    ): EmptyRunPlatLane? {
        if (!hasLanes(line, memo)) return null
        val stop = line.stops.indexOf(station)
        if (stop < 0) return null
        val now = world.now.seconds
        val today = GameTime.floorDivide(now, GameTime.SECONDS_PER_DAY)
        val index = memo.runIndex(line)
        val pending = ArrayList<Pair<Long, Int>>()
        for (place in line.runsLeaving(stop, index)) {
            val run = line.runs[place]
            if (!line.sends(run)) continue
            for (day in (today - 2L)..(today + 1L)) {
                if (day >= 0L && run.runsOnDay(day) && (line.runDays.getOrNull(place) ?: -1L) < day &&
                    EmptyRunPlatLineRun.fits(index.lastSeconds[place], day)
                ) {
                    val start = run.startOnDay(day)
                    if (Math.addExact(start, EmptyRunPlatLineRun.LATEST_DISPATCH) >= now) {
                        pending.add(start to place)
                    }
                }
            }
        }
        if (pending.isEmpty()) return null
        pending.sortWith(compareBy({ it.first }, { it.second }))

        val onItsWay = train.execution != null && train.timetable.lastOrNull()?.station == station
        val due = if (onItsWay) train.timetable.lastOrNull()?.arrival?.seconds ?: Long.MAX_VALUE else Long.MAX_VALUE
        val ahead = ArrayList<Long>()
        for (id in line.trains) {
            if (id == train.id) continue
            val other = world.trainById(id) ?: continue
            if (other.execution == null) {
                if (other.placement != null && other.movementRate > 0L &&
                    world.network.isStopped(other.position, other.remainingEdges, other.movementEnd, station)
                ) {
                    ahead.add(now)
                }
                continue
            }
            val last = other.timetable.lastOrNull()
            if (last == null || last.station != station) continue
            if (other.isDeadheading) {
                val otherArrival = last.arrival.seconds
                if (otherArrival < due || (otherArrival == due && id < train.id)) {
                    ahead.add(Long.MIN_VALUE)
                }
            } else {
                var arrival = last.arrival.seconds
                if (world.isTrafficControlEnabled) {
                    val late = context.lateness(world, id)
                    if (late != null && late > 0L) {
                        arrival = EmptyRunPlatNetwork.saturatingAdd(arrival, late)
                    }
                }
                ahead.add(arrival)
            }
        }
        ahead.sort()
        var next = 0
        for ((start, run) in pending) {
            if (next < ahead.size && ahead[next] <= start) {
                next += 1
            } else {
                return line.runs[run].lane
            }
        }
        return null
    }

    /**
     * Whether [other], on its way to end at [station], takes none of the room
     * of a train kept to [own] (`GameWorld.keepsClear(_:of:at:memo:)`,
     * decisions 1286 and 1398).
     */
    fun keepsClear(
        world: EmptyRunPlatWorld,
        other: EmptyRunPlatTrain,
        own: Set<EmptyRunPlatBerth>?,
        station: Long,
        memo: EmptyRunPlatMemo,
        context: EmptyRunPlatContext,
    ): Boolean {
        if (own == null) return false
        if (other.isDeadheading) {
            val theirs = ownBerths(world, other, station, memo, context) ?: return false
            return own.none { it in theirs }
        }
        if (!world.isTrafficControlEnabled) return false
        val last = other.timetable.lastIndex
        if (last < 0 || other.timetable[last].station != station) return false
        val named = context.platformList(other, last, memo) ?: return false
        return own.none { berth -> named.any { stands(world.network, berth, it) } }
    }

    /** Distinct directed legs [line]'s services take from [stops], sorted ascending (`GameWorld.legsOn(of:from:lane:)`). */
    fun legsOn(line: EmptyRunPlatLine, stops: List<Int>, lane: EmptyRunPlatLane? = null): List<Pair<Int, Int>> {
        val orders = ArrayList<List<Int>>()
        when {
            line.hasRuns -> {
                val seen = HashSet<List<Int>>()
                for (run in line.runs) {
                    if (lane != null && run.lane != lane) continue
                    val calls = line.callsOf(run)
                    if (seen.add(calls)) orders.add(calls)
                }
            }
            line.isRing -> {
                for (dir in EmptyRunPlatRingDirection.entries) orders.add(line.ringCalls(dir))
            }
            else -> {
                for (service in 0 until line.serviceCount) orders.add(line.routeOrder(service))
            }
        }
        val legs = HashSet<Pair<Int, Int>>()
        for (order in orders) {
            for (i in 0 until order.size - 1) {
                val from = order[i]
                val to = order[i + 1]
                if (from != to && from in stops) legs.add(from to to)
            }
        }
        return legs.sortedWith(compareBy({ it.first }, { it.second }))
    }

    /** The berth [path], starting along [first], ends at; `null` if its last edge is absent (`GameWorld.berth(endingAt:from:)`). */
    fun berthEndingAt(network: EmptyRunPlatNetwork, path: EmptyRunPlatPath, first: InterlockingTraversal): EmptyRunPlatBerth? {
        val last = path.traversals.lastOrNull() ?: first
        val edge = network.edge(last.edge) ?: return null
        return EmptyRunPlatBerth(last, path.end ?: edge.length)
    }

    /**
     * [path] to [station] for [train] run empty there, or [ownWay] to [own]
     * when reachable (`GameWorld.keptToOwnBerths(_:from:toStation:for:own:memo:)`).
     */
    fun keptToOwnBerths(
        world: EmptyRunPlatWorld,
        path: EmptyRunPlatPath,
        start: EmptyRunPlatPosition,
        station: Long,
        train: EmptyRunPlatTrain,
        own: Set<EmptyRunPlatBerth>?,
        memo: EmptyRunPlatMemo,
        context: EmptyRunPlatContext,
    ): EmptyRunPlatPath {
        if (own == null || path.distance <= 0L) return path
        return ownWay(world, start, station, train, own, memo, context) ?: path
    }

    /**
     * Way from [start] to one of [eligible]: shortest off one-way-against track
     * first, else shortest keeping left (`GameWorld.ownWay(from:toStation:for:eligible:memo:)`).
     */
    fun ownWay(
        world: EmptyRunPlatWorld,
        start: EmptyRunPlatPosition,
        station: Long,
        train: EmptyRunPlatTrain,
        eligible: Set<EmptyRunPlatBerth>,
        memo: EmptyRunPlatMemo,
        context: EmptyRunPlatContext,
    ): EmptyRunPlatPath? {
        val index = memo.assignedLineIndex(train.id, world.lines)
        if (index != null) {
            val line = world.lines[index]
            val query = EmptyRunPlatQueryKey(
                start = start.traversal,
                offset = start.offset,
                station = station,
                length = train.length,
                eligible = eligible,
                keepingLeft = true,
                withLine = line.id,
            )
            val found: EmptyRunPlatPath? = if (query in memo.found) {
                memo.found[query]
            } else {
                val key = EmptyRunPlatLineAgainstKey(line.id, train.length)
                val against = memo.against.getOrPut(key) { context.oneWayAgainst(line, train.length) }
                val computed = if (against.isEmpty()) {
                    null
                } else {
                    context.trafficPath(start, station, train.length, eligible, forbidden = against)
                }
                memo.found[query] = computed
                computed
            }
            if (found != null) return found
        }
        return context.path(start, station, train.length, eligible, keepingLeft = true, memo = memo)
    }

    /** Whether [path] from [start] ends at one of [own]; `true` with no [own] (`GameWorld.endsAtOwnBerth(_:from:own:)`). */
    fun endsAtOwnBerth(
        network: EmptyRunPlatNetwork,
        path: EmptyRunPlatPath,
        start: EmptyRunPlatPosition,
        own: Set<EmptyRunPlatBerth>?,
    ): Boolean {
        if (own == null) return true
        val ends = berthEndingAt(network, path, start.traversal) ?: return true
        return ends in own
    }

    /**
     * Departures of empty run [candidate] to each platform of its own berths
     * (`GameWorld.ownDepartures(of:stop:cycle:memo:)`, decisions 1286 and 1398).
     */
    fun ownDepartures(
        world: EmptyRunPlatWorld,
        candidate: EmptyRunPlatTrain,
        stop: Int,
        cycle: Long,
        memo: EmptyRunPlatMemo,
        context: EmptyRunPlatContext,
    ): List<EmptyRunPlatTrain>? {
        if (!candidate.isDeadheading || stop !in candidate.timetable.indices) return null
        val position = candidate.position ?: return null
        val station = candidate.timetable[stop].station
        val own = ownBerths(world, candidate, station, memo, context) ?: return null
        val departures = ArrayList<EmptyRunPlatTrain>()
        val bound = berthBound(world.network, candidate)?.takeIf { it in own }
        if (bound != null) departures.add(candidate)
        for (platform in world.network.platformsOf(station)) {
            val there = own.filter { stands(world.network, it, platform) }.toSet()
            if (there.isEmpty() || (bound != null && bound in there)) continue
            val path = ownWay(world, position, station, candidate, there, memo, context)
            if (path == null || path.distance <= 0L) continue
            departures.add(context.rerouted(candidate, path, stop, cycle))
        }
        return departures.ifEmpty { null }
    }

    /** The berth the way [train] is on ends at, or `null` (`GameWorld.berthBound(for:)`, decision 1398). */
    fun berthBound(network: EmptyRunPlatNetwork, train: EmptyRunPlatTrain): EmptyRunPlatBerth? {
        val traversal = train.position?.traversal ?: return null
        val ahead = network.pathAhead(train.position, train.remainingEdges)
        if (ahead.size != train.remainingEdges.size) return null
        val last = ahead.lastOrNull() ?: traversal
        val edge = network.edge(last.edge) ?: return null
        return EmptyRunPlatBerth(last, train.movementEnd ?: edge.length)
    }

    /** Exact lateness of [train] at [now] (`GameWorld.lateness(of:)`, Stage W2b). */
    fun lateness(train: EmptyRunPlatTrain, now: GameTime): Long? {
        val execution = train.execution ?: return null
        val times = train.times ?: return null
        return when (execution) {
            is EmptyRunPlatExecution.WaitingAtStop -> {
                val departure = train.scheduledDeparture(execution.stop, execution.cycle)
                if (now > departure) return gap(departure, now)
                val arrival = train.scheduledArrival(execution.stop, execution.cycle)
                if (times.arrival < arrival) -gap(times.arrival, arrival) else 0L
            }
            is EmptyRunPlatExecution.TravellingToStop -> {
                var late = 0L
                val left = times.departure
                val previous = train.callBefore(execution.stop, execution.cycle)
                if (left != null && previous != null) {
                    late = maxOf(late, gap(train.scheduledDeparture(previous.first, previous.second), left))
                }
                val arrival = train.scheduledArrival(execution.stop, execution.cycle)
                if (now > arrival) {
                    late = maxOf(late, gap(arrival, now))
                }
                late
            }
        }
    }

    /** `to - from` clamped to `[Long.MIN_VALUE + 1, Long.MAX_VALUE]` (`GameWorld.gap(from:to:)`). */
    fun gap(from: GameTime, to: GameTime): Long {
        val diff = to.seconds - from.seconds
        val overflow = ((to.seconds xor from.seconds) and (to.seconds xor diff)) < 0L
        return if (overflow) {
            if (to.seconds > from.seconds) Long.MAX_VALUE else Long.MIN_VALUE + 1L
        } else {
            diff
        }
    }
}
