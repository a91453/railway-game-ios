package io.github.a91453.railwaygame

/*
 * Decision 2180 (Android port of decisions 740, 755, 1066 and 1286): a leg's
 * ordered list of up to four platforms, off-list platform detection, and
 * peak concurrent platform occupancy (`mostTrainsAtOnce`), a 1:1 port of
 * `Sources/GameCore/Railway/PlatformList.swift`.
 *
 * Reuses `EmptyRunPlatPlatform`, `EmptyRunPlatRoutePreference`,
 * `EmptyRunPlatPath`, `EmptyRunPlatBerth`, `EmptyRunPlatNetwork`,
 * `EmptyRunPlatPosition`,
 * `EmptyRunPlatScheduledStop` (decision 2153), `InterlockingDirection`,
 * `InterlockingTraversal` (decision 2136), `TrainPosition`,
 * `TimetableExecution`, and `TimetableExecMovement`.
 *
 * Pure values, whole numbers only: GameCore stays the sole authority for a
 * running game. Change iOS first: the tests lock the Swift source.
 */

/** A train snapshot as read by [PlatformListEngine] (`Train`). */
internal data class PlatformListTrain(
    val id: Long,
    val length: Long = 0L,
    val position: TrainPosition? = null,
    val movement: TimetableExecMovement = TimetableExecMovement(),
    val timetable: List<EmptyRunPlatScheduledStop> = emptyList(),
    val timetablePeriod: Long? = null,
    val execution: TimetableExecution? = null,
)

/** One pattern of a service line (`LinePattern.trains`). */
internal data class PlatformListPattern(
    val trains: List<Long> = emptyList(),
)

/** A service line snapshot as read by [PlatformListEngine.mostTrainsAtOnce] (`ServiceLine`). */
internal data class PlatformListLine(
    val id: Long,
    val trains: List<Long> = emptyList(),
    val patterns: List<PlatformListPattern> = emptyList(),
)

/** A leg's preference paired with its ordered platform list (`platformList(of:stop:memo:)`). */
internal data class PlatformListNamed(
    val preference: EmptyRunPlatRoutePreference,
    val list: List<EmptyRunPlatPlatform>,
)

/** Station and platform where a train runs outside its leg's list (`offListPlatform(of:)`). */
internal data class PlatformListOffList(
    val station: Long,
    val platform: EmptyRunPlatPlatform,
)

/** World snapshot read by [PlatformListEngine] (`GameWorld`). */
internal data class PlatformListWorld(
    val network: EmptyRunPlatNetwork,
    val trains: List<PlatformListTrain>,
    val lines: List<PlatformListLine> = emptyList(),
    val isTrafficControlEnabled: Boolean = false,
    val keepLeft: Boolean = false,
) {
    fun train(id: Long): PlatformListTrain? = trains.firstOrNull { it.id == id }

    fun line(id: Long): PlatformListLine? = lines.firstOrNull { it.id == id }
}

/** External routing and rerouting callbacks evaluated by GameCore. */
internal interface PlatformListOps {
    /** `GameWorld.routePreference(for:from:to:paths:)`. */
    fun routePreference(train: PlatformListTrain, from: Int, to: Int): EmptyRunPlatRoutePreference?

    /** `GameWorld.preferredPath(from:preference:length:memo:)`. */
    fun preferredPath(
        start: TrainPosition,
        preference: EmptyRunPlatRoutePreference,
        length: Long,
    ): EmptyRunPlatPath?

    /** `GameWorld.path(from:toStation:length:eligible:keepingLeft:memo:)`. */
    fun pathToBerths(
        start: TrainPosition,
        station: Long,
        length: Long,
        eligible: Set<EmptyRunPlatBerth>,
        keepingLeft: Boolean,
    ): EmptyRunPlatPath?

    /** `GameWorld.rerouted(_:along:stop:cycle:)`. */
    fun rerouted(
        candidate: PlatformListTrain,
        path: EmptyRunPlatPath,
        stop: Int,
        cycle: Long,
    ): PlatformListTrain

    /** `GameWorld.ownDepartures(of:stop:cycle:memo:)` (decision 1286). */
    fun ownDepartures(
        candidate: PlatformListTrain,
        stop: Int,
        cycle: Long,
    ): List<PlatformListTrain>? = null
}

/** Platform-list departure, off-list reporting and peak-occupancy rules (`PlatformList.swift`). */
internal object PlatformListEngine {
    /** Same leg and lane, to [platform] alone with automatic path (`LineRoutePreference.toPlatformAlone(_:)`). */
    fun toPlatformAlone(
        preference: EmptyRunPlatRoutePreference,
        platform: EmptyRunPlatPlatform,
    ): EmptyRunPlatRoutePreference = EmptyRunPlatRoutePreference(
        from = preference.from,
        to = preference.to,
        tracks = emptyList(),
        platform = platform,
        alternates = emptyList(),
        lane = preference.lane,
    )

    /**
     * The platform list the line of [candidate], a service travelling to [stop],
     * names for that leg, with its preference; `null` for a leg without a list
     * (`GameWorld.platformList(of:stop:memo:)`).
     */
    fun platformList(
        candidate: PlatformListTrain,
        stop: Int,
        ops: PlatformListOps,
    ): PlatformListNamed? {
        if (stop !in candidate.timetable.indices) return null
        val from = if (stop == 0) candidate.timetable.size - 1 else stop - 1
        val preference = ops.routePreference(candidate, from, stop) ?: return null
        val list = preference.platformList ?: return null
        return PlatformListNamed(preference = preference, list = list)
    }

    /**
     * [candidate], a service setting off for [stop] of [cycle], along the way to
     * each reachable platform of its leg's list in order; `null` for a leg
     * without a list, empty when none of its platforms can be reached
     * (`GameWorld.listedDepartures(of:stop:cycle:memo:)`).
     */
    fun listedDepartures(
        world: PlatformListWorld,
        candidate: PlatformListTrain,
        stop: Int,
        cycle: Long,
        ops: PlatformListOps,
    ): List<PlatformListTrain>? {
        val position = candidate.position ?: return null
        val named = platformList(candidate, stop, ops) ?: return null
        val departures = mutableListOf<PlatformListTrain>()
        for ((index, platform) in named.list.withIndex()) {
            val path: EmptyRunPlatPath? = when {
                index == 0 -> ops.preferredPath(position, named.preference, candidate.length)

                named.preference.tracks.isNotEmpty() && world.keepLeft -> {
                    val lastEdge = world.network.edge(platform.edge)
                    if (platform in world.network.platforms && platform.length >= candidate.length && lastEdge != null) {
                        val fitting = world.network.berths(platform.station, candidate.length).filter { berth ->
                            berth.traversal.edge == platform.edge &&
                                (
                                    if (berth.traversal.direction == InterlockingDirection.FORWARD) {
                                        berth.offset == platform.end
                                    } else {
                                        berth.offset == Math.subtractExact(lastEdge.length, platform.start)
                                    }
                                    )
                        }.toSet()
                        ops.pathToBerths(position, platform.station, candidate.length, fitting, keepingLeft = true)
                    } else {
                        null
                    }
                }

                else -> {
                    val leg = toPlatformAlone(named.preference, platform)
                    ops.preferredPath(position, leg, candidate.length)
                }
            }
            if (path != null) {
                departures += ops.rerouted(candidate, path, stop, cycle)
            }
        }
        return departures
    }

    /**
     * Departures of [candidate] its leg's list lets it make under traffic
     * control, falling back to `ownDepartures` (decision 1286) when no list
     * exists or none of the listed platforms can be reached
     * (`GameWorld.listedDepartures(of:memo:)`).
     */
    fun listedDepartures(
        world: PlatformListWorld,
        candidate: PlatformListTrain,
        ops: PlatformListOps,
    ): List<PlatformListTrain>? {
        if (!world.isTrafficControlEnabled) return null
        val exec = candidate.execution as? TimetableExecution.TravellingToStop ?: return null
        val listed = listedDepartures(world, candidate, exec.stop, exec.cycle, ops)
        if (!listed.isNullOrEmpty()) return listed
        return ops.ownDepartures(candidate, exec.stop, exec.cycle)
    }

    /**
     * Where train [trainId], under traffic control, is bound for or stands at a
     * platform outside its leg's list (decision 755), or `null`
     * (`GameWorld.offListPlatform(of:)`).
     */
    fun offListPlatform(
        world: PlatformListWorld,
        trainId: Long,
        ops: PlatformListOps,
    ): PlatformListOffList? {
        if (!world.isTrafficControlEnabled) return null
        val train = world.train(trainId) ?: return null
        val execution = train.execution ?: return null
        val position = train.position as? TrainPosition.OnEdge ?: return null
        val named = platformList(train, execution.stop, ops) ?: return null
        val station = named.preference.platform.station
        if (!named.list.any { it in world.network.platforms && it.length >= train.length }) return null
        val platforms = world.network.platformsOf(station)
        val at: List<EmptyRunPlatPlatform> = when (execution) {
            is TimetableExecution.TravellingToStop -> {
                val remaining = train.movement.remainingEdges
                val ahead = world.network.pathAhead(EmptyRunPlatPosition(position.traversal, position.offset), remaining)
                if (ahead.size != remaining.size) return null
                val last = ahead.lastOrNull() ?: position.traversal
                val edge = world.network.edge(last.edge) ?: return null
                val end = train.movement.end ?: edge.length
                // Decision 2194: the far end the way it runs, not the mirrored one too.
                if (last.direction == InterlockingDirection.FORWARD) {
                    platforms.filter { it.edge == last.edge && it.end == end }
                } else {
                    val start = Math.subtractExact(edge.length, end)
                    platforms.filter { it.edge == last.edge && it.start == start }
                }
            }

            is TimetableExecution.WaitingAtStop -> {
                val edge = world.network.edge(position.traversal.edge) ?: return null
                val chainage = if (position.traversal.direction == InterlockingDirection.FORWARD) {
                    position.offset
                } else {
                    Math.subtractExact(edge.length, position.offset)
                }
                platforms.filter { it.edge == position.traversal.edge && it.start <= chainage && chainage <= it.end }
            }
        }
        val platform = at.firstOrNull() ?: return null
        if (at.any { it in named.list }) return null
        return PlatformListOffList(station = station, platform = platform)
    }

    /**
     * The most trains of line [lineId]'s service (its own when [pattern] is
     * `null`) that active timetables have at [station] at once (decision 755,
     * `GameWorld.mostTrainsAtOnce(at:line:pattern:)`).
     */
    fun mostTrainsAtOnce(
        world: PlatformListWorld,
        station: Long,
        lineId: Long,
        pattern: Int? = null,
    ): Int {
        val line = world.line(lineId) ?: return 0
        val ids = if (pattern != null) {
            if (pattern in line.patterns.indices) line.patterns[pattern].trains else emptyList()
        } else {
            line.trains
        }
        var spans = mutableListOf<Pair<Long, Long>>()
        val periods = HashSet<Long?>()
        for (trainId in ids) {
            val train = world.train(trainId) ?: continue
            if (train.execution == null || train.timetable.isEmpty()) continue
            val timetable = train.timetable
            val period = train.timetablePeriod
            periods += period
            val turnsRound = period != null &&
                timetable.size > 1 &&
                timetable.first().station == station &&
                timetable.last().station == station
            for ((index, stop) in timetable.withIndex()) {
                if (stop.station != station) continue
                if (turnsRound && index == 0) continue
                val start = stop.arrival.seconds
                var end = stop.departure.seconds
                if (turnsRound && index == timetable.size - 1) {
                    val firstDep = timetable[0].departure.seconds
                    val p = checkNotNull(period)
                    val next = firstDep + p
                    val overflow = ((firstDep xor next) and (p xor next)) < 0L
                    if (!overflow) end = maxOf(end, next)
                }
                // Matches Swift's `max(end, start &+ 1)` (wrapping add on Int64.max).
                spans += start to maxOf(end, start + 1L)
            }
        }
        val singlePeriod = if (periods.size == 1) periods.first() else null
        if (singlePeriod != null && singlePeriod > 0L) {
            val folded = mutableListOf<Pair<Long, Long>>()
            for ((spanStart, spanEnd) in spans) {
                val length = minOf(Math.subtractExact(spanEnd, spanStart), singlePeriod)
                val start = ((spanStart % singlePeriod) + singlePeriod) % singlePeriod
                val end = Math.addExact(start, length)
                if (end <= singlePeriod) {
                    folded += start to end
                } else {
                    folded += start to singlePeriod
                    folded += 0L to (end - singlePeriod)
                }
            }
            spans = folded
        }
        // Ends (-1) before starts (+1) at the same second.
        val events = ArrayList<Pair<Long, Int>>(spans.size * 2)
        for ((start, end) in spans) {
            events += start to 1
            events += end to -1
        }
        events.sortWith(compareBy<Pair<Long, Int>>({ it.first }, { it.second }))
        var now = 0
        var most = 0
        for ((_, change) in events) {
            now += change
            if (now > most) most = now
        }
        return most
    }
}
