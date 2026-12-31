package io.github.a91453.railwaygame

/*
 * Decision 2192 (Android port of decisions 1306 and 1404, GAMECORE-TICK-PERF
 * and LANE-LOOKUP-LINEAR): indexed lookups over a line's real-timetable runs
 * (sorted by first departure with binary search, grouped by first stop, cached
 * last seconds, O(1) lane table by stop call list, and PathMemo/DirectionMemo
 * caching with AnswerAudit parity) — a 1:1 port of
 * `Sources/GameCore/Railway/LineRunIndex.swift`.
 *
 * Pure values, whole numbers only: all new types are nested inside
 * [LineRunIndexEngine] to guarantee zero top-level symbol collisions. GameCore
 * remains the sole authority for a running game; change iOS first (tests lock
 * the Swift source).
 */

/** Indexed lookup rules over a line's runs (`LineRunIndex.swift`). */
internal object LineRunIndexEngine {
    /** Result of [laneTable]. */
    data class LaneTable(
        val byCalls: Map<List<Int>, LineRunsEngine.RunLane>,
        val goThroughEveryRun: Boolean,
    )

    /**
     * Derived immutable index of one line's runs (`LineRunIndex`, decisions
     * 1306 and 1404).
     */
    class LineRunIndex(val runs: List<LineRunsEngine.LineRun>) {
        /** Indices of timed runs, ordered by first departure then original run index. */
        val byDeparture: List<Int>

        /** First departure of each run in [byDeparture], in seconds of its service day. */
        val departures: List<Long>

        /** Timed run indices grouped by `from` stop, each group in original run order. */
        val byFirstStop: Map<Int, List<Int>>

        /** Each run's `lastSecond` by original run index (`null` if no times). */
        val lastSeconds: List<Long?>

        /** Lane table by call sequence for non-ring lines with at least one lane (decision 1404). */
        val lanes: Map<List<Int>, LineRunsEngine.RunLane>

        /** True when some run has a lane and some run has a ring `way`, falling back to linear scan. */
        val lanesGoThroughEveryRun: Boolean

        init {
            val timed = runs.indices.filter { runs[it].times.isNotEmpty() }
            val ordered = timed.sortedWith(compareBy({ runs[it].times[0].departure }, { it }))
            byDeparture = ordered
            departures = ordered.map { runs[it].times[0].departure }
            val stops = HashMap<Int, MutableList<Int>>()
            for (index in timed) {
                stops.getOrPut(runs[index].from) { ArrayList() }.add(index)
            }
            byFirstStop = stops
            lastSeconds = runs.map { it.lastSecond }
            val table = laneTable(of = runs)
            lanes = table.byCalls
            lanesGoThroughEveryRun = table.goThroughEveryRun
        }

        /** First index in [byDeparture] whose departure is `>= second` (`firstPlace(departingFrom:)`). */
        fun firstPlaceDepartingFrom(second: Long): Int {
            var low = 0
            var high = departures.size
            while (low < high) {
                val middle = (low + high) ushr 1
                if (departures[middle] < second) low = middle + 1 else high = middle
            }
            return low
        }

        /** First index in [byDeparture] whose departure is `> second` (`firstPlace(departingAfter:)`). */
        fun firstPlaceDepartingAfter(second: Long): Int {
            var low = 0
            var high = departures.size
            while (low < high) {
                val middle = (low + high) ushr 1
                if (departures[middle] <= second) low = middle + 1 else high = middle
            }
            return low
        }
    }

    /**
     * Builds the lane lookup table from [runs] (`LineRunIndex.laneTable(of:)`,
     * decision 1404).
     */
    fun laneTable(of: List<LineRunsEngine.LineRun>): LaneTable {
        if (of.none { it.lane != null }) return LaneTable(emptyMap(), false)
        if (of.any { it.way != null }) return LaneTable(emptyMap(), true)
        val lanes = HashMap<List<Int>, LineRunsEngine.RunLane>()
        val listed = HashSet<List<Int>>()
        for (run in of) {
            val diff = run.to - run.from
            val apart = ((run.to xor run.from) and (run.to xor diff)) < 0
            if (apart) continue
            val magnitude = if (diff < 0) -diff.toLong() else diff.toLong()
            val budget = run.times.size.toLong() + run.passes.size.toLong()
            if (magnitude >= budget) continue
            val calls = run.calls
            if (run.times.size != calls.size || calls.firstOrNull() != run.from || calls.lastOrNull() != run.to) {
                continue
            }
            if (!listed.add(calls)) continue
            run.lane?.let { lanes[calls] = it }
        }
        return LaneTable(lanes, false)
    }

    /** Whether a run whose last second is [lastSecond] fits on game day [onDay] (`LineRun.fits(lastSecond:onDay:)`). */
    fun fits(lastSecond: Long?, onDay: Long): Boolean {
        val base = LineRunsEngine.multiplyReportingOverflow(onDay, GameTime.SECONDS_PER_DAY) ?: return false
        if (lastSecond == null) return false
        val margin = Math.addExact(
            Math.addExact(Math.addExact(lastSecond, LineRunsEngine.LATEST_DISPATCH), ServiceDwellEngine.TERMINAL_MINIMUM),
            1L,
        )
        return LineRunsEngine.addReportingOverflow(base, margin) != null
    }

    /** Indexed `ServiceLine.dueRuns(at:index:)` (decision 1306). */
    fun dueRuns(
        line: LineRunsEngine.ServiceLineSnapshot,
        at: GameTime,
        index: LineRunIndex,
        audit: LineRunsEngine.AnswerAudit? = null,
    ): List<LineRunsEngine.DueRun> {
        if (!line.hasRuns) return emptyList()
        val today = GameTime.floorDivide(at.seconds, GameTime.SECONDS_PER_DAY)
        val due = ArrayList<DueEntry>()
        for (day in (today - 2L)..(today + 1L)) {
            if (day < 0L) continue
            val base = LineRunsEngine.multiplyReportingOverflow(day, GameTime.SECONDS_PER_DAY) ?: continue
            val second = at.seconds - base
            val first = index.firstPlaceDepartingFrom(second - LineRunsEngine.LATEST_DISPATCH)
            val end = index.firstPlaceDepartingAfter(second + LineRunsEngine.EARLIEST_DISPATCH)
            if (first >= end) continue
            for (place in first until end) {
                val run = index.byDeparture[place]
                if (!line.sends(line.runs[run]) ||
                    !line.runs[run].runsOnDay(day) ||
                    (line.runDays[run] ?: -1L) >= day ||
                    !fits(lastSecond = index.lastSeconds[run], onDay = day)
                ) {
                    continue
                }
                due += DueEntry(run = run, day = day, start = base + index.departures[place])
            }
        }
        due.sortWith(compareBy({ it.start }, { it.run }))
        val found = due.map { LineRunsEngine.DueRun(run = it.run, day = it.day) }
        if (audit != null) {
            audit.dueRunsFromTheIndex += 1
            val scanned = line.dueRuns(at = at)
            check(found == scanned) {
                "the due runs found from the index are not those found going through every run"
            }
            auditFits(line, from = today - 2L, through = today + 1L, index = index, audit = audit)
        }
        return found
    }

    /** Indexed `ServiceLine.nextRunChange(after:index:)` (decision 1306). */
    fun nextRunChange(
        line: LineRunsEngine.ServiceLineSnapshot,
        after: GameTime,
        index: LineRunIndex,
        audit: LineRunsEngine.AnswerAudit? = null,
    ): GameTime? {
        if (!line.hasRuns) return null
        val today = GameTime.floorDivide(after.seconds, GameTime.SECONDS_PER_DAY)
        val count = index.byDeparture.size
        var soonest: Long? = null
        for (day in (today - 2L)..(today + 8L)) {
            if (day < 0L) continue
            val base = LineRunsEngine.multiplyReportingOverflow(day, GameTime.SECONDS_PER_DAY) ?: continue
            val second = after.seconds - base
            fun counts(place: Int): Boolean {
                val run = index.byDeparture[place]
                return line.sends(line.runs[run]) &&
                    line.runs[run].runsOnDay(day) &&
                    (line.runDays[run] ?: -1L) < day &&
                    fits(lastSecond = index.lastSeconds[run], onDay = day)
            }
            val started = index.firstPlaceDepartingAfter(second + LineRunsEngine.EARLIEST_DISPATCH)
            var place = index.firstPlaceDepartingAfter(second - LineRunsEngine.LATEST_DISPATCH - 1L)
            while (place < started) {
                if (counts(place)) {
                    soonest = minOf(soonest ?: Long.MAX_VALUE, base + index.departures[place] + LineRunsEngine.LATEST_DISPATCH + 1L)
                    break
                }
                place += 1
            }
            place = started
            while (place < count) {
                val start = LineRunsEngine.addReportingOverflow(base, index.departures[place]) ?: break
                val open = start - LineRunsEngine.EARLIEST_DISPATCH
                if (soonest != null && open >= soonest) break
                if (counts(place)) {
                    soonest = open
                    break
                }
                place += 1
            }
        }
        val found = soonest?.let(::GameTime)
        if (audit != null) {
            audit.runChangesFromTheIndex += 1
            check(found == line.nextRunChange(after = after)) {
                "the next run change found from the index is not the one found going through every run"
            }
            auditFits(line, from = today - 2L, through = today + 8L, index = index, audit = audit)
        }
        return found
    }

    /** Run indices leaving [stop] first (`ServiceLine.runs(leaving:index:)`). */
    fun runsLeaving(stop: Int, index: LineRunIndex): List<Int> = index.byFirstStop[stop].orEmpty()

    /** Pending first departures leaving [stop] (`ServiceLine.pendingRunStarts(leaving:way:at:index:)`). */
    fun pendingRunStarts(
        line: LineRunsEngine.ServiceLineSnapshot,
        leaving: Int,
        way: EmptyRunPlatRingDirection?,
        at: Long,
        index: LineRunIndex,
    ): List<Long> {
        val today = GameTime.floorDivide(at, GameTime.SECONDS_PER_DAY)
        val starts = ArrayList<Long>()
        for (place in index.byFirstStop[leaving].orEmpty()) {
            val run = line.runs[place]
            if ((way != null && run.way != way) || !line.sends(run)) continue
            for (day in (today - 2L)..(today + 1L)) {
                if (day < 0L ||
                    !run.runsOnDay(day) ||
                    (line.runDays[place] ?: -1L) >= day ||
                    !fits(lastSecond = index.lastSeconds[place], onDay = day)
                ) {
                    continue
                }
                val start = run.startOnDay(day)
                if (Math.addExact(start, LineRunsEngine.LATEST_DISPATCH) >= at) starts += start
            }
        }
        return starts
    }

    /** Indexed `ServiceLine.lane(calling:index:)` (decision 1404). */
    fun lane(
        line: LineRunsEngine.ServiceLineSnapshot,
        calling: List<Int>,
        index: LineRunIndex,
        audit: LineRunsEngine.AnswerAudit? = null,
    ): LineRunsEngine.RunLane? {
        val found = if (index.lanesGoThroughEveryRun) {
            line.lane(calling = calling)
        } else {
            if (index.lanes.isEmpty()) null else index.lanes[calling]
        }
        if (audit != null) {
            audit.lanesFromTheIndex += 1
            check(found == line.lane(calling = calling)) {
                "the lane found from the index is not the one found going through every run"
            }
        }
        return found
    }

    /** Cached [LineRunIndex] for [line] inside [paths] (`GameWorld.PathMemo.runIndex(of:)`). */
    fun runIndex(line: LineRunsEngine.ServiceLineSnapshot, paths: LineRunsEngine.PathMemo): LineRunIndex {
        val known = paths.runIndexes[line.id]
        if (known != null && known.runs == line.runs) return known
        val built = LineRunIndex(line.runs)
        paths.runIndexes[line.id] = built
        return built
    }

    /** Cached `GameWorld.dueRuns(of:memo:)` (decision 1306). */
    fun dueRuns(
        world: LineRunsEngine.WorldSnapshot,
        line: LineRunsEngine.ServiceLineSnapshot,
        memo: LineRunsEngine.DirectionMemo,
    ): List<LineRunsEngine.DueRun> {
        val now = world.now
        val known = memo.dueRuns[line.id]
        if (known != null &&
            known.now == now &&
            known.runHours == line.runHours &&
            known.runs == line.runs &&
            known.runDays == line.runDays
        ) {
            world.audit?.let { audit ->
                audit.dueRunsKept += 1
                check(known.due == line.dueRuns(at = now)) {
                    "the due runs kept are not those worked out again"
                }
            }
            return known.due
        }
        val due = dueRuns(line, at = now, index = runIndex(line, memo.paths), audit = world.audit)
        memo.dueRuns[line.id] = LineRunsEngine.CachedDueRuns(
            now = now,
            runs = line.runs.toList(),
            runDays = line.runDays.toList(),
            runHours = line.runHours,
            due = due,
        )
        return due
    }

    /** `GameWorld.nextRunChange(of:after:paths:)` (decision 1306). */
    fun nextRunChange(
        world: LineRunsEngine.WorldSnapshot,
        line: LineRunsEngine.ServiceLineSnapshot,
        after: GameTime,
        paths: LineRunsEngine.PathMemo,
    ): GameTime? = nextRunChange(line, after = after, index = runIndex(line, paths), audit = world.audit)

    /** `GameWorld.pendingRunStarts(of:from:way:paths:)` (decision 1306). */
    fun pendingRunStarts(
        world: LineRunsEngine.WorldSnapshot,
        line: LineRunsEngine.ServiceLineSnapshot,
        from: StationID,
        way: EmptyRunPlatRingDirection? = null,
        paths: LineRunsEngine.PathMemo,
    ): List<Long> {
        val stop = line.stops.indexOf(from).takeIf { it >= 0 }
        if (stop != null && line.stops.lastIndexOf(from) != stop) {
            return LineRunsEngine.pendingRunStartsScan(world, line, from, way)
        }
        val starts = stop?.let {
            pendingRunStarts(line, leaving = it, way = way, at = world.now.seconds, index = runIndex(line, paths))
        }.orEmpty()
        world.audit?.let { audit ->
            audit.pendingStartsFromTheIndex += 1
            check(starts == LineRunsEngine.pendingRunStartsScan(world, line, from, way)) {
                "the runs still to leave a stop found from the index are not those found going through every run"
            }
        }
        return starts
    }

    private fun auditFits(
        line: LineRunsEngine.ServiceLineSnapshot,
        from: Long,
        through: Long,
        index: LineRunIndex,
        audit: LineRunsEngine.AnswerAudit,
    ) {
        for ((place, run) in line.runs.withIndex()) {
            for (day in from..through) {
                val listed = run.fitsListingEveryCall(day)
                audit.fitsChecked += 1
                check(run.fitsOnDay(day) == listed && fits(lastSecond = index.lastSeconds[place], onDay = day) == listed) {
                    "whether a run fits a day is not what listing every call's last second finds"
                }
            }
        }
    }

    private data class DueEntry(val run: Int, val day: Long, val start: Long)
}
