package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.EmptyRunPlatRingDirection.INNER
import io.github.a91453.railwaygame.EmptyRunPlatRingDirection.OUTER
import io.github.a91453.railwaygame.LineCapacityEngine.ServiceCapacityProfile
import io.github.a91453.railwaygame.LineRoutePreferenceEngine.LineRoutePreference

/*
 * Decision 2196 (Android 1:1 port of ARCHITECTURE decision 32 and the line
 * rules after it: 36, 38, 39, 49, 61, 133, 172, 209, 309, 535, 564, 1150 and
 * 1195): `Sources/GameCore/Railway/ServiceLine.swift`, rule for rule, over plain
 * values.
 *
 * A line with its stops, patterns, hours, levels of service, trains, colour
 * and code; how many trains each of its services runs and how far apart; the
 * way round a ring; the direction a train goes; and its save format.
 *
 * GameCore stays the only authority for a running game. Nothing here changes a
 * line: what is `mutating` in Swift answers the changed line. Whole numbers
 * only. Where Swift traps on overflow this throws [ArithmeticException], where
 * a precondition fails [IllegalArgumentException] or
 * [IndexOutOfBoundsException], where decoding fails
 * [MultiRegionDecodingException]. Change iOS first: the tests lock the Swift source.
 */

/** A service line and its service (`ServiceLine.swift`). */
internal object ServiceLineEngine {
    /** `GameTime.minutesPerDay`. */
    const val MINUTES_PER_DAY: Long = 24L * 60L

    /** How long a train stands at a stop on the way, in minutes (`ServiceLine.dwellMinutes`). */
    const val DWELL_MINUTES: Long = 1L

    /** The longest dwell a line may be given (`ServiceLine.maximumDwellSeconds`). */
    const val MAXIMUM_DWELL_SECONDS: Long = 600L

    /** How long a train stands at either end, in minutes (`ServiceLine.terminalDwellMinutes`). */
    const val TERMINAL_DWELL_MINUTES: Long = 2L

    /** The least time between two trains of a service (`ServiceLine.minimumHeadwayMinutes`). */
    const val MINIMUM_HEADWAY_MINUTES: Long = 2L

    /** The most trains a day one way over a segment (`ServiceLine.segmentCapacity`). */
    const val SEGMENT_CAPACITY: Int = (MINUTES_PER_DAY / MINIMUM_HEADWAY_MINUTES).toInt()

    /** The dwell a line may be given (`ServiceLine.dwellRange`). */
    val DWELL_RANGE: LongRange = ServiceDwellEngine.MINIMUM..MAXIMUM_DWELL_SECONDS

    // region Levels, hours and bands

    /** `LineID`. */
    @JvmInline
    value class LineID(val rawValue: Long) : Comparable<LineID> {
        override fun compareTo(other: LineID): Int = rawValue.compareTo(other.rawValue)
    }

    /** How much service a time of day needs (`ServiceLevel`). */
    enum class ServiceLevel(override val rawValue: String) : MultiRegionRawValue {
        PEAK("peak"),
        OFF_PEAK("offPeak"),
        LOW("low"),
    }

    /** Which way along a line (`LineDirection`). */
    enum class LineDirection(override val rawValue: String) : MultiRegionRawValue {
        OUTBOUND("outbound"),
        INBOUND("inbound"),
    }

    /** The minute of the day at [time], 0 to 1439, before second 0 as well (`GameTime.minuteOfDay`). */
    fun minuteOfDay(time: GameTime): Int = Math.floorMod(minute(time), MINUTES_PER_DAY).toInt()

    /** `GameTime.minute`: rounded down. */
    private fun minute(time: GameTime): Long = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_MINUTE)

    /** When a line runs (`ServiceWindow`). */
    sealed interface ServiceWindow : MultiRegionEncodable {
        val isValid: Boolean

        /** Whether the line runs at [minute] of the day; hours past midnight belong to the day before. */
        fun contains(minuteOfDay: Int): Boolean

        data object AllDay : ServiceWindow {
            override val isValid: Boolean get() = true

            override fun contains(minuteOfDay: Int): Boolean = true

            override fun toJson(): JsonValue = MultiRegionJson.text("allDay")
        }

        data class Hours(val open: Int, val close: Int) : ServiceWindow {
            override val isValid: Boolean get() = open in 0..1439 && open < close && close <= LATEST_CLOSE

            override fun contains(minuteOfDay: Int): Boolean {
                val counted = if (minuteOfDay < open) Math.addExact(minuteOfDay, 1440) else minuteOfDay
                return counted in open..<close
            }

            override fun toJson(): JsonValue = MultiRegionJson.obj("open" to number(open), "close" to number(close))
        }

        companion object {
            /** 6:00 the next morning (`ServiceWindow.latestClose`). */
            const val LATEST_CLOSE: Int = 1800

            /** 6:00 to midnight (`ServiceWindow.standard`). */
            val STANDARD: ServiceWindow = Hours(open = 360, close = 1440)

            fun fromJson(json: JsonValue): ServiceWindow {
                if (json is JsonValue.Text) {
                    if (json.value != "allDay") corrupt("Unknown service window \"${json.value}\".")
                    return AllDay
                }
                val members = MultiRegionJsonObject(json)
                val window = Hours(open = members.int("open"), close = members.int("close"))
                if (!window.isValid) corrupt("A service window opens in 0...1439 and closes after it, by 1800.")
                return window
            }
        }
    }

    /** How many trains a service runs at each level (`TrainsInService`). */
    data class TrainsInService(val peak: Int, val offPeak: Int, val low: Int) : MultiRegionEncodable {
        operator fun get(level: ServiceLevel): Int = when (level) {
            ServiceLevel.PEAK -> peak
            ServiceLevel.OFF_PEAK -> offPeak
            ServiceLevel.LOW -> low
        }

        val isValid: Boolean get() = peak in 0..MAXIMUM && offPeak in 0..MAXIMUM && low in 0..MAXIMUM

        override fun toJson(): JsonValue =
            MultiRegionJson.obj("peak" to number(peak), "offPeak" to number(offPeak), "low" to number(low))

        companion object {
            const val MAXIMUM: Int = 1_000
            val NONE: TrainsInService = TrainsInService(peak = 0, offPeak = 0, low = 0)

            fun fromJson(json: JsonValue): TrainsInService {
                val members = MultiRegionJsonObject(json)
                val trains = TrainsInService(members.int("peak"), members.int("offPeak"), members.int("low"))
                if (!trains.isValid) corrupt("Trains in service cannot be negative.")
                return trains
            }
        }
    }

    /** The minutes between trains a service aims at, at each level (`TargetHeadways`, decision 38). */
    data class TargetHeadways(val peak: Long? = null, val offPeak: Long? = null, val low: Long? = null) : MultiRegionEncodable {
        operator fun get(level: ServiceLevel): Long? = when (level) {
            ServiceLevel.PEAK -> peak
            ServiceLevel.OFF_PEAK -> offPeak
            ServiceLevel.LOW -> low
        }

        val isValid: Boolean
            get() = listOf(peak, offPeak, low).all { it == null || it in MINIMUM_HEADWAY_MINUTES..MINUTES_PER_DAY }

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "peak" to peak?.let(MultiRegionJson::number),
            "offPeak" to offPeak?.let(MultiRegionJson::number),
            "low" to low?.let(MultiRegionJson::number),
        )

        companion object {
            val NONE: TargetHeadways = TargetHeadways()

            fun fromJson(json: JsonValue): TargetHeadways {
                val members = MultiRegionJsonObject(json)
                fun target(key: String): Long? = if (key in members.keys) members.long(key) else null
                val targets = TargetHeadways(target("peak"), target("offPeak"), target("low"))
                if (!targets.isValid) corrupt("A target headway is 2 to 1440 minutes.")
                return targets
            }
        }
    }

    /** The level of service each part of the day needs (`ServiceDay`). */
    data class ServiceDay(val bands: List<Band>) : MultiRegionEncodable {
        /** From minute [start] of the day to the next band (`ServiceDay.Band`). */
        data class Band(val start: Int, val level: ServiceLevel) : MultiRegionEncodable {
            override fun toJson(): JsonValue =
                MultiRegionJson.obj("start" to number(start), "level" to MultiRegionJson.text(level.rawValue))
        }

        val isValid: Boolean
            get() = bands.isNotEmpty() && bands.first().start == 0 && bands.last().start < 1440 &&
                bands.zipWithNext().all { (a, b) -> a.start < b.start }

        fun level(atMinuteOfDay: Int): ServiceLevel =
            requireNotNull(bands.lastOrNull { it.start <= atMinuteOfDay }) { "no band has begun by minute $atMinuteOfDay" }.level

        override fun toJson(): JsonValue = MultiRegionJson.array(bands)

        companion object {
            val STANDARD: ServiceDay = ServiceDay(
                listOf(
                    Band(0, ServiceLevel.LOW),
                    Band(420, ServiceLevel.PEAK),
                    Band(600, ServiceLevel.OFF_PEAK),
                    Band(960, ServiceLevel.PEAK),
                    Band(1200, ServiceLevel.OFF_PEAK),
                    Band(1260, ServiceLevel.LOW),
                ),
            )

            fun fromJson(json: JsonValue): ServiceDay {
                val day = ServiceDay(
                    MultiRegionJson.list(json) {
                        val members = MultiRegionJsonObject(it)
                        Band(members.int("start"), members.enum<ServiceLevel>("level"))
                    },
                )
                if (!day.isValid) corrupt("A service day's bands start at minute 0 and strictly increase within the day.")
                return day
            }
        }
    }

    // endregion

    // region Colour and code

    /** A line's colour, 0 to 0xFFFFFF (`LineColor`). */
    @ConsistentCopyVisibility
    data class LineColor private constructor(val rgb: Int) : MultiRegionEncodable {
        override fun toJson(): JsonValue = number(rgb)

        companion object {
            /** `LineColor.init(rgb:)`. */
            fun of(rgb: Long): LineColor? = if (rgb in 0L..0xFF_FFFFL) LineColor(rgb.toInt()) else null

            val PRESETS: List<LineColor> = listOf(
                0xF5F5F5, 0xEF5350, 0xFF7043, 0xFFD54F, 0xAED581, 0x66BB6A, 0x26A69A, 0x4DD0E1, 0x42A5F5, 0x5C6BC0,
                0xAB47BC, 0xEC407A, 0xFF80AB, 0xA1887F, 0x78909C, 0xFFCC02, 0xFF6E40, 0x00E5FF, 0x69F0AE, 0xEEFF41,
            ).map(::LineColor)

            fun fromJson(json: JsonValue): LineColor =
                of(MultiRegionJson.asLong(json)) ?: corrupt("A line colour is 0 to 0xFFFFFF.")
        }
    }

    /** One to three capital letters A to Z and digits (`LineCode`). */
    @ConsistentCopyVisibility
    data class LineCode private constructor(val text: String) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.text(text)

        companion object {
            const val MAXIMUM_LENGTH: Int = 3

            /** `LineCode.init(_:)`. */
            fun of(text: String): LineCode? =
                if (text.length in 1..MAXIMUM_LENGTH && text.all { it in 'A'..'Z' || it in '0'..'9' }) LineCode(text) else null

            fun fromJson(json: JsonValue): LineCode = of(MultiRegionJson.asText(json))
                ?: corrupt("A line code is one to $MAXIMUM_LENGTH capital letters A to Z and digits.")
        }
    }

    // endregion

    // region Patterns

    /** A service that calls at some of its line's stops (`LinePattern`, decision 39). */
    data class LinePattern(
        val calls: List<Int>,
        val routePreferences: List<LineRoutePreference> = emptyList(),
        val trainsInService: TrainsInService = TrainsInService.NONE,
        val targetHeadways: TargetHeadways = TargetHeadways.NONE,
        val trains: List<TrainID> = emptyList(),
        val lastDispatch: GameTime? = null,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "calls" to JsonValue.Array(calls.map { number(it) }),
            "routePreferences" to routePreferences.ifEmpty { null }?.let { MultiRegionJson.array(it) },
            "trainsInService" to trainsInService.toJson(),
            "targetHeadways" to targetHeadways.takeIf { it != TargetHeadways.NONE }?.toJson(),
            "trains" to trains.ifEmpty { null }?.let(::array),
            "lastDispatch" to lastDispatch?.let(::time),
        )

        companion object {
            /** Two calls or more in increasing order, of a line of [stopCount] stops (`isCallList(_:stopCount:)`). */
            fun isCallList(calls: List<Int>, stopCount: Int): Boolean =
                calls.size >= 2 && calls[0] >= 0 && calls.last() < stopCount && calls.zipWithNext().all { (a, b) -> a < b }

            fun fromJson(json: JsonValue): LinePattern {
                val members = MultiRegionJsonObject(json)
                val pattern = LinePattern(
                    calls = members.list("calls", ::int),
                    routePreferences = members.listed("routePreferences", LineRoutePreference::fromJson),
                    trainsInService = TrainsInService.fromJson(members.value("trainsInService")),
                    targetHeadways = members.given("targetHeadways", TargetHeadways::fromJson) ?: TargetHeadways.NONE,
                    trains = members.listed("trains", TrainID::fromJson),
                    lastDispatch = members.given("lastDispatch", ::gameTime),
                )
                if (!isCallList(pattern.calls, Int.MAX_VALUE)) corrupt("A pattern calls at two stops or more, in strictly increasing order.")
                val adjacent = pattern.calls.zipWithNext()
                val legs = pattern.routePreferences.map { it.from to it.to }
                if (legs.toSet().size != legs.size || !pattern.routePreferences.all { route ->
                        route.lane == null && (route.from to route.to in adjacent || route.to to route.from in adjacent)
                    }
                ) {
                    corrupt("Pattern preferences must name distinct directed adjacent calls, with no lane.")
                }
                if (!ascend(pattern.trains)) corrupt("A pattern's trains must be listed once each, in ascending order.")
                if ((pattern.lastDispatch?.seconds ?: 0L) < 0L) corrupt("A pattern cannot have sent a train out before second 0.")
                return pattern
            }
        }
    }

    /** Trains sent out one after another: a service, or one way round a ring (`DispatchStream`). */
    data class DispatchStream(val service: Int, val direction: EmptyRunPlatRingDirection?)

    // endregion

    /** How many trains a service runs, as wide as Swift's `Int`, and the minutes between them. */
    data class Service(val trains: Long, val headway: Long)

    /** What each service runs, `null` for none, and the trains a day over each segment (`services(at:roundTrips:capacities:)`). */
    data class Services(val plans: List<Service?>, val loads: List<Int>)

    /** A line without a station, and the places of the patterns it lost (`removingStation(_:)`). */
    data class WithoutStation(val line: ServiceLine, val droppedPatterns: List<Int>)

    /** A line trains run on (`ServiceLine`). */
    data class ServiceLine(
        val id: LineID,
        val name: String,
        val stops: List<StationID>,
        val routePreferences: List<LineRoutePreference> = emptyList(),
        val performance: TrainPerformance = TrainPerformance.STANDARD,
        val window: ServiceWindow = ServiceWindow.STANDARD,
        val trainsInService: TrainsInService = TrainsInService.NONE,
        val targetHeadways: TargetHeadways = TargetHeadways.NONE,
        val trains: List<TrainID> = emptyList(),
        val lastDispatch: GameTime? = null,
        val patterns: List<LinePattern> = emptyList(),
        val isRing: Boolean = false,
        val outerLastDispatch: GameTime? = null,
        val color: LineColor? = null,
        val code: LineCode? = null,
        val runs: List<LineRunsEngine.LineRun> = emptyList(),
        /** The day each run last sent a train out. */
        val runDays: List<Long?> = emptyList(),
        val isFreight: Boolean = false,
        val keepsRight: Boolean = false,
        val deadheadDistance: Long = 0L,
        val dwellSeconds: Long? = null,
        val depots: List<StationID> = emptyList(),
        val dispatchPattern: DispatchPattern = DispatchPattern.Even,
        val endLastDispatch: GameTime? = null,
        val opensPair: Boolean = false,
        val runHours: LineRunsEngine.LineRunHours? = null,
        val outboundMelody: AssignedDepartureMelody? = null,
        val inboundMelody: AssignedDepartureMelody? = null,
    ) : MultiRegionEncodable {
        val depot: StationID? get() = depots.firstOrNull()

        val isHighSpeed: Boolean get() = !isFreight && performance.isHighSpeed

        val hasRuns: Boolean get() = runs.isNotEmpty()

        /** The line with nothing that changes as trains are sent out (`withoutDispatchTimes`). */
        val withoutDispatchTimes: ServiceLine
            get() = copy(
                lastDispatch = null,
                outerLastDispatch = null,
                endLastDispatch = null,
                opensPair = false,
                runDays = emptyList(),
                deadheadDistance = 0L,
                patterns = patterns.map { it.copy(lastDispatch = null) },
            )

        // Other files' rules of a line, as their ports have them.

        /** The line as `LineRoutePreference.swift`'s rules read it. */
        val routes: LineRoutePreferenceEngine.ServiceLineSnapshot
            get() = LineRoutePreferenceEngine.ServiceLineSnapshot(
                id = id.rawValue,
                stops = stops,
                isRing = isRing,
                routePreferences = routePreferences,
                trains = trains,
                patterns = patterns.map { LineRoutePreferenceEngine.PatternSnapshot(it.calls, it.routePreferences, it.trains) },
                runs = runs,
                runDays = runDays,
                runHours = runHours,
            )

        // region Editing

        /**
         * The line without station [station], its runs left out, or `null` when
         * too few stops are left (`removingStation(_:)`). Two calls at one
         * station that come together become one.
         */
        fun removingStation(station: StationID): WithoutStation? {
            var index = ArrayList<Int?>()
            val kept = ArrayList<StationID>()
            for (stop in stops) {
                if (stop == station) {
                    index += null
                } else {
                    if (kept.lastOrNull() != stop) kept += stop
                    index += kept.size - 1
                }
            }
            if (isRing && kept.size > 1 && kept.first() == kept.last()) {
                kept.removeAt(kept.lastIndex)
                index = index.mapTo(ArrayList()) { if (it == kept.size) 0 else it }
            }
            if (!(if (isRing) isRingStopList(kept) else isStopList(kept))) return null

            fun moved(routes: List<LineRoutePreference>): List<LineRoutePreference> = routes.mapNotNull { route ->
                val from = index.getOrNull(route.from)
                val to = index.getOrNull(route.to)
                if (from == null || to == null) null else route.between(from, to)
            }
            val dropped = ArrayList<Int>()
            val left = ArrayList<LinePattern>()
            for ((place, pattern) in patterns.withIndex()) {
                val calls = ArrayList<Int>()
                for (call in pattern.calls) {
                    val new = index[call]
                    if (new != null && calls.lastOrNull() != new) calls += new
                }
                if (LinePattern.isCallList(calls, kept.size)) {
                    left += pattern.copy(calls = calls, routePreferences = moved(pattern.routePreferences))
                } else {
                    dropped += place
                }
            }
            val line = copy(
                stops = kept,
                routePreferences = moved(routePreferences),
                patterns = left,
                runs = emptyList(),
                runDays = emptyList(),
                runHours = null,
            )
            val read = line.routes
            fun valid(service: Int): List<LineRoutePreference> {
                val order = read.routeOrder(service)
                val legs = HashSet<LineRoutePreferenceEngine.Leg>()
                return read.routesOfService(service).filter { read.isValidRoute(it, order) && legs.add(it.leg) }
            }
            return WithoutStation(
                line.copy(
                    routePreferences = valid(0),
                    patterns = left.mapIndexed { place, pattern -> pattern.copy(routePreferences = valid(place + 1)) },
                ),
                dropped,
            )
        }

        // endregion

        // region Rings

        /** The way round [train] runs: trains of even place the inner way (`ringDirection(of:)`). */
        fun ringDirection(of: TrainID): EmptyRunPlatRingDirection? {
            val index = trains.indexOf(of)
            return if (!isRing || index < 0) null else if (index % 2 == 0) INNER else OUTER
        }

        fun ringTrains(direction: EmptyRunPlatRingDirection): List<TrainID> =
            trains.filterIndexed { index, _ -> (index % 2 == 0) == (direction == INNER) }

        /** Whether trains run [direction] round; one train alone runs the inner way (`ringWayRuns(_:)`). */
        fun ringWayRuns(direction: EmptyRunPlatRingDirection): Boolean = direction == INNER || trains.size != 1

        /** The stop at [station] when there is just one (`uniqueStop(_:)`). */
        fun uniqueStop(station: StationID): Int? = stops.indices.filter { stops[it] == station }.singleOrNull()

        /** The stops of one lap from stop [from] back to it (`ringCalls(_:from:)`). */
        fun ringCalls(direction: EmptyRunPlatRingDirection, from: Int = 0): List<Int> {
            // Swift's slices take `from == stops.count` going the inner way.
            require(from in 0..(if (direction == INNER) stops.size else stops.size - 1)) { "a lap starts at a stop" }
            return when (direction) {
                INNER -> (from until stops.size) + (0 until from) + from
                OUTER -> (from downTo 0) + (stops.size - 1 downTo from + 1) + from
            }
        }

        /** On from stop [from] to the first, then one lap (`ringCallsToFirst(_:from:)`). */
        fun ringCallsToFirst(direction: EmptyRunPlatRingDirection, from: Int): List<Int> {
            if (from <= 0) return ringCalls(direction)
            require(from <= (if (direction == INNER) stops.size else stops.size - 1)) { "a lap starts at a stop" }
            val toFirst = if (direction == INNER) (from until stops.size).toList() else (from downTo 1).toList()
            return toFirst + ringCalls(direction)
        }

        // endregion

        // region Dispatch streams

        val dispatchStreams: List<DispatchStream>
            get() = if (isRing) {
                EmptyRunPlatRingDirection.entries.map { DispatchStream(0, it) }
            } else {
                (0 until serviceCount).map { DispatchStream(it, null) }
            }

        fun dispatchStream(of: TrainID): DispatchStream? = dispatchStreams.firstOrNull { of in trainsOf(it) }

        fun trainsOf(stream: DispatchStream): List<TrainID> = stream.direction?.let(::ringTrains) ?: trainsOfService(stream.service)

        fun lastDispatch(of: DispatchStream): GameTime? = when (of.direction) {
            INNER -> lastDispatch
            OUTER -> outerLastDispatch
            null -> lastDispatchOfService(of.service)
        }

        /** The line with [time] as the last time [of] sent a train out (`recordDispatch(of:at:)`). */
        fun recordDispatch(of: DispatchStream, time: GameTime): ServiceLine = when (of.direction) {
            INNER -> copy(lastDispatch = time)
            OUTER -> copy(outerLastDispatch = time)
            null -> recordDispatchOfService(of.service, time)
        }

        // endregion

        // region Services

        /** The line's own service, and one for each pattern (`serviceCount`). */
        val serviceCount: Int get() = 1 + patterns.size

        /** The service of pattern [pattern], the line's own for `null` (`service(_:)`). */
        fun service(pattern: Int?): Int? = if (pattern == null) 0 else if (pattern in patterns.indices) pattern + 1 else null

        fun callsOfService(service: Int): List<Int> = if (service == 0) stops.indices.toList() else patterns[service - 1].calls

        fun trainsOfService(service: Int): List<TrainID> = if (service == 0) trains else patterns[service - 1].trains

        fun lastDispatchOfService(service: Int): GameTime? = if (service == 0) lastDispatch else patterns[service - 1].lastDispatch

        fun recordDispatchOfService(service: Int, time: GameTime): ServiceLine {
            if (service == 0) return copy(lastDispatch = time)
            val changed = patterns.toMutableList()
            changed[service - 1] = changed[service - 1].copy(lastDispatch = time)
            return copy(patterns = changed)
        }

        val assignedTrains: List<TrainID> get() = (trains + patterns.flatMap { it.trains }).sorted()

        /** Whether a train of the line calls at [station] (`hasTrainsCalling(at:)`). */
        fun hasTrainsCalling(at: StationID): Boolean =
            trains.isNotEmpty() && at in stops ||
                patterns.any { pattern -> pattern.trains.isNotEmpty() && pattern.calls.any { it in stops.indices && stops[it] == at } }

        /** Whether any service runs trains at [level] (`setsTrains(at:)`). */
        fun setsTrains(at: ServiceLevel): Boolean {
            if (hasRuns) return trains.isNotEmpty()
            val least = if (isRing) 2 else 1
            return targetHeadways[at] != null || trainsInService[at] >= least ||
                patterns.any { it.targetHeadways[at] != null || it.trainsInService[at] >= least }
        }

        /** The line's own service at [level] (`service(at:roundTrip:)`). */
        fun service(at: ServiceLevel, roundTrip: Long): Service? = service(trainsInService, targetHeadways, at, roundTrip)

        /**
         * What each service runs at [level] when a round trip takes it
         * [roundTrips] minutes, first come first served over the room of each
         * segment and single track (`services(at:roundTrips:capacities:)`).
         */
        fun services(level: ServiceLevel, roundTrips: List<Long?>, capacities: List<ServiceCapacityProfile?>? = null): Services {
            if (hasRuns) {
                val segments = if (isRing) stops.size else stops.size - 1
                if (roundTrips.firstOrNull() == null || trains.isEmpty()) return Services(listOf(null), List(segments) { 0 })
                val headway = routes.toRunsSnapshot().runHeadway
                return Services(listOf(Service(trains.size.toLong(), headway)), List(segments) { load(headway) })
            }
            if (isRing) {
                val plan = roundTrips.firstOrNull()?.let { ringService(trainsInService, targetHeadways, level, it, capacities?.firstOrNull()) }
                    ?: return Services(listOf(null), List(stops.size) { 0 })
                return Services(listOf(plan), List(stops.size) { load(plan.headway) })
            }
            val loads = IntArray(stops.size - 1)
            val occupied = LongArray(stops.size - 1)
            val day = MINUTES_PER_DAY * GameTime.SECONDS_PER_MINUTE
            val plans = roundTrips.mapIndexed { place, roundTrip ->
                val counts = if (place == 0) trainsInService else patterns[place - 1].trainsInService
                val targets = if (place == 0) targetHeadways else patterns[place - 1].targetHeadways
                val calls = callsOfService(place)
                val span = calls.first() until calls.last()
                val capacity = capacities?.get(place)
                val wanted = (if (roundTrip == null) null else service(counts, targets, level, roundTrip, capacity)) ?: return@mapIndexed null
                roundTrip!!
                val room = span.minOf { SEGMENT_CAPACITY - loads[it] }
                var fits = 0L
                var tooMany = Math.addExact(wanted.trains, 1L)
                while (tooMany - fits > 1L) {
                    val middle = fits + (tooMany - fits) / 2L
                    val gap = headway(middle, roundTrip, targets[level])
                    val singleFits = capacity == null || capacity.work.indices.all { segment ->
                        ServiceCapacityProfile.usage(capacity.work[segment], gap) <= Math.subtractExact(day, occupied[segment])
                    }
                    if (load(gap) <= room && singleFits) fits = middle else tooMany = middle
                }
                if (fits <= 0L) return@mapIndexed null
                val headway = headway(fits, roundTrip, targets[level])
                for (segment in span) loads[segment] += load(headway)
                if (capacity != null) {
                    for (segment in capacity.work.indices) {
                        occupied[segment] = Math.addExact(occupied[segment], ServiceCapacityProfile.usage(capacity.work[segment], headway))
                    }
                }
                Service(fits, headway)
            }
            return Services(plans, loads.toList())
        }

        /** When the level of service or the line's hours next change after [after] (`nextChange(after:in:)`). */
        fun nextChange(after: GameTime, day: ServiceDay): GameTime? {
            val hours = window as? ServiceWindow.Hours
            val minutes = day.bands.map { it.start } + if (hours == null) emptyList() else listOf(hours.open, hours.close % MINUTES_PER_DAY.toInt())
            val today = minuteOfDay(after)
            return minutes.mapNotNull { minute ->
                val ahead = (minute - today + MINUTES_PER_DAY - 1L) % MINUTES_PER_DAY + 1L
                val at = EmptyRunPlatNetwork.sumOrNull(minute(after), ahead)
                if (at == null || Math.multiplyHigh(at, GameTime.SECONDS_PER_MINUTE) != (at * GameTime.SECONDS_PER_MINUTE shr 63)) {
                    null
                } else {
                    GameTime(at * GameTime.SECONDS_PER_MINUTE)
                }
            }.minOrNull()
        }

        // endregion

        // region Directions and melodies

        fun departureMelody(direction: LineDirection): AssignedDepartureMelody? =
            if (direction == LineDirection.OUTBOUND) outboundMelody else inboundMelody

        /** The way trains leave [station]: back from the last stop, else out (`direction(at:)`). */
        fun direction(at: StationID): LineDirection =
            if (!isRing && stops.lastOrNull() == at && stops.first() != at) LineDirection.INBOUND else LineDirection.OUTBOUND

        /** The way [of] goes leaving stop [leavingStopAt] of its timetable, or the one it is at or has left (`direction(of:leavingStopAt:at:)`). */
        fun direction(of: Train, leavingStopAt: Int? = null, at: StationID? = null): LineDirection {
            val timetable = of.timetable
            val departing = leavingStopAt ?: when (val execution = of.execution) {
                null -> null
                is ServiceDwellExecution.WaitingAtStop -> execution.stop
                is ServiceDwellExecution.TravellingToStop ->
                    if (execution.stop > 0) execution.stop - 1 else if (timetable.isEmpty()) null else timetable.size - 1
            }
            if (departing != null && departing in timetable.indices) {
                fun station(call: Int): StationID = timetable[call].station
                val next = if (departing + 1 < timetable.size) departing + 1 else if (isRing || of.timetablePeriod != null) 0 else null
                val resolved = if (next != null) {
                    direction(station(departing), station(next), if (departing > 0) station(departing - 1) else null)
                } else if (departing > 0) {
                    direction(station(departing - 1), station(departing), if (departing > 1) station(departing - 2) else null)
                } else {
                    null
                }
                if (resolved != null) return resolved
            }
            if (isRing) return if (ringDirection(of.id) == OUTER) LineDirection.INBOUND else LineDirection.OUTBOUND
            return if (at != null) direction(at) else LineDirection.OUTBOUND
        }

        /** The way from [from] to [to], after [cameFrom] where a station comes up twice (`direction(from:to:cameFrom:)`). */
        fun direction(from: StationID, to: StationID, cameFrom: StationID? = null): LineDirection? {
            if (from == to || stops.isEmpty()) return null
            val count = stops.size
            if (isRing && count < 3) return null
            val starts = stops.indices.filter { stops[it] == from }
            val ends = stops.indices.filter { stops[it] == to }
            var best: LineDirection? = null
            var bestDistance = 0
            var bestCame = false
            for (i in starts) {
                val came = !isRing && cameFrom != null && (stops.getOrNull(i - 1) == cameFrom || stops.getOrNull(i + 1) == cameFrom)
                for (j in ends) {
                    val distance: Int
                    val outbound: Boolean
                    if (isRing) {
                        val forward = (j - i + count) % count
                        val backward = (i - j + count) % count
                        // Half way round either way says nothing.
                        if (forward == backward) continue
                        distance = minOf(forward, backward)
                        outbound = forward < backward
                    } else {
                        distance = Math.abs(j - i)
                        outbound = i < j
                    }
                    if (best == null || (if (came != bestCame) came else distance < bestDistance)) {
                        best = if (outbound) LineDirection.OUTBOUND else LineDirection.INBOUND
                        bestDistance = distance
                        bestCame = came
                    }
                }
            }
            return best
        }

        // endregion

        // region Saving

        override fun toJson(): JsonValue {
            fun flag(value: Boolean): JsonValue? = if (value) JsonValue.Bool(true) else null
            return MultiRegionJson.obj(
                "id" to MultiRegionJson.number(id.rawValue),
                "name" to MultiRegionJson.text(name),
                "stops" to array(stops),
                "routePreferences" to routePreferences.ifEmpty { null }?.let { MultiRegionJson.array(it) },
                "performance" to performance.takeIf { it != TrainPerformance.STANDARD }?.toJson(),
                "window" to window.toJson(),
                "trainsInService" to trainsInService.toJson(),
                "targetHeadways" to targetHeadways.takeIf { it != TargetHeadways.NONE }?.toJson(),
                "trains" to trains.ifEmpty { null }?.let(::array),
                "lastDispatch" to lastDispatch?.let(::time),
                "patterns" to patterns.ifEmpty { null }?.let { MultiRegionJson.array(it) },
                "ring" to flag(isRing),
                "outerLastDispatch" to outerLastDispatch?.let(::time),
                "color" to color?.toJson(),
                "code" to code?.toJson(),
                "freight" to flag(isFreight),
                "keepsRight" to flag(keepsRight),
                "deadheadDistance" to deadheadDistance.takeIf { it > 0L }?.let(MultiRegionJson::number),
                "dwellSeconds" to dwellSeconds?.let(MultiRegionJson::number),
                "depot" to depots.singleOrNull()?.toJson(),
                "depots" to if (depots.size > 1) array(depots) else null,
                "dispatchPattern" to dispatchPattern.takeIf { it != DispatchPattern.Even }?.toJson(),
                "endLastDispatch" to endLastDispatch?.let(::time),
                "opensPair" to flag(opensPair),
                "runs" to if (hasRuns) MultiRegionJson.array(runs) else null,
                "runDays" to if (hasRuns && runDays.any { it != null }) {
                    JsonValue.Array(runDays.map { if (it == null) JsonValue.Null else MultiRegionJson.number(it) })
                } else {
                    null
                },
                "runHours" to if (hasRuns) runHours?.toJson() else null,
                "outboundMelody" to outboundMelody?.toJson(),
                "inboundMelody" to inboundMelody?.toJson(),
            )
        }

        // endregion

        companion object {
            /** Two stops or more, none twice in a row (`isStopList(_:)`). */
            fun isStopList(stops: List<StationID>): Boolean = stops.size >= 2 && stops.zipWithNext().all { (a, b) -> a != b }

            /** Three stops or more, the last not the first (`isRingStopList(_:)`). */
            fun isRingStopList(stops: List<StationID>): Boolean = stops.size >= 3 && isStopList(stops) && stops.first() != stops.last()

            /** [count] or one less, for as many trains each way (`paired(_:)`). */
            fun paired(count: Int): Int = count - count % 2

            /** The trains and headway of a service there and back (`service(_:_:at:roundTrip:capacity:)`). */
            fun service(
                counts: TrainsInService,
                targets: TargetHeadways,
                at: ServiceLevel,
                roundTrip: Long,
                capacity: ServiceCapacityProfile? = null,
            ): Service? {
                val maximum = capacity?.maximum(roundTrip, ring = false)?.toLong() ?: maxOf(1L, roundTrip / MINIMUM_HEADWAY_MINUTES)
                val target = targets[at]
                val count = minOf(if (target != null) dividedRoundingUp(roundTrip, target) else counts[at].toLong(), maximum)
                return if (count <= 0L) null else Service(count, headway(count, roundTrip, target))
            }

            /** The same on a ring, as many trains each way round (`ringService(_:_:at:lap:capacity:)`). */
            fun ringService(
                counts: TrainsInService,
                targets: TargetHeadways,
                at: ServiceLevel,
                lap: Long,
                capacity: ServiceCapacityProfile? = null,
            ): Service? {
                val maximum = capacity?.let { it.maximum(lap, ring = true) / 2L } ?: maxOf(1L, lap / MINIMUM_HEADWAY_MINUTES)
                val target = targets[at]
                val eachWay = minOf(if (target != null) dividedRoundingUp(lap, target) else counts[at] / 2L, maximum)
                return if (eachWay <= 0L) null else Service(Math.multiplyExact(2L, eachWay), headway(eachWay, lap, target))
            }

            /** The minutes between [trains] over [roundTrip], never less than [target] (`headway(of:roundTrip:target:)`). */
            fun headway(trains: Long, roundTrip: Long, target: Long?): Long {
                val shared = dividedRoundingUp(roundTrip, trains)
                return maxOf(target ?: shared, shared)
            }

            /** The trains a day at [headway] minutes apart (`load(ofHeadway:)`). */
            fun load(headway: Long): Int = Math.toIntExact(dividedRoundingUp(MINUTES_PER_DAY, headway))

            /** `dividedRoundingUp(_:by:)`. */
            fun dividedRoundingUp(value: Long, by: Long): Long = LineRunsEngine.dividedRoundingUp(value, by)

            /** `ServiceLine.init(from:)`, with every check it makes, in its order. */
            fun fromJson(json: JsonValue): ServiceLine {
                val members = MultiRegionJsonObject(json)
                val keys = members.keys
                val id = members.long("id")
                val runs = members.listed("runs", LineRunsEngine.LineRun::fromJson)
                var line = ServiceLine(
                    id = LineID(id),
                    name = members.text("name"),
                    stops = members.list("stops", StationID::fromJson),
                    routePreferences = members.listed("routePreferences", LineRoutePreference::fromJson),
                    performance = members.given("performance", TrainPerformance::fromJson) ?: TrainPerformance.STANDARD,
                    window = ServiceWindow.fromJson(members.value("window")),
                    trainsInService = TrainsInService.fromJson(members.value("trainsInService")),
                    targetHeadways = members.given("targetHeadways", TargetHeadways::fromJson) ?: TargetHeadways.NONE,
                    trains = members.listed("trains", TrainID::fromJson),
                    lastDispatch = members.given("lastDispatch", ::gameTime),
                    patterns = members.listed("patterns", LinePattern::fromJson),
                    isRing = "ring" in keys && members.bool("ring"),
                    outerLastDispatch = members.given("outerLastDispatch", ::gameTime),
                    color = members.given("color", LineColor::fromJson),
                    code = members.given("code", LineCode::fromJson),
                    runs = runs,
                    runDays = members.given("runDays") { days ->
                        MultiRegionJson.list(days) { if (it == JsonValue.Null) null else MultiRegionJson.asLong(it) }
                    } ?: List(runs.size) { null },
                    runHours = members.optional("runHours")?.let(LineRunsEngine.LineRunHours::fromJson),
                    outboundMelody = members.given("outboundMelody", AssignedDepartureMelody::fromJson),
                    inboundMelody = members.given("inboundMelody", AssignedDepartureMelody::fromJson),
                )
                if (line.runHours?.let { line.hasRuns && it.isValid } == false) {
                    corrupt("Line $id: run hours only on a line with runs, the first departure from 0 to the last, before the second midnight.")
                }
                fun flag(key: String): Boolean = members.optional(key) != null && members.bool(key)
                line = line.copy(isFreight = flag("freight"), keepsRight = flag("keepsRight"))
                if ("keepsRight" in keys && !line.keepsRight) corrupt("Line $id: \"keepsRight\" is written only as true.")
                line = line.copy(deadheadDistance = members.optional("deadheadDistance")?.let(MultiRegionJson::asLong) ?: 0L)
                if (line.deadheadDistance < 0L || "deadheadDistance" in keys && line.deadheadDistance == 0L) {
                    corrupt("Line $id's empty running is a positive distance, or not written.")
                }
                line = line.copy(dwellSeconds = members.given("dwellSeconds", MultiRegionJson::asLong))
                if (line.dwellSeconds?.let { it in DWELL_RANGE } == false) {
                    corrupt("Line $id's dwell must be ${DWELL_RANGE.first} to ${DWELL_RANGE.last} seconds.")
                }
                if ("depot" in keys) {
                    line = line.copy(depots = listOf(StationID.fromJson(members.value("depot"))))
                    if ("depots" in keys) corrupt("Line $id has both \"depot\" and \"depots\".")
                } else if ("depots" in keys) {
                    line = line.copy(depots = members.list("depots", StationID::fromJson))
                    if (line.depots.size <= 1 || line.depots.toSet().size != line.depots.size) {
                        corrupt("Line $id's \"depots\" are two or more, none twice.")
                    }
                }
                if (!isStopList(line.stops)) corrupt("Line $id needs two stops or more, none twice in a row.")
                line = line.copy(
                    dispatchPattern = members.optional("dispatchPattern")?.let(DispatchPattern::fromJson) ?: DispatchPattern.Even,
                    endLastDispatch = members.optional("endLastDispatch")?.let(::gameTime),
                    opensPair = flag("opensPair"),
                )
                if (!line.dispatchPattern.isValid || "dispatchPattern" in keys && line.dispatchPattern == DispatchPattern.Even) {
                    corrupt("Line $id's dispatch pattern is not one a line can have, or is written though even.")
                }
                if (line.endLastDispatch != null && line.dispatchPattern != DispatchPattern.FromBothEnds || (line.endLastDispatch?.seconds ?: 0L) < 0L) {
                    corrupt("Line $id: only a line sending trains from both ends has a last stop's dispatch, never before second 0.")
                }
                if ("opensPair" in keys && !line.opensPair || line.opensPair && line.dispatchPattern.staggerMinutes == null) {
                    corrupt("Line $id: only a staggered line has an open pair, written as true.")
                }
                // Decision 309: saves from before a ring or a line with runs lost its pattern.
                if (line.isRing || line.hasRuns) {
                    if (line.dispatchPattern != DispatchPattern.Even) {
                        line = line.copy(dispatchPattern = DispatchPattern.Even, endLastDispatch = null, opensPair = false)
                    }
                }
                if (!ascend(line.trains)) corrupt("Line $id's trains must be listed once each, in ascending order.")
                if ((line.lastDispatch?.seconds ?: 0L) < 0L) corrupt("Line $id cannot have sent a train out before second 0.")
                if (!line.patterns.all { LinePattern.isCallList(it.calls, line.stops.size) }) {
                    corrupt("Line $id has a pattern calling at a stop it does not have.")
                }
                val read = line.routes
                if (!read.validRoutePreferences) {
                    corrupt("Route preferences must name distinct directed legs of their service and its destination station.")
                }
                if (line.isRing) {
                    if (!isRingStopList(line.stops) || line.patterns.isNotEmpty() || ServiceLevel.entries.any { line.trainsInService[it] % 2 != 0 }) {
                        corrupt("Ring $id needs three stops or more, not the same first and last, no patterns and even train counts.")
                    }
                } else if ("ring" in keys) {
                    corrupt("Only a ring has \"ring\".")
                }
                if (!line.isRing && line.outerLastDispatch != null || (line.outerLastDispatch?.seconds ?: 0L) < 0L) {
                    corrupt("Line $id: only a ring sends trains out the outer way, never before second 0.")
                }
                val runsAreWritten = if ("runs" in keys) line.hasRuns else "runDays" !in keys
                if (!runsAreWritten || !read.toRunsSnapshot().canHave(line.runs) || line.runDays.size != line.runs.size ||
                    line.runDays.any { (it ?: 0L) < 0L }
                ) {
                    corrupt(
                        "Line $id's runs must be its own, going one way round on a ring and with no way on any other line, " +
                            "on a line with no patterns that calls at no station twice, each with the day it last ran.",
                    )
                }
                return line
            }

            fun fromJson(text: String): ServiceLine = fromJson(MultiRegionJson.parse(text))
        }
    }

    // region Reading and writing

    private fun corrupt(description: String): Nothing = throw MultiRegionDecodingException(description)

    private fun number(value: Int): JsonValue = MultiRegionJson.number(value.toLong())

    private fun time(value: GameTime): JsonValue = MultiRegionJson.number(value.seconds)

    private fun gameTime(json: JsonValue): GameTime = GameTime(MultiRegionJson.asLong(json))

    private fun array(values: List<MultiRegionEncodable>): JsonValue = MultiRegionJson.array(values)

    private fun int(json: JsonValue): Int {
        val value = MultiRegionJson.asLong(json)
        if (value !in Int.MIN_VALUE..Int.MAX_VALUE) corrupt("A number is out of range.")
        return value.toInt()
    }

    /** Swift's `container.contains(key) ? try container.decode(…) : nil`: `null` written out is refused by [decode]. */
    private inline fun <T : Any> MultiRegionJsonObject.given(key: String, decode: (JsonValue) -> T): T? =
        if (key in keys) decode(value(key)) else null

    private fun <T> MultiRegionJsonObject.listed(key: String, decode: (JsonValue) -> T): List<T> =
        if (key in keys) list(key, decode) else emptyList()

    /** Listed once each, in ascending order. */
    private fun ascend(trains: List<TrainID>): Boolean = trains.zipWithNext().all { (a, b) -> a < b }

    // endregion
}
