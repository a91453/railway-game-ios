package io.github.a91453.railwaygame

/*
 * Decision 2178 (Android port of decisions 1911 and 2183): the empty-run waiting rule
 * of `Sources/GameCore/Railway/EmptyRunWaits.swift`, rule for rule.
 *
 * Without block sections a train holds its whole path to its next stop; an
 * empty run into a far depot (`lead >= 8` minutes) over single track waits at
 * its platform when a run of its line is due out of a stop on its way before
 * it would be through (within `(now - 600 + 1)..<(now + lead * 60)`), coming
 * toward it, or going either way at the last two stops of its way where it
 * leaves the line.
 *
 * Reuses [GameTime], [StationDemandEngine.weekday], [StationStopEngine] and
 * optionally [DispatchTierEngine.singleHops]. Pure values, exact 64-bit
 * integers; near their ends the seconds a run is due in stop at the most and
 * the least there are. GameCore stays the one authority for a running game;
 * nothing in the app reads this yet. Change iOS first: the tests lock the
 * Swift source.
 */

/** One call of a timetable run (`LineRunTime`). */
internal data class EmptyRunWaitsRunTime(
    val arrival: Long,
    val departure: Long,
)

/** Operating-hour filter on a line's runs (`LineRunHours`, decision 1150). */
internal data class EmptyRunWaitsRunHours(
    val first: Long,
    val last: Long,
) {
    /** Whether [run]'s first departure lies in `first..last` (`LineRunHours.contains(_:)`). */
    fun contains(run: EmptyRunWaitsRun): Boolean {
        val departure = run.times[0].departure
        return first <= departure && departure <= last
    }
}

/** One run of a line's real timetable (`LineRun`, slice read by `EmptyRunWaits`). */
internal data class EmptyRunWaitsRun(
    val from: Int,
    val to: Int,
    val times: List<EmptyRunWaitsRunTime>,
    val days: Int = EVERY_DAY,
) {
    /** Last second any call is timed at, or `null` when [times] is empty (`LineRun.lastSecond`). */
    val lastSecond: Long?
        get() {
            val first = times.firstOrNull() ?: return null
            var last = maxOf(first.arrival, first.departure)
            for (index in 1 until times.size) {
                val time = times[index]
                last = maxOf(last, maxOf(time.arrival, time.departure))
            }
            return last
        }

    /** Whether this run runs on game day [day] (`LineRun.runs(onDay:)`). */
    fun runsOnDay(day: Long): Boolean = (days and (1 shl StationDemandEngine.weekday(day))) != 0

    /** First departure second on game day [day] (`LineRun.start(onDay:)`). */
    fun startOnDay(day: Long): Long =
        Math.addExact(Math.multiplyExact(day, GameTime.SECONDS_PER_DAY), times[0].departure)

    /**
     * Whether the run's last call, plus latest dispatch and terminal dwell,
     * fits in a 64-bit clock on [day] (`LineRun.fits(onDay:)`).
     */
    fun fitsOnDay(day: Long): Boolean = fits(lastSecond = lastSecond, onDay = day)

    companion object {
        const val EVERY_DAY: Int = 0b111_1111
        const val LATEST_DISPATCH: Long = 30L * GameTime.SECONDS_PER_MINUTE
        const val TERMINAL_MINIMUM_DWELL: Long = 42L

        /** `LineRun.fits(lastSecond:onDay:)`. */
        fun fits(lastSecond: Long?, onDay: Long): Boolean {
            val base = try {
                Math.multiplyExact(onDay, GameTime.SECONDS_PER_DAY)
            } catch (_: ArithmeticException) {
                return false
            }
            if (lastSecond == null) return false
            val margin = Math.addExact(
                Math.addExact(Math.addExact(lastSecond, LATEST_DISPATCH), TERMINAL_MINIMUM_DWELL),
                1L,
            )
            return try {
                Math.addExact(base, margin)
                true
            } catch (_: ArithmeticException) {
                false
            }
        }
    }
}

/** A service line snapshot as read by [EmptyRunWaitsEngine] (`ServiceLine`). */
internal data class EmptyRunWaitsLine(
    val id: Long,
    val stops: List<Long>,
    val isRing: Boolean = false,
    val runs: List<EmptyRunWaitsRun> = emptyList(),
    val runHours: EmptyRunWaitsRunHours? = null,
) {
    /** Whether the line sends [run] out (`ServiceLine.sends(_:)`). */
    fun sends(run: EmptyRunWaitsRun): Boolean = runHours?.contains(run) ?: true
}

/**
 * The candidate empty-run departure passed to [EmptyRunWaitsEngine.emptyRunWaits]:
 * its train [id] (looked up as standing in [EmptyRunWaitsWorld.stationStopWorld])
 * and its planned empty-run continuation [movementEdges] (`leaving.movement.edges`).
 */
internal data class EmptyRunWaitsTrain(
    val id: Long,
    val movementEdges: List<TrackEdgeID>,
)

/** World snapshot read by [EmptyRunWaitsEngine] (`GameWorld`). */
internal data class EmptyRunWaitsWorld(
    val isTrafficControlEnabled: Boolean,
    val blockSections: Boolean,
    val clockNow: GameTime,
    val stationStopWorld: StationStopWorld,
)

/** Rules of `Railway/EmptyRunWaits.swift` (decision 1911). */
internal object EmptyRunWaitsEngine {
    /**
     * How long after its scheduled departure a run still keeps an empty run
     * waiting: 10 minutes (`GameWorld.emptyRunWaitsForLate`).
     */
    const val EMPTY_RUN_WAITS_FOR_LATE: Long = 10L * GameTime.SECONDS_PER_MINUTE

    /**
     * Minimum depot lead (in minutes) considered a far depot
     * (`GameWorld.farDepotLead`, `RunDepot.swift`).
     */
    const val FAR_DEPOT_LEAD: Long = 8L

    /**
     * The stop of [on] just past the last one from [from] whose platforms
     * [along] runs through, trying forward (`+1`) then backward (`-1`), or
     * `null` if neither neighbour's platform lies on [along]
     * (`GameWorld.stopPast(_:along:on:)`, decision 1674).
     */
    fun stopPast(
        network: StationStopNetwork,
        from: Int,
        along: List<TrackEdgeID>,
        on: EmptyRunWaitsLine,
    ): Int? {
        val way = along.toHashSet()
        for (step in intArrayOf(1, -1)) {
            var next = from + step
            var last: Int? = null
            while (next in on.stops.indices && network.platformsOf(on.stops[next]).any { it.edge in way }) {
                last = next
                next += step
            }
            if (last != null) return last + step
        }
        return null
    }

    /**
     * Whether [leaving], about to set off empty from a stop of [line] into a
     * depot [lead] minutes away, waits where it stands for a run of the line
     * (`GameWorld.emptyRunWaits(_:of:lead:memo:)`, decision 1911).
     *
     * [singleHops] is evaluated lazily only after the fast guards and
     * [stopPast] succeed, mirroring Swift's evaluation order.
     *
     * Decision 2183: where the platforms of two stations meet it stands at both,
     * and the one the line calls at counts; and the runs of the day before
     * yesterday are looked at too, as one may be timed to leave just before the
     * second midnight.
     */
    fun emptyRunWaits(
        world: EmptyRunWaitsWorld,
        leaving: EmptyRunWaitsTrain,
        line: EmptyRunWaitsLine,
        lead: Long,
        singleHops: () -> List<Boolean>,
    ): Boolean {
        if (!world.isTrafficControlEnabled || world.blockSections || line.isRing || lead < FAR_DEPOT_LEAD) {
            return false
        }
        val from = StationStopEngine.stationsStoppedAt(world.stationStopWorld, leaving.id)
            .firstNotNullOfOrNull { here -> line.stops.indexOf(here).takeIf { it >= 0 } } ?: return false
        val past = stopPast(world.stationStopWorld.network, from, leaving.movementEdges, line) ?: return false
        if (past == from) return false
        val single = singleHops()
        val lowHop = minOf(from, past)
        val highHop = maxOf(from, past)
        if (!single.indices.any { single[it] && lowHop <= it && it < highHop }) return false
        val step = if (past > from) 1L else -1L
        val now = world.clockNow.seconds
        val lateness = EMPTY_RUN_WAITS_FOR_LATE - 1L
        val dueStart = if (now < Long.MIN_VALUE + lateness) Long.MIN_VALUE else now - lateness
        val ahead = if (lead > Long.MAX_VALUE / GameTime.SECONDS_PER_MINUTE) Long.MAX_VALUE else lead * GameTime.SECONDS_PER_MINUTE
        val dueEnd = if (now > Long.MAX_VALUE - ahead) Long.MAX_VALUE else now + ahead
        val today = GameTime.floorDivide(now, GameTime.SECONDS_PER_DAY)
        return line.runs.any { run ->
            val fromDiff = (run.from.toLong() - from.toLong()) * step
            val pastDiff = (past.toLong() - run.from.toLong()) * step
            val runDir = (run.to.toLong() - run.from.toLong()) * step
            if (fromDiff <= 0L || pastDiff < 0L || (runDir >= 0L && pastDiff > 1L) || !line.sends(run)) {
                return@any false
            }
            (today - 2L..today + 1L).any { day ->
                day >= 0L && run.runsOnDay(day) && run.fitsOnDay(day) && run.startOnDay(day).let { dueStart <= it && it < dueEnd }
            }
        }
    }

    /** Convenience overload computing [singleHops] via decision 2150's [DispatchTierEngine]. */
    fun emptyRunWaits(
        world: EmptyRunWaitsWorld,
        leaving: EmptyRunWaitsTrain,
        line: EmptyRunWaitsLine,
        lead: Long,
        dispatchTierWorld: DispatchTierWorld,
        dispatchTierLine: DispatchTierLine,
        memo: DispatchTierMemo = DispatchTierMemo(),
    ): Boolean = emptyRunWaits(
        world = world,
        leaving = leaving,
        line = line,
        lead = lead,
        singleHops = { DispatchTierEngine.singleHops(dispatchTierWorld, dispatchTierLine, memo) },
    )
}
