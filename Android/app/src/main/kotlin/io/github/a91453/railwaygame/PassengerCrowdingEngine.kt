package io.github.a91453.railwaygame

/*
 * Decision 2151 (iOS Phase 5F, decision 149): how crowding turns riders to
 * another route, and how a long way costs a pair its trips. A 1:1 port of
 * GameCore's `Passenger/PassengerCrowding.swift`.
 *
 * Pure values: GameCore stays the one authority for a world, and nothing in
 * the app reads this yet. Whole numbers only; where Swift traps on overflow
 * this throws an [ArithmeticException]. Change iOS first: the tests read the
 * Swift source.
 */

/** When a line runs during the day (iOS `ServiceWindow`). */
internal sealed interface PaxCrowdingWindow {
    /** Whether it runs at this minute of the day, 0 to 1439. */
    fun contains(minuteOfDay: Int): Boolean

    data object AllDay : PaxCrowdingWindow {
        override fun contains(minuteOfDay: Int): Boolean = true
    }

    /** From [open] to before [close], both minutes of the day; [close] may run into the next morning. */
    data class Hours(val open: Int, val close: Int) : PaxCrowdingWindow {
        override fun contains(minuteOfDay: Int): Boolean =
            (if (minuteOfDay < open) minuteOfDay + PaxCrowdingDay.MINUTES else minuteOfDay) in open..<close
    }
}

/** Which level each minute of the day has (iOS `ServiceDay`). */
internal data class PaxCrowdingDay(val bands: List<Band>) {
    /** A level from a minute of the day on, until the next band starts. */
    data class Band(val start: Int, val level: ServiceLevelKind)

    init {
        require(
            bands.firstOrNull()?.start == 0 && bands.last().start < MINUTES &&
                bands.zipWithNext().all { (earlier, later) -> earlier.start < later.start } &&
                bands.none { it.level == ServiceLevelKind.CLOSED },
        ) { "A day's bands start at minute 0 and rise within the day, each with a level trains run at." }
    }

    fun level(minuteOfDay: Int): ServiceLevelKind = bands.last { it.start <= minuteOfDay }.level

    companion object {
        const val MINUTES = 1_440

        /** Peak from 07:00 to 10:00 and 16:00 to 20:00, low from 21:00 to 07:00, off-peak otherwise. */
        val STANDARD = PaxCrowdingDay(
            listOf(
                Band(0, ServiceLevelKind.LOW),
                Band(420, ServiceLevelKind.PEAK),
                Band(600, ServiceLevelKind.OFF_PEAK),
                Band(960, ServiceLevelKind.PEAK),
                Band(1_200, ServiceLevelKind.OFF_PEAK),
                Band(1_260, ServiceLevelKind.LOW),
            ),
        )
    }
}

/** One service of a line one way: the calls its trains make (iOS `PassengerRouteGraph.ServicePath`). */
internal data class PaxCrowdingPath(
    val line: Long,
    /** `null` for the line's own service, otherwise its pattern's index. */
    val pattern: Int?,
    /** Whether it runs from the line's first stop toward its last. */
    val outbound: Boolean,
    val stations: List<Long>,
    /** The seconds from each call to the next. */
    val runSeconds: List<Long>,
    /** The passengers its trains carry a day this way. */
    val dailyCapacity: Long = 0L,
)

/** One ride of a route. */
internal data class PaxCrowdingLeg(val line: Long, val pattern: Int?, val outbound: Boolean, val from: Long, val to: Long)

/** One of a pair's routes, and its whole-minute cost without crowding. */
internal data class PaxCrowdingRoute(val legs: List<PaxCrowdingLeg>, val totalMinutes: Long)

/** A path's run from call [stop] to the next: places in the list of paths and in its calls. */
internal data class PaxCrowdingSegment(val path: Int, val stop: Int)

/** The rules of `PassengerCrowding`. */
internal object PassengerCrowdingEngine {
    /** Minutes up to which a pair keeps all its trips. */
    const val FULL_DEMAND_MINUTES: Long = 30L

    /** Riders of a car at most (iOS `Train.capacityPerCar`). */
    const val CAPACITY_PER_CAR: Long = 352L

    /** What a service with no train is counted to carry: six cars. */
    const val DEFAULT_TRAIN_CAPACITY: Long = 6L * CAPACITY_PER_CAR

    /** The Bureau of Public Roads coefficient, in hundredths (0.15). */
    const val BPR_COEFFICIENT_HUNDREDTHS: Long = 15L

    /** The highest load ratio crowding counts, in thousandths (2). */
    const val MAXIMUM_LOAD: Long = 2_000L

    /** [trips] as a pair whose fastest route takes [minutes] keeps them. */
    fun decayed(trips: Long, minutes: Long): Long {
        if (trips <= 0L || minutes <= FULL_DEMAND_MINUTES) return trips
        val factor = 1_000L * FULL_DEMAND_MINUTES / minutes
        return Math.addExact(Math.multiplyExact(trips, factor), 500L) / 1_000L
    }

    /** What crowding adds to a ride of [seconds] at [load] thousandths of capacity: `seconds × 0.15 × (load/1000)^4`. */
    fun crowdingSeconds(seconds: Long, load: Long): Long {
        val x = load.coerceIn(0L, MAXIMUM_LOAD)
        val square = x * x / 1_000L
        val fourth = square * square / 1_000L
        return Math.multiplyExact(Math.multiplyExact(seconds, BPR_COEFFICIENT_HUNDREDTHS), fourth) / 100_000L
    }

    /**
     * The passengers a service carries a day each way: at each level its open
     * minutes over its headway (`null` when it does not run) in whole trains,
     * times [capacity].
     */
    fun dailyCapacity(
        window: PaxCrowdingWindow,
        day: PaxCrowdingDay,
        capacity: Long,
        headways: (ServiceLevelKind) -> Long?,
    ): Long {
        val minutes = (0..<PaxCrowdingDay.MINUTES).filter(window::contains).groupingBy(day::level).eachCount()
        var trains = 0L
        for (level in listOf(ServiceLevelKind.PEAK, ServiceLevelKind.OFF_PEAK, ServiceLevelKind.LOW)) {
            val open = minutes[level] ?: continue
            val headway = headways(level) ?: continue
            if (headway > 0L) trains += open / headway
        }
        return Math.multiplyExact(trains, capacity)
    }

    /** The weights of a pair's [routes] under the plan's daily loads [used] on the segments of [paths]. */
    fun crowdedWeights(routes: List<PaxCrowdingRoute>, used: Map<PaxCrowdingSegment, Long>, paths: List<PaxCrowdingPath>): List<Long> =
        routes.map { route ->
            var crowding = 0L
            for (segment in segments(route, paths).orEmpty()) {
                val path = paths[segment.path]
                val load = if (path.dailyCapacity > 0L) {
                    Math.multiplyExact(used[segment] ?: 0L, 1_000L) / path.dailyCapacity
                } else {
                    MAXIMUM_LOAD
                }
                crowding = Math.addExact(crowding, crowdingSeconds(path.runSeconds[segment.stop], load))
            }
            // 10000 over the crowded cost in minutes, worked in seconds.
            val seconds = Math.addExact(Math.multiplyExact(maxOf(1L, route.totalMinutes), GameTime.SECONDS_PER_MINUTE), crowding)
            maxOf(1L, 10_000L * GameTime.SECONDS_PER_MINUTE / seconds)
        }

    /**
     * The segments [route] rides; `null` if a leg is on none of [paths]. Each
     * leg is on the first path that calls at its end after its start, and
     * boards at its last call at the start before it gets off.
     */
    fun segments(route: PaxCrowdingRoute, paths: List<PaxCrowdingPath>): List<PaxCrowdingSegment>? =
        route.legs.flatMap { leg -> segments(leg, paths) ?: return null }

    private fun segments(leg: PaxCrowdingLeg, paths: List<PaxCrowdingPath>): List<PaxCrowdingSegment>? {
        for ((index, path) in paths.withIndex()) {
            if (path.line != leg.line || path.pattern != leg.pattern || path.outbound != leg.outbound) continue
            val first = path.stations.indexOf(leg.from)
            if (first < 0) continue
            val to = (first + 1..path.stations.lastIndex).firstOrNull { path.stations[it] == leg.to } ?: continue
            val from = (first..<to).last { path.stations[it] == leg.from }
            return (from..<to).map { PaxCrowdingSegment(index, it) }
        }
        return null
    }
}
