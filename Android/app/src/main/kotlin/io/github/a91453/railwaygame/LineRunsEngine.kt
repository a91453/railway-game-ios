package io.github.a91453.railwaygame

/*
 * Decision 2192 (Android port of decisions 133, 149, 323, 535, 556, 570, 605,
 * 878, 1101, 1150, 1304 and 1306): real-timetable line runs, run hours, lanes,
 * express passes, ring arcs/paths, stretches, run headway, due runs, next run
 * change, run-trip planning, ring facing, ready-train selection, held run
 * starts, and strict save JSON coding — a 1:1 port of
 * `Sources/GameCore/Railway/LineRuns.swift`.
 *
 * Pure values, whole numbers only: all new types are nested inside
 * [LineRunsEngine] to guarantee zero top-level symbol collisions. GameCore
 * remains the sole authority for a running game; change iOS first (tests lock
 * the Swift source).
 */

/** Real-timetable line run rules (`LineRuns.swift`). */
internal object LineRunsEngine {
    /** Minutes in a game day (`GameTime.minutesPerDay`). */
    const val MINUTES_PER_DAY: Long = 24L * 60L

    /** Minimum headway in minutes (`ServiceLine.minimumHeadwayMinutes`). */
    const val MINIMUM_HEADWAY_MINUTES: Long = 2L

    /** Every day of the week (`LineRun.everyDay`). */
    const val EVERY_DAY: Int = 0b111_1111

    /** How long before first departure a run sends its train out: 5 minutes (`LineRun.earliestDispatch`). */
    const val EARLIEST_DISPATCH: Long = 5L * GameTime.SECONDS_PER_MINUTE

    /** How late after first departure a run still sends a train out: 30 minutes (`LineRun.latestDispatch`). */
    const val LATEST_DISPATCH: Long = 30L * GameTime.SECONDS_PER_MINUTE

    /** A run's times end before the second midnight (`LineRun.latestSecond`). */
    const val LATEST_SECOND: Long = 2L * GameTime.SECONDS_PER_DAY

    /**
     * Which of a line's runs it sends out by first departure
     * (`LineRunHours`, decision 1150).
     */
    data class LineRunHours(
        val first: Long,
        val last: Long,
    ) : MultiRegionEncodable {
        /** From second 0 to before the second midnight (`LineRunHours.isValid`). */
        val isValid: Boolean
            get() = 0L <= first && first <= last && last < LATEST_SECOND

        /** Whether [run] sets off within these hours (`LineRunHours.contains(_:)`). */
        fun contains(run: LineRun): Boolean {
            val departure = run.times[0].departure
            return first <= departure && departure <= last
        }

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "first" to MultiRegionJson.number(first),
            "last" to MultiRegionJson.number(last),
        )

        companion object {
            /** Matches Swift's synthesized `Codable` on `LineRunHours`. */
            fun fromJson(json: JsonValue): LineRunHours {
                val container = MultiRegionJsonObject(json)
                return LineRunHours(
                    first = container.long("first"),
                    last = container.long("last"),
                )
            }

            fun fromJson(text: String): LineRunHours = fromJson(MultiRegionJson.parse(text))
        }
    }

    /** Which of a four-track line's lanes a run takes (`RunLane`, decision 1304). */
    enum class RunLane(override val rawValue: String) : MultiRegionRawValue {
        LOCAL("local"),
        EXPRESS("express"),
        ;

        fun toEmptyRunPlat(): EmptyRunPlatLane = when (this) {
            LOCAL -> EmptyRunPlatLane.LOCAL
            EXPRESS -> EmptyRunPlatLane.EXPRESS
        }

        companion object {
            fun fromEmptyRunPlat(lane: EmptyRunPlatLane): RunLane = when (lane) {
                EmptyRunPlatLane.LOCAL -> LOCAL
                EmptyRunPlatLane.EXPRESS -> EXPRESS
            }

            fun fromJson(json: JsonValue): RunLane = MultiRegionJson.asEnum(json)
        }
    }

    /** One call of a run in seconds of its service day (`LineRunTime`). */
    data class LineRunTime(
        val arrival: Long,
        val departure: Long,
    )

    /** One train of a line's real timetable (`LineRun`, decisions 133, 535, 605, 1304). */
    data class LineRun(
        val from: Int,
        val to: Int,
        val times: List<LineRunTime>,
        val days: Int = EVERY_DAY,
        val way: EmptyRunPlatRingDirection? = null,
        val passes: List<Int> = emptyList(),
        val lane: RunLane? = null,
    ) : MultiRegionEncodable {
        /** The stops called at on a non-ring line (`LineRun.calls`). */
        val calls: List<Int>
            get() {
                val along = if (from < to) (from..to).toList() else (to..from).reversed().toList()
                return if (passes.isEmpty()) along else along.filter { it !in passes }
            }

        /** The stops called at on a line with [stopCount] stops (`LineRun.calls(stopCount:)`). */
        fun calls(stopCount: Int): List<Int> {
            if (way == null || stopCount <= 0) return calls
            val along = stopsAlong(stopCount)
            return if (passes.isEmpty()) along else along.filter { it !in passes }
        }

        /** Every stop run through, calling or passing (`LineRun.stopsAlong(stopCount:)`). */
        fun stopsAlong(stopCount: Int): List<Int> {
            val w = way
            if (w == null || stopCount <= 0) {
                return if (from < to) (from..to).toList() else (to..from).reversed().toList()
            }
            val step = if (w == EmptyRunPlatRingDirection.INNER) 1 else stopCount - 1
            val legs = ringLegs(from = from, to = to, way = w, stopCount = stopCount)
            return (0..legs).map { (from + it * step) % stopCount }
        }

        /** Whether the run goes outbound (or inner on a ring) (`LineRun.isOutbound`). */
        val isOutbound: Boolean
            get() = way?.let { it == EmptyRunPlatRingDirection.INNER } ?: (from < to)

        /** Whether this run is valid for a line with [stopCount] stops (`LineRun.isValid(stopCount:ring:)`). */
        fun isValid(stopCount: Int, ring: Boolean = false): Boolean {
            if (from !in 0 until stopCount || to !in 0 until stopCount || days !in 1..EVERY_DAY) return false
            if (ring) {
                if (way == null) return false
            } else {
                if (way != null || from == to) return false
            }
            val along = stopsAlong(stopCount)
            if (passes.isNotEmpty()) {
                val between = along.subList(1, along.size - 1)
                if (between.toSet().size != between.size ||
                    passes.toSet().size != passes.size ||
                    passes != between.filter { it in passes }
                ) {
                    return false
                }
            }
            if (times.size != along.size - passes.size) return false
            if (!times.all { 0L <= it.arrival && it.arrival <= it.departure && it.departure < LATEST_SECOND }) {
                return false
            }
            for (i in 0 until times.size - 1) {
                if (times[i].departure > times[i + 1].arrival) return false
            }
            return true
        }

        /** Whether this run operates on game day [day] (`LineRun.runs(onDay:)`). */
        fun runsOnDay(day: Long): Boolean = (days and (1 shl StationDemandEngine.weekday(day))) != 0

        /** First departure second on game day [day] (`LineRun.start(onDay:)`). */
        fun startOnDay(day: Long): Long =
            Math.addExact(Math.multiplyExact(day, GameTime.SECONDS_PER_DAY), times[0].departure)

        /** Last second any call of this run is timed at (`LineRun.lastSecond`). */
        val lastSecond: Long?
            get() {
                if (times.isEmpty()) return null
                var last = maxOf(times[0].arrival, times[0].departure)
                for (i in 1 until times.size) {
                    val t = times[i]
                    last = maxOf(last, maxOf(t.arrival, t.departure))
                }
                return last
            }

        /** Whether the run's full dispatch and dwell window fits in `GameTime` on [day] (`LineRun.fits(onDay:)`). */
        fun fitsOnDay(day: Long): Boolean = LineRunIndexEngine.fits(lastSecond = lastSecond, onDay = day)

        /** Original scan implementation of [fitsOnDay] (`LineRun.fitsListingEveryCall(onDay:)`). */
        fun fitsListingEveryCall(day: Long): Boolean {
            val base = multiplyReportingOverflow(day, GameTime.SECONDS_PER_DAY) ?: return false
            val last = times.maxOfOrNull { maxOf(it.arrival, it.departure) } ?: return false
            val margin = Math.addExact(
                Math.addExact(Math.addExact(last, LATEST_DISPATCH), ServiceDwellEngine.TERMINAL_MINIMUM),
                1L,
            )
            return addReportingOverflow(base, margin) != null
        }

        /**
         * Encodes with Swift's exact omissions (`LineRun.encode(to:)`):
         * `"days"` only when not [EVERY_DAY], `"way"` only when non-null,
         * `"passes"` only when non-empty, `"lane"` only when non-null.
         */
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "from" to MultiRegionJson.number(from.toLong()),
            "to" to MultiRegionJson.number(to.toLong()),
            "times" to JsonValue.Array(
                times.map { MultiRegionJson.numbers(listOf(it.arrival, it.departure)) },
            ),
            "days" to if (days != EVERY_DAY) MultiRegionJson.number(days.toLong()) else null,
            "way" to way?.toJson(),
            "passes" to if (passes.isNotEmpty()) MultiRegionJson.numbers(passes.map { it.toLong() }) else null,
            "lane" to lane?.toJson(),
        )

        companion object {
            /** Legs from [from] to [to] going [way] round a ring of [stopCount] stops (`LineRun.ringLegs`). */
            fun ringLegs(from: Int, to: Int, way: EmptyRunPlatRingDirection, stopCount: Int): Int {
                val difference = if (way == EmptyRunPlatRingDirection.INNER) to - from else from - to
                val legs = ((difference % stopCount) + stopCount) % stopCount
                return if (legs == 0) stopCount else legs
            }

            /** Decodes a run with Swift's exact `contains`/`decodeIfPresent` checks (`LineRun.init(from:)`). */
            fun fromJson(json: JsonValue): LineRun {
                val container = MultiRegionJsonObject(json)
                val pairs = container.list("times") { MultiRegionJson.list(it, MultiRegionJson::asLong) }
                if (!pairs.all { it.size == 2 }) {
                    throw MultiRegionDecodingException("A run's call is [arrival, departure].")
                }
                val days = if ("days" in container.keys) container.int("days") else EVERY_DAY
                val way = container.optional("way")?.let { MultiRegionJson.asEnum<EmptyRunPlatRingDirection>(it) }
                val hasPasses = "passes" in container.keys
                val passes = container.optional("passes")?.let { arr ->
                    MultiRegionJson.list(arr) { item ->
                        val v = MultiRegionJson.asLong(item)
                        if (v !in Int.MIN_VALUE..Int.MAX_VALUE) {
                            throw MultiRegionDecodingException("\"passes\" element is out of range.")
                        }
                        v.toInt()
                    }
                } ?: emptyList()
                val lane = container.optional("lane")?.let { MultiRegionJson.asEnum<RunLane>(it) }
                if (hasPasses && passes.isEmpty()) {
                    throw MultiRegionDecodingException("A run that calls at every stop leaves out \"passes\".")
                }
                return LineRun(
                    from = container.int("from"),
                    to = container.int("to"),
                    times = pairs.map { LineRunTime(arrival = it[0], departure = it[1]) },
                    days = days,
                    way = way,
                    passes = passes,
                    lane = lane,
                )
            }

            fun fromJson(text: String): LineRun = fromJson(MultiRegionJson.parse(text))
        }
    }

    /** A ring run's arc: starting place in a lap and leg count. */
    data class RingArc(val start: Int, val legs: Int)

    /** Result of `ServiceLine.ringRunPaths(way:)`. */
    data class RingRunPaths(val laps: List<Int>, val arcs: List<RingArc>)

    /** One due `(run, day)` entry returned by `dueRuns`. */
    data class DueRun(val run: Int, val day: Long)

    /** A due run with its generated timetable (`dueRun(of:on:)`). */
    data class DueRunWithTimetable(val run: Int, val day: Long, val timetable: List<ScheduledStop>)

    /** A ready train index and its generated timetable (`readyRunTrain`). */
    data class ReadyRunTrain(val index: Int, val timetable: List<ScheduledStop>)

    /** The way a run sends a train (`RunTrip`, decision 133). */
    data class RunTrip(
        val turnsFirst: Boolean,
        val legs: List<LineJourneyEngine.LineLeg>,
        val turnbacks: List<Int>,
    ) {
        /**
         * Builds the run's timetable for a train dispatched at [dispatch] for
         * game day [day] (`RunTrip.timetable(_:calling:day:sentOutAt:)`).
         */
        fun timetable(
            run: LineRun,
            stops: List<StationID>,
            day: Long,
            sentOutAt: GameTime,
        ): List<ScheduledStop> {
            val base = Math.multiplyExact(day, GameTime.SECONDS_PER_DAY)
            val calls = run.calls(stops.size)
            val least = if (run.way != null && !turnsFirst) {
                ServiceDwellEngine.MINIMUM
            } else {
                ServiceDwellEngine.TERMINAL_MINIMUM
            }
            val timetable = ArrayList<ScheduledStop>(calls.size)
            val firstDeparture = maxOf(
                Math.addExact(sentOutAt.seconds, least),
                Math.addExact(base, run.times[0].departure),
            )
            timetable += ScheduledStop(
                station = stops[calls[0]],
                arrival = sentOutAt,
                departure = GameTime(firstDeparture),
                reverses = turnsFirst,
            )
            for (index in 1 until calls.size) {
                val left = timetable[index - 1].departure.seconds
                val arrival = maxOf(left, Math.addExact(base, run.times[index].arrival))
                val isLast = index == calls.lastIndex
                val departure = if (isLast) arrival else maxOf(arrival, Math.addExact(base, run.times[index].departure))
                timetable += ScheduledStop(
                    station = stops[calls[index]],
                    arrival = GameTime(arrival),
                    departure = GameTime(departure),
                    reverses = !isLast && index in turnbacks,
                )
            }
            return timetable
        }
    }

    /** Placement of a train on the network (`TrainPlacement`). */
    data class TrainPlacement(
        val position: TrainPosition,
        val trailEdges: List<TrackEdgeID> = emptyList(),
        val length: Long = 0L,
    )

    /** What [LineRunsEngine] reads of a train (`Train`). */
    data class TrainSnapshot(
        val id: TrainID,
        val placement: TrainPlacement? = null,
        val hasExecution: Boolean = false,
        val movementRate: Long = 0L,
        val timetable: List<ScheduledStop> = emptyList(),
        val timetablePeriod: Long? = null,
        val waitingAtStopZeroArrival: GameTime? = null,
    )

    /** What [LineRunsEngine] and [LineRunIndexEngine] read of a service line (`ServiceLine`). */
    data class ServiceLineSnapshot(
        val id: Long,
        val stops: List<StationID>,
        val isRing: Boolean = false,
        val patternCount: Int = 0,
        val performance: RollingStockPerformance = RollingStockPerformance.STANDARD,
        val trains: List<TrainID> = emptyList(),
        val routePreferences: List<LineRoutePreferenceEngine.LineRoutePreference> = emptyList(),
        val runs: List<LineRun> = emptyList(),
        val runDays: List<Long?> = List(runs.size) { null },
        val runHours: LineRunHours? = null,
    ) {
        /** Whether the line runs a timetable (`ServiceLine.hasRuns`). */
        val hasRuns: Boolean get() = runs.isNotEmpty()

        /** Whether the line sends [run] out (`ServiceLine.sends(_:)`). */
        fun sends(run: LineRun): Boolean = runHours?.contains(run) ?: true

        /** Whether [candidate] can be this line's runs (`ServiceLine.canHave(_:)`). */
        fun canHave(candidate: List<LineRun>): Boolean {
            if (candidate.isEmpty()) return true
            if (patternCount != 0 || stops.toSet().size != stops.size ||
                !candidate.all { it.isValid(stopCount = stops.size, ring = isRing) }
            ) {
                return false
            }
            if (candidate.none { it.lane != null }) return true
            if (isRing) return false
            val lanes = HashMap<List<Int>, RunLane?>()
            for (run in candidate) {
                val calls = calls(of = run)
                if (calls in lanes) {
                    if (lanes[calls] != run.lane) return false
                } else {
                    lanes[calls] = run.lane
                }
            }
            return true
        }

        /** The stops [run] calls at in order (`ServiceLine.calls(of:)`). */
        fun calls(of: LineRun): List<Int> = of.calls(stopCount = stops.size)

        /** Lane of the first run calling at [order] (`ServiceLine.lane(calling:)`). */
        fun lane(calling: List<Int>): RunLane? {
            val first = calling.firstOrNull() ?: return null
            val last = calling.last()
            return runs.firstOrNull { run ->
                run.from == first && run.to == last && run.times.size == calling.size && calls(of = run) == calling
            }?.lane
        }

        /** Whether riders can go from stop [from] to stop [to] on one train (`ServiceLine.runsServe(from:to:)`). */
        fun runsServe(from: Int, to: Int): Boolean {
            if (!hasRuns) return true
            if (isRing) return EmptyRunPlatRingDirection.entries.any { runsServe(from, to, it) }
            return runs.any { run ->
                run.isOutbound == (from < to) &&
                    minOf(run.from, run.to) <= minOf(from, to) &&
                    maxOf(from, to) <= maxOf(run.from, run.to) &&
                    from !in run.passes &&
                    to !in run.passes
            }
        }

        /** Place of [stop] in a ring lap going [way] (`ServiceLine.ringPlace(of:way:)`). */
        fun ringPlace(of: Int, way: EmptyRunPlatRingDirection): Int =
            if (way == EmptyRunPlatRingDirection.INNER) of else (stops.size - of) % stops.size

        /** Ring arc driven by [run] (`ServiceLine.ringArc(of:)`). */
        fun ringArc(of: LineRun): RingArc? {
            val w = of.way
            if (!isRing || w == null) return null
            return RingArc(
                start = ringPlace(of = of.from, way = w),
                legs = LineRun.ringLegs(from = of.from, to = of.to, way = w, stopCount = stops.size),
            )
        }

        /** Whether a ring run goes [way] from [from] round to [to], calling at both (`ServiceLine.runsServe(from:to:way:)`). */
        fun runsServe(from: Int, to: Int, way: EmptyRunPlatRingDirection): Boolean {
            if (!isRing || from == to || from !in stops.indices || to !in stops.indices) return false
            val start = ringPlace(of = from, way = way)
            val legs = LineRun.ringLegs(from = from, to = to, way = way, stopCount = stops.size)
            return runs.any { run ->
                if (run.way != way || from in run.passes || to in run.passes) return@any false
                val arc = ringArc(of = run) ?: return@any false
                arcLiesWithin(start, legs, outer = arc.start, outerLegs = arc.legs, count = stops.size)
            }
        }

        /** Full-lap starts (busiest first, then stop index) and maximal partial arcs (`ServiceLine.ringRunPaths(way:)`). */
        fun ringRunPaths(way: EmptyRunPlatRingDirection): RingRunPaths {
            val count = stops.size
            val starts = HashMap<Int, Int>()
            val arcs = ArrayList<RingArc>()
            for (run in runs) {
                if (run.way != way) continue
                val arc = ringArc(of = run) ?: continue
                if (arc.legs == count) {
                    starts[run.from] = (starts[run.from] ?: 0) + 1
                } else if (arc !in arcs) {
                    arcs += arc
                }
            }
            val laps = starts.keys.sortedWith(compareByDescending<Int> { starts.getValue(it) }.thenBy { it })
            val kept = arcs.filter { arc ->
                laps.none { arcLiesWithin(arc.start, arc.legs, outer = ringPlace(of = it, way = way), outerLegs = count, count = count) } &&
                    arcs.none { it != arc && arcLiesWithin(arc.start, arc.legs, outer = it.start, outerLegs = it.legs, count = count) }
            }.sortedWith(compareBy({ it.start }, { it.legs }))
            return RingRunPaths(laps = laps, arcs = kept)
        }

        /** Maximal stretches driven [outbound] or back (`ServiceLine.runStretches(outbound:)`). */
        fun runStretches(outbound: Boolean): List<IntRange> {
            val spans = runs.asSequence()
                .filter { it.isOutbound == outbound }
                .map { minOf(it.from, it.to)..maxOf(it.from, it.to) }
                .toSet()
            return spans.filter { span ->
                spans.none { it != span && it.first <= span.first && span.last <= it.last }
            }.sortedWith(compareBy({ it.first }, { it.last }))
        }

        /** Stops of each stretch called at by at least one run going that way (`ServiceLine.runStretchCalls(outbound:)`). */
        fun runStretchCalls(outbound: Boolean): List<List<Int>> {
            val way = runs.filter { it.isOutbound == outbound }
            val called = if (way.any { it.passes.isNotEmpty() }) way.flatMapTo(HashSet()) { it.calls } else null
            return runStretches(outbound = outbound).map { stretch ->
                if (called == null) stretch.toList() else stretch.filter { it in called }
            }
        }

        /** Effective headway in minutes across the runs (`ServiceLine.runHeadway`). */
        val runHeadway: Long
            get() {
                val outbound = runs.count { it.isOutbound }
                val most = maxOf(outbound, runs.size - outbound)
                if (most <= 1) return MINUTES_PER_DAY
                var minDep = runs[0].times[0].departure
                var maxDep = minDep
                for (i in 1 until runs.size) {
                    val d = runs[i].times[0].departure
                    if (d < minDep) minDep = d
                    if (d > maxDep) maxDep = d
                }
                val span = Math.subtractExact(maxDep, minDep)
                val minutes = dividedRoundingUp(
                    dividedRoundingUp(span, (most - 1).toLong()),
                    GameTime.SECONDS_PER_MINUTE,
                )
                return maxOf(MINIMUM_HEADWAY_MINUTES, minutes)
            }

        /** Linear scan of due `(run, day)` pairs at [now] (`ServiceLine.dueRuns(at:)`). */
        fun dueRuns(at: GameTime): List<DueRun> {
            if (!hasRuns) return emptyList()
            val today = GameTime.floorDivide(at.seconds, GameTime.SECONDS_PER_DAY)
            val due = ArrayList<DueEntry>()
            for ((index, run) in runs.withIndex()) {
                if (!sends(run)) continue
                for (day in (today - 2L)..(today + 1L)) {
                    if (day < 0L || !run.runsOnDay(day) || (runDays[index] ?: -1L) >= day || !run.fitsOnDay(day)) continue
                    val start = run.startOnDay(day)
                    if (start - EARLIEST_DISPATCH <= at.seconds && at.seconds <= start + LATEST_DISPATCH) {
                        due += DueEntry(run = index, day = day, start = start)
                    }
                }
            }
            due.sortWith(compareBy({ it.start }, { it.run }))
            return due.map { DueRun(run = it.run, day = it.day) }
        }

        /** Linear scan of the next second after [now] when any run starts or stops being due (`ServiceLine.nextRunChange(after:)`). */
        fun nextRunChange(after: GameTime): GameTime? {
            if (!hasRuns) return null
            val today = GameTime.floorDivide(after.seconds, GameTime.SECONDS_PER_DAY)
            var soonest: Long? = null
            for ((index, run) in runs.withIndex()) {
                if (!sends(run)) continue
                for (day in (today - 2L)..(today + 8L)) {
                    if (day < 0L || !run.runsOnDay(day) || (runDays[index] ?: -1L) >= day || !run.fitsOnDay(day)) continue
                    val start = run.startOnDay(day)
                    val openEdge = Math.subtractExact(start, EARLIEST_DISPATCH)
                    val closeEdge = Math.addExact(Math.addExact(start, LATEST_DISPATCH), 1L)
                    if (openEdge > after.seconds) soonest = minOf(soonest ?: Long.MAX_VALUE, openEdge)
                    if (closeEdge > after.seconds) soonest = minOf(soonest ?: Long.MAX_VALUE, closeEdge)
                }
            }
            return soonest?.let(::GameTime)
        }
    }

    private data class DueEntry(val run: Int, val day: Long, val start: Long)

    /** Whether arc `(start, legs)` lies within `(outer, outerLegs)` round a ring of [count] legs (`ServiceLine.arc(_:_:liesWithin:_:count:)`). */
    fun arcLiesWithin(start: Int, legs: Int, outer: Int, outerLegs: Int, count: Int): Boolean =
        ((start - outer) % count + count) % count + legs <= outerLegs

    /** `value / divisor` rounded up (`ServiceLine.dividedRoundingUp(_:by:)`). */
    fun dividedRoundingUp(value: Long, divisor: Long): Long =
        value / divisor + if (value % divisor == 0L) 0L else 1L

    /** Cache key for `runTrip(of:_:for:memo:)` (`DirectionMemo.RunTripQuery`). */
    data class RunTripQuery(
        val line: Long,
        val calls: List<Int>,
        val from: Int,
        val way: EmptyRunPlatRingDirection?,
        val lane: RunLane?,
        val placement: TrainPlacement,
    )

    /** Cached `dueRuns` entry (`DirectionMemo.DueRuns`). */
    data class CachedDueRuns(
        val now: GameTime,
        val runs: List<LineRun>,
        val runDays: List<Long?>,
        val runHours: LineRunHours?,
        val due: List<DueRun>,
    )

    /** Optional verification counters matching `GameWorld.AnswerAudit`. */
    class AnswerAudit {
        var checked: Int = 0
        var dueRunsFromTheIndex: Int = 0
        var dueRunsKept: Int = 0
        var runChangesFromTheIndex: Int = 0
        var pendingStartsFromTheIndex: Int = 0
        var lanesFromTheIndex: Int = 0
        var fitsChecked: Int = 0
    }

    /** Per-step/query path and run-index memo (`GameWorld.PathMemo` subset for runs). */
    class PathMemo {
        internal val runIndexes: HashMap<Long, LineRunIndexEngine.LineRunIndex> = HashMap()

        fun runIndex(of: ServiceLineSnapshot): LineRunIndexEngine.LineRunIndex =
            LineRunIndexEngine.runIndex(of, this)
    }

    /** Per-step/query direction memo (`GameWorld.DirectionMemo` subset for runs). */
    class DirectionMemo {
        val paths: PathMemo = PathMemo()
        val runTrips: HashMap<RunTripQuery, RunTrip?> = HashMap()
        val dueRuns: HashMap<Long, CachedDueRuns> = HashMap()
    }

    /** World snapshot read by [LineRunsEngine]. */
    data class WorldSnapshot(
        val now: GameTime = GameTime.ZERO,
        val trains: List<TrainSnapshot> = emptyList(),
        val isTrafficControlEnabled: Boolean = false,
        val blockSections: Boolean = false,
        val audit: AnswerAudit? = null,
    ) {
        fun train(id: TrainID): TrainSnapshot? = trains.firstOrNull { it.id == id }
    }

    /** Result of `leaving` / `preferredLeaving`. */
    sealed interface LeavingResult {
        data class SetsOff(val train: TrainSnapshot) : LeavingResult
        data object None : LeavingResult
    }

    /** Result of `reservingDeparture` / `reserving`. */
    enum class ReservingStatus {
        GRANTED,
        HELD,
    }

    /** External routing, placement, and reservation callbacks for [LineRunsEngine]. */
    interface RunOps {
        fun linePath(
            line: ServiceLineSnapshot,
            from: Int,
            to: Int,
            start: TrainPosition,
            length: Long,
            routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
            lane: RunLane?,
            paths: PathMemo,
        ): EmptyRunPlatPath?

        fun turnedRound(placement: TrainPlacement): TrainPlacement

        fun placementAfter(placement: TrainPlacement, path: EmptyRunPlatPath): TrainPlacement

        fun speedLimits(from: TrainPlacement, along: EmptyRunPlatPath, below: Long): List<TrackSpeedLimit> = emptyList()

        fun isStopped(train: TrainSnapshot, at: StationID): Boolean

        fun leaving(train: TrainSnapshot, stop: Int, cycle: Long, paths: PathMemo): TrainSnapshot? = null

        fun preferredLeaving(train: TrainSnapshot, stop: Int, cycle: Long, paths: PathMemo): LeavingResult? = null

        fun reservingDeparture(candidate: TrainSnapshot, memo: DirectionMemo): ReservingStatus = ReservingStatus.GRANTED

        fun reserving(candidate: TrainSnapshot, following: Boolean, memo: DirectionMemo): ReservingStatus = ReservingStatus.GRANTED
    }

    /** One-way trip [train] would make for [run] of [line] (`GameWorld.runTrip(of:_:for:)`). */
    fun runTrip(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        run: LineRun,
        train: TrainSnapshot,
        ops: RunOps,
    ): RunTrip? = runTrip(world, line, run, train, paths = PathMemo(), ops = ops)

    /** Memoized `GameWorld.runTrip(of:_:for:memo:)` (decision 878). */
    fun runTrip(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        run: LineRun,
        train: TrainSnapshot,
        memo: DirectionMemo,
        ops: RunOps,
    ): RunTrip? {
        val placement = train.placement ?: return null
        val query = RunTripQuery(
            line = line.id,
            calls = line.calls(of = run),
            from = run.from,
            way = run.way,
            lane = run.lane,
            placement = placement,
        )
        if (query in memo.runTrips) {
            val known = memo.runTrips[query]
            world.audit?.let { audit ->
                audit.checked += 1
                check(known == runTrip(world, line, run, train, ops)) {
                    "a run's trip kept is not the trip worked out again"
                }
            }
            return known
        }
        val trip = runTrip(world, line, run, train, paths = memo.paths, ops = ops)
        memo.runTrips[query] = trip
        return trip
    }

    private fun runTrip(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        run: LineRun,
        train: TrainSnapshot,
        paths: PathMemo,
        ops: RunOps,
    ): RunTrip? {
        val placement = train.placement ?: return null
        val calls = line.calls(of = run)
        val ahead = driveRun(world, line, calls, run.lane, placement, paths, ops)
        val way = run.way
        if (way != null && ahead != null && facesRingWay(line, placement, way, run.from, paths, ops)) {
            return RunTrip(turnsFirst = false, legs = ahead.legs, turnbacks = ahead.turnbacks)
        }
        val turned = driveRun(world, line, calls, run.lane, ops.turnedRound(placement), paths, ops)
        if (way != null) {
            if (turned != null) return RunTrip(turnsFirst = true, legs = turned.legs, turnbacks = turned.turnbacks)
            return ahead?.let { RunTrip(turnsFirst = false, legs = it.legs, turnbacks = it.turnbacks) }
        }
        fun totalSeconds(legs: List<LineJourneyEngine.LineLeg>): Long {
            var sum = 0L
            for (leg in legs) sum = Math.addExact(sum, leg.seconds)
            return sum
        }
        if (turned != null && (ahead == null || totalSeconds(turned.legs) < totalSeconds(ahead.legs))) {
            return RunTrip(turnsFirst = true, legs = turned.legs, turnbacks = turned.turnbacks)
        }
        return ahead?.let { RunTrip(turnsFirst = false, legs = it.legs, turnbacks = it.turnbacks) }
    }

    /**
     * Decision 535: whether a train at [placement] at [stop] of ring [line]
     * faces [way] (`GameWorld.facesRingWay(_:_:on:at:)`).
     */
    fun facesRingWay(
        line: ServiceLineSnapshot,
        placement: TrainPlacement,
        way: EmptyRunPlatRingDirection,
        stop: Int,
        paths: PathMemo = PathMemo(),
        ops: RunOps,
    ): Boolean {
        val count = line.stops.size
        if (!line.isRing || count < 3) return false
        val routes = line.routePreferences
        val next = if (way == EmptyRunPlatRingDirection.INNER) (stop + 1) % count else (stop + count - 1) % count
        val other = if (way == EmptyRunPlatRingDirection.INNER) (stop + count - 1) % count else (stop + 1) % count
        val there = ops.linePath(line, stop, next, placement.position, placement.length, routes, null, paths)
            ?: return false
        val back = ops.linePath(line, stop, other, placement.position, placement.length, routes, null, paths)
            ?: return true
        return there.distance < back.distance
    }

    private data class DrivenLegs(val legs: List<LineJourneyEngine.LineLeg>, val turnbacks: List<Int>)

    private fun driveRun(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        calls: List<Int>,
        lane: RunLane?,
        start: TrainPlacement,
        paths: PathMemo,
        ops: RunOps,
    ): DrivenLegs? {
        val routes = line.routePreferences
        var placement = start
        val legs = ArrayList<LineJourneyEngine.LineLeg>()
        val turnbacks = ArrayList<Int>()
        for (i in 0 until calls.size - 1) {
            val from = calls[i]
            val to = calls[i + 1]
            var chosen = ops.linePath(line, from, to, placement.position, placement.length, routes, lane, paths)
            if (chosen == null && world.isTrafficControlEnabled && legs.isNotEmpty()) {
                val reverse = ops.turnedRound(placement)
                val path = ops.linePath(line, from, to, reverse.position, reverse.length, routes, lane, paths)
                if (path != null) {
                    placement = reverse
                    chosen = path
                    turnbacks += legs.size
                }
            }
            val path = chosen ?: return null
            var seconds = 0L
            if (path.distance > 0L) {
                val limits = ops.speedLimits(placement, path, line.performance.topSpeed)
                seconds = ServiceRunCurve.leastSeconds(path.distance, line.performance, limits) ?: return null
            }
            legs += LineJourneyEngine.LineLeg(from = from, to = to, path = path, seconds = seconds)
            placement = ops.placementAfter(placement, path)
        }
        return DrivenLegs(legs = legs, turnbacks = turnbacks)
    }

    /** First ready train of [line] that [run] can send out for [day] (`GameWorld.readyRunTrain(of:_:day:memo:)`). */
    fun readyRunTrain(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        run: LineRun,
        day: Long,
        memo: DirectionMemo = DirectionMemo(),
        ops: RunOps,
    ): ReadyRunTrain? {
        if (run.way != null) {
            return readyRunTrainFiltered(world, line, run, day, turning = false, memo = memo, ops = ops)
                ?: readyRunTrainFiltered(world, line, run, day, turning = true, memo = memo, ops = ops)
        }
        return readyRunTrainFiltered(world, line, run, day, turning = null, memo = memo, ops = ops)
    }

    private fun readyRunTrainFiltered(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        run: LineRun,
        day: Long,
        turning: Boolean?,
        memo: DirectionMemo,
        ops: RunOps,
    ): ReadyRunTrain? {
        val first = line.stops[run.from]
        for (id in line.trains) {
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0) continue
            val train = world.trains[index]
            if (train.hasExecution || train.placement == null || train.movementRate <= 0L || !ops.isStopped(train, first)) {
                continue
            }
            val trip = runTrip(world, line, run, train, memo, ops) ?: continue
            if (turning != null && turning != trip.turnsFirst) continue
            val timetable = trip.timetable(run, line.stops, day, world.now)
            if (world.isTrafficControlEnabled) {
                val leaving = sentOut(world, train, timetable, memo.paths, ops)
                if (leaving != null && ops.reservingDeparture(leaving, memo) == ReservingStatus.HELD) {
                    val pref = ops.preferredLeaving(dispatched(world, train, timetable), 0, 0L, memo.paths)
                    if (pref !is LeavingResult.SetsOff ||
                        ops.reserving(pref.train, following = world.blockSections, memo = memo) != ReservingStatus.GRANTED
                    ) {
                        continue
                    }
                }
            }
            return ReadyRunTrain(index = index, timetable = timetable)
        }
        return null
    }

    /** `train` sent out now on `timetable` (`GameWorld.sentOut(_:on:paths:)`). */
    fun sentOut(
        world: WorldSnapshot,
        train: TrainSnapshot,
        timetable: List<ScheduledStop>,
        paths: PathMemo = PathMemo(),
        ops: RunOps,
    ): TrainSnapshot? = ops.leaving(dispatched(world, train, timetable), 0, 0L, paths)

    private fun dispatched(world: WorldSnapshot, train: TrainSnapshot, timetable: List<ScheduledStop>): TrainSnapshot =
        train.copy(
            timetable = timetable,
            timetablePeriod = null,
            hasExecution = true,
            waitingAtStopZeroArrival = world.now,
        )

    /** `GameWorld.dueRunDeparture(of:on:memo:)`. */
    fun dueRunDeparture(
        world: WorldSnapshot,
        train: TrainSnapshot,
        line: ServiceLineSnapshot,
        memo: DirectionMemo = DirectionMemo(),
        ops: RunOps,
    ): TrainSnapshot? =
        dueRun(world, train, line, memo, ops)?.let { sentOut(world, train, it.timetable, memo.paths, ops) }

    /** `GameWorld.dueRun(of:on:memo:)`. */
    fun dueRun(
        world: WorldSnapshot,
        train: TrainSnapshot,
        line: ServiceLineSnapshot,
        memo: DirectionMemo = DirectionMemo(),
        ops: RunOps,
    ): DueRunWithTimetable? {
        if (train.hasExecution || train.placement == null || train.movementRate <= 0L) return null
        for ((index, day) in LineRunIndexEngine.dueRuns(world, line, memo)) {
            val run = line.runs[index]
            if (!ops.isStopped(train, line.stops[run.from])) continue
            val trip = runTrip(world, line, run, train, memo, ops) ?: continue
            return DueRunWithTimetable(
                run = index,
                day = day,
                timetable = trip.timetable(run, line.stops, day, world.now),
            )
        }
        return null
    }

    /** `GameWorld.dueRunHasStarted(of:on:memo:)` (decision 570). */
    fun dueRunHasStarted(
        world: WorldSnapshot,
        train: TrainSnapshot,
        line: ServiceLineSnapshot,
        memo: DirectionMemo = DirectionMemo(),
        ops: RunOps,
    ): Boolean {
        if (train.hasExecution || train.placement == null || train.movementRate <= 0L) return false
        for ((index, day) in LineRunIndexEngine.dueRuns(world, line, memo)) {
            val run = line.runs[index]
            if (!ops.isStopped(train, line.stops[run.from])) continue
            if (runTrip(world, line, run, train, memo, ops) == null) continue
            return run.startOnDay(day) <= world.now.seconds
        }
        return false
    }

    /** `GameWorld.dueRunPreferredDeparture(of:on:memo:)` (decision 570). */
    fun dueRunPreferredDeparture(
        world: WorldSnapshot,
        train: TrainSnapshot,
        line: ServiceLineSnapshot,
        memo: DirectionMemo = DirectionMemo(),
        ops: RunOps,
    ): TrainSnapshot? {
        if (train.hasExecution || train.placement == null || train.movementRate <= 0L) return null
        for ((index, day) in LineRunIndexEngine.dueRuns(world, line, memo)) {
            val run = line.runs[index]
            if (!ops.isStopped(train, line.stops[run.from])) continue
            val trip = runTrip(world, line, run, train, memo, ops) ?: continue
            val timetable = trip.timetable(run, line.stops, day, world.now)
            val result = ops.preferredLeaving(dispatched(world, train, timetable), 0, 0L, memo.paths)
            return if (result is LeavingResult.SetsOff) result.train else null
        }
        return null
    }

    /** `GameWorld.heldRunStart(of:memo:)` (decision 556 / 570). */
    fun heldRunStart(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        memo: DirectionMemo = DirectionMemo(),
        ops: RunOps,
    ): GameTime? {
        if (!world.isTrafficControlEnabled) return null
        var soonest: Long? = null
        for ((index, day) in LineRunIndexEngine.dueRuns(world, line, memo)) {
            val run = line.runs[index]
            val start = run.startOnDay(day)
            if (start < world.now.seconds || start >= (soonest ?: Long.MAX_VALUE)) continue
            val first = line.stops[run.from]
            val hasIdleAtFirst = line.trains.any { id ->
                val train = world.train(id) ?: return@any false
                !train.hasExecution && train.placement != null && train.movementRate > 0L && ops.isStopped(train, first)
            }
            if (hasIdleAtFirst) soonest = start
        }
        return soonest?.let(::GameTime)
    }

    /** `GameWorld.hasReadyRun(_:)` without a shared memo. */
    fun hasReadyRun(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        ops: RunOps,
    ): Boolean = line.dueRuns(at = world.now).any { (run, day) ->
        readyRunTrain(world, line, line.runs[run], day, ops = ops) != null
    }

    /** `GameWorld.hasReadyRun(_:memo:)` (decision 1306). */
    fun hasReadyRun(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        memo: DirectionMemo,
        ops: RunOps,
    ): Boolean {
        for ((run, day) in LineRunIndexEngine.dueRuns(world, line, memo)) {
            if (readyRunTrain(world, line, line.runs[run], day, memo = memo, ops = ops) != null) return true
        }
        return false
    }

    /** `GameWorld.hasRunWaitingForRoute(_:)` without a shared memo. */
    fun hasRunWaitingForRoute(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        ops: RunOps,
    ): Boolean = line.trains.any { id ->
        val train = world.train(id) ?: return@any false
        dueRunDeparture(world, train, line, ops = ops) != null
    } && !hasReadyRun(world, line, ops = ops)

    /** `GameWorld.hasRunWaitingForRoute(_:memo:)` (decision 1306). */
    fun hasRunWaitingForRoute(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        memo: DirectionMemo,
        ops: RunOps,
    ): Boolean {
        var waits = false
        for (id in line.trains) {
            val train = world.train(id) ?: continue
            if (dueRunDeparture(world, train, line, memo = memo, ops = ops) != null) {
                waits = true
                break
            }
        }
        return waits && !hasReadyRun(world, line, memo = memo, ops = ops)
    }

    /** Pending first departures from [station] by full linear scan (`RunDepot.swift`'s `pendingRunStarts`). */
    fun pendingRunStartsScan(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        from: StationID,
        way: EmptyRunPlatRingDirection? = null,
    ): List<Long> {
        val now = world.now.seconds
        val today = GameTime.floorDivide(now, GameTime.SECONDS_PER_DAY)
        val starts = ArrayList<Long>()
        for ((index, run) in line.runs.withIndex()) {
            if (line.stops[run.from] != from || (way != null && run.way != way) || !line.sends(run)) continue
            for (day in (today - 2L)..(today + 1L)) {
                if (day < 0L || !run.runsOnDay(day) || (line.runDays[index] ?: -1L) >= day || !run.fitsOnDay(day)) continue
                val start = run.startOnDay(day)
                if (Math.addExact(start, LATEST_DISPATCH) >= now) starts += start
            }
        }
        return starts
    }

    internal fun addReportingOverflow(a: Long, b: Long): Long? {
        val sum = a + b
        return if (((a xor sum) and (b xor sum)) < 0L) null else sum
    }

    internal fun multiplyReportingOverflow(a: Long, b: Long): Long? {
        val product = a * b
        val high = Math.multiplyHigh(a, b)
        return if (high != (product shr 63)) null else product
    }
}
