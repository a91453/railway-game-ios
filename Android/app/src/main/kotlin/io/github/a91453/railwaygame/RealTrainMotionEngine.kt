package io.github.a91453.railwaygame

import java.text.Normalizer

/*
 * Decision 2201 (Android 1:1 port of ARCHITECTURE decisions 304, 315, 354, 532,
 * 561, 600, 876, 969, 1178 and FINLAND-TRAINS-2): ambient real-railway train
 * kinematics, line-shape haversine indexing, multi-phase acceleration / cruise /
 * coast / braking profiles (with Mini Tokyo 3D fallback), schedule / headway /
 * weekly timetable placement, station next-train service lookup, real-service
 * card text, and smooth inter-tick train clock gliding from
 * `Sources/GamePresentation/RealTrainMotion.swift`.
 *
 * All new types are nested inside [RealTrainMotionEngine]. Reuses [GeoAnchor],
 * [CatalogWorldBounds], [WorldCoordinate], [GameTime], [StationDemandEngine]
 * and [AdvisorLanguage].
 *
 * Pure non-trig kinematics (`RealRunProfile`, `RealTrainRun`, `RealTrainClock`,
 * `places`, `service`, `realServiceText`) use IEEE 754 +, -, *, /, % and sqrt
 * only, matching Swift 6.4.4 bit-for-bit. Spherical/Mercator conversions in
 * `RealLineShape` and `WorldFrame` use `StrictMath` for cross-JVM determinism.
 * GameCore remains the sole authority for a running game; change iOS first.
 */

/** Real-railway train motion, timetable placement and departure lookup (`RealTrainMotion.swift`). */
internal object RealTrainMotionEngine {
    // region Constants

    /** TRA weekly schedule system key (`RealTrainTraffic.traSchedule`, decision 532). */
    const val TRA_SCHEDULE: String = "tra"

    /** Fallback commercial speed per system in km/h (`RealTrainTraffic.speedKmh`). */
    val SPEED_KMH: Map<String, Double> = mapOf(
        "trtc" to 34.0,
        "tymc" to 45.0,
        "ntdlrt" to 25.0,
        "ntalrt" to 25.0,
        "sanying" to 34.0,
        "krtc" to 36.0,
        "tmrt" to 32.0,
        "tra" to 55.0,
    )

    /** Fallback speed when a system is absent from [SPEED_KMH]. */
    const val DEFAULT_SPEED_KMH: Double = 36.0

    /** Default headway station dwell in seconds (`RealTrainTraffic.dwellSeconds`). */
    const val DWELL_SECONDS: Int = 25

    /** Operating hours for headway-only lines: 05:00 to 24:00 (`RealTrainTraffic.headwayHours`). */
    val HEADWAY_HOURS: IntRange = (5 * 3_600) until (24 * 3_600)

    /** Real-train capsule styling relative to player trains (`RealTrainTraffic.look`). */
    val LOOK: RealTrainTraffic.Look = RealTrainTraffic.Look(
        sizeShare = 0.6,
        lengthShare = 0.8,
        opacity = 0.6,
        edgeOpacity = 0.35,
        edgeWidth = 0.75,
    )

    /** Maximum real trains drawn at once (`RealTrainTraffic.mostDrawn`). */
    const val MOST_DRAWN: Int = 200

    /** Minimum map zoom `referenceSize` to show real trains (`RealTrainTraffic.shownFromReferenceSize`). */
    const val SHOWN_FROM_REFERENCE_SIZE: Double = 0.6

    /** Maximum departures listed per direction within 15 minutes (`RealRailwayOperations.realTrainsPerWay`). */
    const val REAL_TRAINS_PER_WAY: Int = 3

    /** Unified label for TRA next trains (`RealRailwayOperations.traName`). */
    const val TRA_NAME: String = "臺鐵"

    /** Maximum real-service lines shown on a station card (`GameSession.realServiceLinesShown`). */
    const val REAL_SERVICE_LINES_SHOWN: Int = 4

    /** Lookahead window for imminent departures (`DepartureBoard.soonSeconds` = 15 min). */
    const val SOON_SECONDS: Int = 15 * 60

    /** Default glide duration in seconds (`TrainMotion.tickSeconds`). */
    const val TICK_SECONDS: Double = 0.1

    /** Minimum glide duration in seconds (`TrainMotion.durations.lowerBound`). */
    const val MIN_GLIDE_SECONDS: Double = 0.05

    /** Maximum glide duration in seconds (`TrainMotion.durations.upperBound`). */
    const val MAX_GLIDE_SECONDS: Double = 5.0

    /** Earth radius in km used by `RealLineShape.haversineKm`. */
    const val EARTH_RADIUS_KM: Double = 6_371.0

    /** Web Mercator map points per side (`RealWorldFrame.worldPoints`). */
    const val WORLD_POINTS: Double = 268_435_456.0

    /** WGS-84 equatorial Earth radius in metres (`RealWorldFrame.earthRadius`). */
    const val EARTH_RADIUS_METRES: Double = 6_378_137.0

    /** Site system key mapping (`RealRailwayOperations.siteSystems`). */
    val SITE_SYSTEMS: Map<String, String> = mapOf(
        "tra" to "tra_sched",
        "thsr" to "thsr_sched",
        "afr" to "afr_sched",
        "trtc" to "mrt",
        "tymc" to "tymc",
        "ntdlrt" to "ntdlrt",
        "ntalrt" to "ntalrt",
        "sanying" to "sanying",
        "krtc" to "krtc",
        "tmrt" to "tmrt",
        "hkmtr" to "hkmtr",
    )

    /** Canonical system search order (`RealRailwayOperations.systemOrder`). */
    val SYSTEM_ORDER: List<String> = listOf(
        "tra",
        "thsr",
        "afr",
        "trtc",
        "tymc",
        "ntdlrt",
        "ntalrt",
        "sanying",
        "krtc",
        "tmrt",
        "hkmtr",
    )

    /** Official operator fallback colours (`RealRailways.System.all` with `operatorColor != null`). */
    val SYSTEM_OPERATOR_COLORS: Map<String, RGB> = mapOf(
        "tra_sched" to RGB.fromInt(0x005792),
        "thsr_sched" to RGB.fromInt(0xDB5009),
        "afr_sched" to RGB.fromInt(0xC41229),
    )

    // endregion

    // region Swift-exact numeric helpers

    internal fun swiftMin(x: Double, y: Double): Double = if (y < x) y else x

    internal fun swiftMax(x: Double, y: Double): Double = if (y >= x) y else x

    private fun swiftRounded(value: Double): Double {
        if (!value.isFinite()) return value
        val size = Math.abs(value)
        val whole = Math.floor(size)
        return Math.copySign(if (size - whole >= 0.5) whole + 1.0 else whole, value)
    }

    private fun swiftRoundedToInt(value: Double): Int {
        val r = swiftRounded(value)
        require(r >= Int.MIN_VALUE.toDouble() && r <= Int.MAX_VALUE.toDouble()) { "$value does not fit Int" }
        return r.toInt()
    }

    // endregion

    // region Geographic, colour and operation data models

    /** WGS-84 point in degrees (`RealRailways.Coordinate`). */
    data class Coordinate(
        val latitude: Double,
        val longitude: Double,
    )

    /** 8-bit RGB colour (`RealRailways.RGB`). */
    data class RGB(
        val red: Int,
        val green: Int,
        val blue: Int,
    ) {
        companion object {
            fun fromInt(value: Int): RGB = RGB(
                red = (value ushr 16) and 0xFF,
                green = (value ushr 8) and 0xFF,
                blue = value and 0xFF,
            )

            fun fromHex(hex: String): RGB? {
                val bytes = hex.encodeToByteArray()
                if (bytes.size != 7 || bytes[0] != '#'.code.toByte()) return null
                val nibbles = IntArray(6)
                for (i in 0 until 6) {
                    val b = bytes[i + 1].toInt() and 0xFF
                    nibbles[i] = when (b) {
                        in '0'.code..'9'.code -> b - '0'.code
                        in 'a'.code..'f'.code -> b - 'a'.code + 10
                        in 'A'.code..'F'.code -> b - 'A'.code + 10
                        else -> return null
                    }
                }
                return RGB(
                    red = (nibbles[0] shl 4) or nibbles[1],
                    green = (nibbles[2] shl 4) or nibbles[3],
                    blue = (nibbles[4] shl 4) or nibbles[5],
                )
            }
        }
    }

    /** World plan rectangle in fractional world units (`WorldRegion`). */
    data class WorldRegion(
        val minX: Double,
        val minY: Double,
        val maxX: Double,
        val maxY: Double,
    ) {
        companion object {
            fun ofBounds(bounds: CatalogWorldBounds): WorldRegion =
                WorldRegion(0.0, 0.0, bounds.width.toDouble(), bounds.height.toDouble())
        }
    }

    /** World-unit point returned by [WorldFrame.worldPosition]. */
    data class WorldPoint(
        val x: Double,
        val y: Double,
    )

    /** Earth-to-world Web Mercator projection (`RealWorldFrame`). */
    data class WorldFrame(
        val anchor: GeoAnchor,
        val middleX: Double,
        val middleY: Double,
    ) {
        private val anchorLatitudeDegrees: Double get() = anchor.latitude.toDouble() / 10_000_000.0
        private val anchorLongitudeDegrees: Double get() = anchor.longitude.toDouble() / 10_000_000.0

        fun worldPositionFromMetres(east: Double, south: Double): WorldPoint {
            val u = WorldCoordinate.UNITS_PER_METRE.toDouble()
            return WorldPoint(middleX + east * u, middleY + south * u)
        }

        fun worldPosition(latitude: Double, longitude: Double): WorldPoint {
            val anchorLat = anchorLatitudeDegrees
            val pointsPerMetre = WORLD_POINTS / (2.0 * Math.PI * EARTH_RADIUS_METRES * StrictMath.cos(anchorLat * Math.PI / 180.0))
            val east = (mercatorX(longitude) - mercatorX(anchorLongitudeDegrees)) / pointsPerMetre
            val south = (mercatorY(latitude) - mercatorY(anchorLat)) / pointsPerMetre
            return worldPositionFromMetres(east = east, south = south)
        }

        fun coordinate(worldX: Double, worldY: Double): Coordinate {
            val anchorLat = anchorLatitudeDegrees
            val u = WorldCoordinate.UNITS_PER_METRE.toDouble()
            val pointsPerMetre = WORLD_POINTS / (2.0 * Math.PI * EARTH_RADIUS_METRES * StrictMath.cos(anchorLat * Math.PI / 180.0))
            val east = (worldX - middleX) / u
            val south = (worldY - middleY) / u
            val mx = mercatorX(anchorLongitudeDegrees) + east * pointsPerMetre
            val my = mercatorY(anchorLat) + south * pointsPerMetre
            val longitude = mx / WORLD_POINTS * 360.0 - 180.0
            val latitude = StrictMath.asin(StrictMath.tanh((0.5 - my / WORLD_POINTS) * 2.0 * Math.PI)) * 180.0 / Math.PI
            return Coordinate(latitude = latitude, longitude = longitude)
        }

        companion object {
            fun of(anchor: GeoAnchor, bounds: CatalogWorldBounds): WorldFrame {
                val region = WorldRegion.ofBounds(bounds)
                return WorldFrame(
                    anchor = anchor,
                    middleX = (region.minX + region.maxX) / 2.0,
                    middleY = (region.minY + region.maxY) / 2.0,
                )
            }

            private fun mercatorX(longitude: Double): Double = (longitude + 180.0) / 360.0 * WORLD_POINTS

            private fun mercatorY(latitude: Double): Double {
                val sine = StrictMath.sin(latitude * Math.PI / 180.0)
                return (0.5 - StrictMath.log((1.0 + sine) / (1.0 - sine)) / (4.0 * Math.PI)) * WORLD_POINTS
            }
        }
    }

    /** Game service day (`RealServiceDay`): weekday 0..6 (Sunday..Saturday) and holiday flag. */
    class RealServiceDay(
        weekday: Int,
        val isHoliday: Boolean = false,
    ) {
        val weekday: Int = ((weekday % 7) + 7) % 7

        override fun equals(other: Any?): Boolean =
            other is RealServiceDay && weekday == other.weekday && isHoliday == other.isHoliday

        override fun hashCode(): Int = 31 * weekday + if (isHoliday) 1 else 0

        override fun toString(): String = "RealServiceDay(weekday=$weekday, isHoliday=$isHoliday)"

        companion object {
            fun ofDay(day: Long, isHoliday: Boolean): RealServiceDay =
                RealServiceDay(weekday = StationDemandEngine.weekday(day), isHoliday = isHoliday)
        }
    }

    /** Station along an operating railway line (`RealOperationStation`). */
    data class OperationStation(
        val name: String,
        val latitude: Double,
        val longitude: Double,
        val distanceKm: Double? = null,
        val dwellSec: Int? = null,
    )

    /** Operating line specification (`RealOperationLine`). */
    data class OperationLine(
        val id: String,
        val name: String,
        val color: String? = null,
        val peakHeadwaySec: Int? = null,
        val offpeakHeadwaySec: Int? = null,
        val isHeadwayEstimated: Boolean = false,
        val stations: List<OperationStation> = emptyList(),
        val dwellSec: List<Int>? = null,
        val segmentRunSec: List<Int?>? = null,
        val isLoop: Boolean = false,
        val shape: List<Coordinate> = emptyList(),
        /** How far along the shape its trains turn back in a dead end (`turnsBackAt`, decision 2463). */
        val turnsBackAt: List<Double> = emptyList(),
    ) {
        /** `RealOperationLine.runSeconds(from:to:)`. */
        fun runSeconds(from: Int, to: Int): Int? {
            val segs = segmentRunSec ?: return null
            val n = stations.size
            if (n <= 0 || from !in stations.indices || to !in stations.indices) return null
            val forward: Boolean
            val steps: Int
            if (isLoop) {
                val f = (to - from + n) % n
                val r = (from - to + n) % n
                forward = f <= r
                steps = if (forward) f else r
            } else {
                forward = to > from
                steps = Math.abs(to - from)
            }
            var total = 0
            var current = from
            repeat(steps) {
                val segment = if (forward) current else (current - 1 + n) % n
                if (segment !in segs.indices) return null
                val run = segs[segment] ?: return null
                if (run <= 0) return null
                total += run
                current = if (forward) (current + 1) % n else (current - 1 + n) % n
            }
            return total
        }
    }

    /** Operating system container (`RealOperationSystem`). */
    data class OperationSystem(
        val id: String,
        val name: String,
        val lines: List<OperationLine>,
    )

    /** Metro/light-rail timetable trip (`RealTimetableTrip`). */
    data class TimetableTrip(
        val calls: List<Call>,
        val kind: Char? = null,
        val name: String? = null,
    ) {
        data class Call(
            val stationIndex: Int,
            val second: Int,
        )
    }

    /** Line timetable sets (`RealLineTimetable`). */
    data class LineTimetable(
        val days: List<String>,
        val holiday: String? = null,
        val sets: Map<String, List<TimetableTrip>>,
        val dates: Map<String, String> = emptyMap(),
        val isEstimated: Boolean = false,
    ) {
        /** `RealLineTimetable.setName(for:)`. */
        fun setName(day: RealServiceDay): String? {
            if (day.isHoliday) {
                val name = holiday ?: days.firstOrNull()
                if (name != null) return name
            }
            return if (day.weekday in days.indices) days[day.weekday] else null
        }
    }

    /** System timetable (`RealSystemTimetable`). */
    data class SystemTimetable(
        val system: String,
        val lines: Map<String, LineTimetable>,
    )

    /** Scheduled system's daily timetable (`RealDailySchedule`, e.g. THSR). */
    data class DailySchedule(
        val system: String,
        val trains: List<Train>,
    ) {
        data class Stop(
            val name: String,
            val coordinate: Coordinate,
            val arrivalSecond: Int,
            val departureSecond: Int,
            val stops: Boolean = true,
        )

        data class Train(
            val number: String,
            val stops: List<Stop>,
            val model: String? = null,
        )
    }

    /** Weekly timetable (`RealWeekTimetable`, decision 532: TRA). */
    data class WeekTimetable(
        val days: List<String>,
        val holiday: String? = null,
        val trains: List<Train>,
    ) {
        data class Stop(
            val name: String,
            val arrival: Int,
            val departure: Int,
            val stops: Boolean,
        )

        data class Train(
            val number: String,
            val kind: String,
            val model: String,
            val dayBits: Int,
            val stops: List<Stop>,
        ) {
            fun runs(day: RealServiceDay): Boolean = (dayBits and (1 shl bit(day))) != 0
        }

        companion object {
            fun bit(day: RealServiceDay): Int = if (day.isHoliday) 7 else day.weekday
        }
    }

    /** Complete operational railway dataset (`RealRailwayOperations`). */
    data class RailwayOperations(
        val systems: Map<String, OperationSystem>,
        val timetables: Map<String, SystemTimetable> = emptyMap(),
        val schedules: Map<String, DailySchedule> = emptyMap(),
        val weekSchedules: Map<String, WeekTimetable> = emptyMap(),
    ) {
        val orderedSystems: List<OperationSystem>
            get() {
                val known = SYSTEM_ORDER.mapNotNull { systems[it] }
                val others = systems.keys.filter { it !in SYSTEM_ORDER }.sorted().mapNotNull { systems[it] }
                return known + others
            }

        fun lines(inSystem: String): List<OperationLine> = systems[inSystem]?.lines.orEmpty()

        /** The forest railway's lines as its trains run them (decision 2463). */
        private val forestLines: List<OperationLine> by lazy(LazyThreadSafetyMode.PUBLICATION) {
            RealForestRailwayEngine.runningLines(lines(RealForestRailwayEngine.SYSTEM))
        }

        /** `RealRailwayOperations.runningLines(inSystem:)`. */
        fun runningLines(inSystem: String): List<OperationLine> =
            if (inSystem == RealForestRailwayEngine.SYSTEM) forestLines else lines(inSystem)

        /** `RealRailwayOperations.dayTrains(of:inSystem:)`. */
        fun dayTrains(line: OperationLine, inSystem: String): List<DailySchedule.Train>? {
            val isForest = inSystem == RealForestRailwayEngine.SYSTEM
            if (lines(inSystem).size != 1 && !isForest) return null
            val day = schedule(inSystem) ?: return null
            return if (isForest) RealForestRailwayEngine.trains(line, forestLines, day.trains) else day.trains
        }

        fun timetable(forSystem: String): SystemTimetable? = timetables[forSystem]

        fun schedule(forSystem: String): DailySchedule? = schedules[forSystem]

        fun weekSchedule(forSystem: String): WeekTimetable? = weekSchedules[forSystem]

        /** `RealRailwayOperations.service(atStationNamed:siteSystem:after:on:dayBefore:)`. */
        fun service(
            atStationNamed: String,
            siteSystem: String,
            after: Int,
            on: RealServiceDay,
            dayBefore: RealServiceDay,
        ): List<RealStationService> {
            val key = stationKey(atStationNamed)
            val found = mutableListOf<RealStationService>()

            fun addNext(times: Map<String, Set<Int>>, system: String, line: String, lineName: String) {
                val soon = after + SOON_SECONDS
                val trains = mutableListOf<RealNextTrain>()
                for ((destination, all) in times) {
                    val sorted = all.sorted()
                    val listed = sorted.takeWhile { it <= soon }.take(REAL_TRAINS_PER_WAY)
                    val picked = if (listed.isEmpty()) sorted.take(1) else listed
                    for (t in picked) {
                        trains += RealNextTrain(
                            system = system,
                            line = line,
                            lineName = lineName,
                            destination = destination,
                            second = t,
                        )
                    }
                }
                trains.sortWith(compareBy<RealNextTrain>({ it.second }, { it.destination }))
                if (trains.isNotEmpty()) found += RealStationService.Next(trains)
            }

            for (system in orderedSystems) {
                if (SITE_SYSTEMS[system.id] != siteSystem) continue
                if (system.id == "tra") {
                    val week = weekSchedule(TRA_SCHEDULE)
                    if (week != null) {
                        val line = system.lines.firstOrNull { l -> l.stations.any { stationKey(it.name) == key } }
                            ?: continue
                        val names = system.lines.flatMap { it.stations }.map { it.name }
                            .filter { stationKey(it) == key }.toSet()
                        val times = LinkedHashMap<String, MutableSet<Int>>()
                        for (train in week.trains) {
                            val last = train.stops.lastOrNull() ?: continue
                            if (last.name in names) continue
                            val todayRuns = train.runs(on)
                            val yesterdayRuns = train.runs(dayBefore)
                            if (!todayRuns && !yesterdayRuns) continue
                            for (i in 0 until train.stops.size - 1) {
                                val stop = train.stops[i]
                                if (!stop.stops || stop.name !in names) continue
                                if (todayRuns && stop.departure >= after) {
                                    times.getOrPut(last.name) { LinkedHashSet() }.add(stop.departure)
                                }
                                if (yesterdayRuns && stop.departure - 86_400 >= after) {
                                    times.getOrPut(last.name) { LinkedHashSet() }.add(stop.departure - 86_400)
                                }
                            }
                        }
                        addNext(times, system = system.id, line = line.id, lineName = TRA_NAME)
                        continue
                    }
                }
                for (line in runningLines(system.id)) {
                    val index = line.stations.indexOfFirst { stationKey(it.name) == key }
                    if (index < 0) continue
                    val lineName = shortName(line.name)
                    val times = LinkedHashMap<String, MutableSet<Int>>()
                    fun consider(destination: String, time: Int) {
                        if (time < after || destination == line.stations[index].name) return
                        times.getOrPut(destination) { LinkedHashSet() }.add(time)
                    }
                    val lineTimetable = timetable(system.id)?.lines?.get(line.id)
                    val daily = if (lineTimetable == null) dayTrains(line, system.id) else null
                    if (lineTimetable != null) {
                        for ((setName, offset) in listOf(lineTimetable.setName(on) to 0, lineTimetable.setName(dayBefore) to -86_400)) {
                            val trips = if (setName != null) lineTimetable.sets[setName] else null
                            if (trips == null) continue
                            for (trip in trips) {
                                val last = trip.calls.lastOrNull() ?: continue
                                if (last.stationIndex !in line.stations.indices) continue
                                for (i in 0 until trip.calls.size - 1) {
                                    val call = trip.calls[i]
                                    if (call.stationIndex == index) {
                                        consider(line.stations[last.stationIndex].name, call.second + offset)
                                    }
                                }
                            }
                        }
                    } else if (daily != null) {
                        val station = line.stations[index].name
                        for (train in daily) {
                            val last = train.stops.lastOrNull() ?: continue
                            for (i in 0 until train.stops.size - 1) {
                                val stop = train.stops[i]
                                if (stop.stops && stop.name == station) {
                                    consider(last.name, stop.departureSecond)
                                    consider(last.name, stop.departureSecond - 86_400)
                                }
                            }
                        }
                    } else if (after in HEADWAY_HOURS) {
                        val headway = if (isPeakSecond(after)) {
                            line.peakHeadwaySec ?: line.offpeakHeadwaySec
                        } else {
                            line.offpeakHeadwaySec ?: line.peakHeadwaySec
                        }
                        if (headway != null && headway > 0) {
                            found += RealStationService.Headway(
                                system = system.id,
                                line = line.id,
                                lineName = lineName,
                                seconds = headway,
                            )
                            continue
                        }
                    }
                    addNext(times, system = system.id, line = line.id, lineName = lineName)
                }
            }
            return found
        }
    }

    // endregion

    // region Shapes, performance and run profiles

    /** Polyline shape indexed by cumulative haversine kilometres (`RealLineShape`). */
    @ConsistentCopyVisibility
    data class RealLineShape internal constructor(
        val points: List<Coordinate>,
        val cumulativeKm: List<Double>,
    ) {
        val lengthKm: Double get() = cumulativeKm[cumulativeKm.size - 1]

        fun coordinate(atKm: Double): Coordinate {
            val n = points.size
            if (atKm <= 0.0) return points[0]
            if (atKm >= cumulativeKm[n - 1]) return points[n - 1]
            var lo = 0
            var hi = n - 1
            while (lo + 1 < hi) {
                val mid = (lo + hi) / 2
                if (cumulativeKm[mid] <= atKm) lo = mid else hi = mid
            }
            val span = cumulativeKm[hi] - cumulativeKm[lo]
            val f = if (span > 0.0) (atKm - cumulativeKm[lo]) / span else 0.0
            return Coordinate(
                latitude = points[lo].latitude + (points[hi].latitude - points[lo].latitude) * f,
                longitude = points[lo].longitude + (points[hi].longitude - points[lo].longitude) * f,
            )
        }

        companion object {
            fun of(points: List<Coordinate>): RealLineShape? {
                if (points.size < 2) return null
                val cumulative = ArrayList<Double>(points.size)
                cumulative.add(0.0)
                for (i in 1 until points.size) {
                    cumulative.add(cumulative[i - 1] + haversineKm(points[i - 1], points[i]))
                }
                return RealLineShape(points = points, cumulativeKm = cumulative)
            }

            fun haversineKm(a: Coordinate, b: Coordinate): Double {
                val toRadians = Math.PI / 180.0
                val dLat = (b.latitude - a.latitude) * toRadians
                val dLon = (b.longitude - a.longitude) * toRadians
                val sLat = StrictMath.sin(dLat / 2.0)
                val sLon = StrictMath.sin(dLon / 2.0)
                val x = sLat * sLat +
                    StrictMath.cos(a.latitude * toRadians) * StrictMath.cos(b.latitude * toRadians) * (sLon * sLon)
                return 2.0 * EARTH_RADIUS_KM * StrictMath.asin(swiftMin(1.0, Math.sqrt(x)))
            }
        }
    }

    /** Real train kinematic performance (`RealTrainPerformance`). */
    data class RealTrainPerformance(
        val acceleration: Double,
        val braking: Double,
        val topSpeed: Double,
        val coast: Coast? = null,
        val spare: Spare? = null,
    ) {
        data class Coast(val slowing: Double, val brakeAt: Double)
        data class Spare(val acceleration: Double, val braking: Double)

        companion object {
            val METRO: RealTrainPerformance = RealTrainPerformance(
                acceleration = 3.6,
                braking = 4.3,
                topSpeed = 80.0,
                coast = null,
                spare = null,
            )
            val HIGH_SPEED: RealTrainPerformance = RealTrainPerformance(
                acceleration = 1.4,
                braking = 1.5,
                topSpeed = 300.0,
                coast = Coast(slowing = 0.45, brakeAt = 0.45),
                spare = Spare(acceleration = 2.0, braking = 2.7),
            )
            val LOCAL: RealTrainPerformance = RealTrainPerformance(
                acceleration = 2.5,
                braking = 3.0,
                topSpeed = 120.0,
                coast = null,
                spare = null,
            )

            /** The forest railway's (decision 2463). */
            val FOREST: RealTrainPerformance = RealTrainPerformance(
                acceleration = 0.7,
                braking = 1.1,
                topSpeed = 45.0,
                coast = null,
                spare = null,
            )

            fun of(system: String): RealTrainPerformance = when (system) {
                "thsr" -> HIGH_SPEED
                "tra" -> LOCAL
                RealForestRailwayEngine.SYSTEM -> FOREST
                else -> METRO
            }
        }
    }

    /** Four-phase speed profile between two stops (`RealRunProfile`). */
    data class RealRunProfile(
        val duration: Double,
        val length: Double,
        val acceleration: Double,
        val braking: Double,
        val coasting: Double,
        val cruise: Double,
        val brakeFrom: Double,
        val accelerating: Double,
        val running: Double,
        val coastSeconds: Double,
    ) {
        /** Fraction along the segment after [t] seconds (`RealRunProfile.progress(after:)`). */
        fun progress(after: Double): Double {
            if (after <= 0.0) return 0.0
            if (after >= duration) return 1.0
            val distanceAccelerating = cruise * cruise / (2.0 * acceleration)
            val distanceRunning = cruise * running
            val distanceCoasting = if (coasting > 0.0) (cruise * cruise - brakeFrom * brakeFrom) / (2.0 * coasting) else 0.0
            val d: Double = when {
                after < accelerating -> 0.5 * acceleration * after * after
                after < accelerating + running -> distanceAccelerating + cruise * (after - accelerating)
                after < accelerating + running + coastSeconds -> {
                    val tk = after - accelerating - running
                    distanceAccelerating + distanceRunning + cruise * tk - 0.5 * coasting * tk * tk
                }
                else -> {
                    val td = after - accelerating - running - coastSeconds
                    distanceAccelerating + distanceRunning + distanceCoasting + brakeFrom * td - 0.5 * braking * td * td
                }
            }
            return swiftMin(1.0, swiftMax(0.0, d / length))
        }

        companion object {
            fun site(
                km: Double,
                seconds: Double,
                acceleration: Double,
                braking: Double,
                topSpeed: Double,
                coast: RealTrainPerformance.Coast?,
            ): RealRunProfile? {
                val length = km * 1_000.0
                val a = acceleration / 3.6
                val b = braking / 3.6
                val vmax = topSpeed / 3.6
                if (!(length > 0.0) || !(seconds > 0.0) || !(a > 0.0) || !(b > 0.0)) return null
                val cc = coast?.let { if (it.slowing > 0.0) it.slowing / 3.6 else 0.0 } ?: 0.0
                val brakeAt = coast?.brakeAt ?: 1.0
                val rho0 = if (cc > 0.0 && cc < b && brakeAt >= 0.0 && brakeAt < 1.0) brakeAt else 1.0

                fun solve(rho: Double): RealRunProfile? {
                    val glide = rho < 1.0
                    val dCoeff = 1.0 / (2.0 * a) +
                        (if (glide) (1.0 - rho) * (1.0 - rho) / (2.0 * cc) else 0.0) +
                        rho * (2.0 - rho) / (2.0 * b)
                    val disc = seconds * seconds - 4.0 * dCoeff * length
                    if (!(disc >= 0.0)) return null
                    val vc = (seconds - Math.sqrt(disc)) / (2.0 * dCoeff)
                    if (!(vc > 0.0)) return null
                    val vb = rho * vc
                    val tAcc = vc / a
                    val tCoast = if (glide) (vc - vb) / cc else 0.0
                    val tDec = vb / b
                    val tCru = seconds - tAcc - tCoast - tDec
                    if (!(tCru >= 0.0)) return null
                    return RealRunProfile(
                        duration = seconds,
                        length = length,
                        acceleration = a,
                        braking = b,
                        coasting = cc,
                        cruise = vc,
                        brakeFrom = vb,
                        accelerating = tAcc,
                        running = tCru,
                        coastSeconds = tCoast,
                    )
                }

                var profile = solve(1.0) ?: return null
                if (!(profile.cruise <= vmax)) return null
                if (rho0 < 1.0) {
                    val deep = solve(rho0)
                    if (deep != null && deep.cruise <= vmax) {
                        profile = deep
                    } else {
                        var lo = rho0
                        var hi = 1.0
                        repeat(14) {
                            val mid = (lo + hi) / 2.0
                            val candidate = solve(mid)
                            if (candidate != null && candidate.cruise <= vmax) {
                                hi = mid
                                profile = candidate
                            } else {
                                lo = mid
                            }
                        }
                    }
                }
                return profile
            }

            /** Mini Tokyo 3D symmetric fallback (`RealRunProfile.fallback`). */
            fun fallback(
                km: Double,
                seconds: Double,
                acceleration: Double,
                topSpeed: Double,
            ): RealRunProfile? {
                val length = km * 1_000.0
                var a = acceleration / 3.6
                if (!(length > 0.0) || !(seconds > 0.0) || !(a > 0.0)) return null
                val reach = (topSpeed / 3.6) * (topSpeed / 3.6) / (2.0 * a)
                val v: Double
                if (length <= reach * 2.0 || length >= a * seconds * seconds / 4.0) {
                    v = 2.0 * length / seconds
                    a = 2.0 * v / seconds
                } else {
                    v = a * seconds / 2.0 - Math.sqrt(a * (a * seconds * seconds / 4.0 - length))
                }
                val t = v / a
                return RealRunProfile(
                    duration = seconds,
                    length = length,
                    acceleration = a,
                    braking = a,
                    coasting = 0.0,
                    cruise = v,
                    brakeFrom = v,
                    accelerating = t,
                    running = swiftMax(0.0, seconds - 2.0 * t),
                    coastSeconds = 0.0,
                )
            }

            fun make(km: Double, seconds: Double, performance: RealTrainPerformance): RealRunProfile? =
                site(km, seconds, performance.acceleration, performance.braking, performance.topSpeed, performance.coast)
                    ?: performance.spare?.let {
                        site(km, seconds, performance.acceleration, it.braking, performance.topSpeed, performance.coast)
                    }
                    ?: performance.spare?.let {
                        site(km, seconds, it.acceleration, it.braking, performance.topSpeed, performance.coast)
                    }
                    ?: fallback(km, seconds, performance.acceleration, performance.topSpeed)
        }
    }

    // endregion

    // region Train runs and traffic

    /** Location along a line shape (`(km, towardKm)`). */
    data class Place(
        val km: Double,
        val towardKm: Double,
    )

    /** Keyed train placement on a line (`(key, km, towardKm)`). */
    data class TrainPlace(
        val key: String,
        val km: Double,
        val towardKm: Double,
    )

    /** One real train's stop-to-stop run (`RealTrainRun`). */
    @ConsistentCopyVisibility
    data class RealTrainRun internal constructor(
        val stops: List<Stop>,
        val performance: RealTrainPerformance? = null,
        /** Whether another train stands in its place from the very second it ends (decision 2463). */
        val yieldsAtEnd: Boolean = false,
    ) {
        data class Stop(
            val km: Double,
            val arrival: Int,
            val departure: Int,
        )

        val start: Int get() = stops[0].arrival
        val end: Int get() = stops[stops.size - 1].departure

        fun place(atSecond: Double, ringKm: Double? = null): Place? {
            if (!(atSecond >= start.toDouble()) || !(atSecond <= end.toDouble()) || (yieldsAtEnd && atSecond == end.toDouble())) return null
            var lo = 0
            var hi = stops.size - 1
            while (lo < hi) {
                val mid = (lo + hi + 1) / 2
                if (stops[mid].arrival.toDouble() <= atSecond) lo = mid else hi = mid - 1
            }
            val stop = stops[lo]
            if (lo + 1 >= stops.size) {
                val before = stops[lo - 1].km
                return Place(km = stop.km, towardKm = stop.km + way(before, stop.km, ringKm))
            }
            val next = stops[lo + 1]
            if (atSecond <= stop.departure.toDouble()) return Place(km = stop.km, towardKm = next.km)
            val span = (next.arrival - stop.departure).toDouble()
            val elapsed = atSecond - stop.departure.toDouble()
            val w = way(stop.km, next.km, ringKm)
            var f = if (span > 0.0) swiftMin(1.0, elapsed / span) else 1.0
            if (f > 0.0 && f < 1.0 && performance != null) {
                val profile = RealRunProfile.make(Math.abs(w), span, performance)
                if (profile != null) f = profile.progress(elapsed)
            }
            var km = stop.km + w * f
            if (ringKm != null && ringKm > 0.0) {
                km = ((km % ringKm) + ringKm) % ringKm
            }
            return Place(km = km, towardKm = next.km)
        }

        companion object {
            fun of(stops: List<Stop>, performance: RealTrainPerformance? = null, yieldsAtEnd: Boolean = false): RealTrainRun? =
                if (stops.size >= 2) RealTrainRun(stops = stops, performance = performance, yieldsAtEnd = yieldsAtEnd) else null

            fun way(from: Double, to: Double, ringKm: Double?): Double {
                if (ringKm == null || !(ringKm > 0.0)) return to - from
                val forward = (((to - from) % ringKm) + ringKm) % ringKm
                val backward = (((from - to) % ringKm) + ringKm) % ringKm
                return if (forward <= backward) forward else -backward
            }

            fun fromTrip(trip: TimetableTrip, line: OperationLine, stationKm: List<Double>): RealTrainRun? {
                val stops = ArrayList<Stop>(trip.calls.size)
                for ((index, call) in trip.calls.withIndex()) {
                    if (call.stationIndex !in stationKm.indices) return null
                    if (index == 0) {
                        stops.add(Stop(km = stationKm[call.stationIndex], arrival = call.second, departure = call.second))
                        continue
                    }
                    val previous = trip.calls[index - 1]
                    val span = call.second - previous.second
                    val run = line.runSeconds(previous.stationIndex, call.stationIndex)
                    val moving = if (run != null && run < span) run else span
                    stops.add(
                        Stop(
                            km = stationKm[call.stationIndex],
                            arrival = previous.second + maxOf(0, moving),
                            departure = call.second,
                        ),
                    )
                }
                return of(stops = stops, performance = RealTrainPerformance.METRO)
            }
        }
    }

    /** Train capsule rendered on the map (`RealTrainDot`). */
    data class RealTrainDot(
        val id: String,
        val x: Double,
        val y: Double,
        val headingX: Double,
        val headingY: Double,
        val color: RGB,
    )

    /** Map-wide real train traffic evaluator (`RealTrainTraffic`). */
    class RealTrainTraffic internal constructor(
        val lines: List<Line>,
    ) {
        data class Look(
            val sizeShare: Double,
            val lengthShare: Double,
            val opacity: Double,
            val edgeOpacity: Double,
            val edgeWidth: Double,
        )

        data class Line(
            val system: String,
            val line: OperationLine,
            val color: RGB,
            val shape: RealLineShape,
            val stationKm: List<Double>,
            val ringKm: Double?,
            internal val schedule: Schedule,
        )

        internal class Runs private constructor(
            val runs: List<RealTrainRun>,
            val longest: Int,
            val keys: List<String>?,
            val numbers: List<String>?,
        ) {
            fun name(ofKey: String): String? {
                val nums = numbers ?: return null
                val index = keys?.indexOf(ofKey)?.takeIf { it >= 0 } ?: ofKey.toIntOrNull() ?: return null
                return if (index in nums.indices) nums[index] else null
            }

            fun key(index: Int): String = keys?.get(index) ?: index.toString()

            fun running(atSecond: Double): List<Int> {
                var lo = 0
                var hi = runs.size
                while (lo < hi) {
                    val mid = (lo + hi) / 2
                    if (runs[mid].start.toDouble() <= atSecond) lo = mid + 1 else hi = mid
                }
                val found = mutableListOf<Int>()
                var index = lo - 1
                while (index >= 0 && runs[index].start.toDouble() >= atSecond - longest.toDouble()) {
                    if (runs[index].end.toDouble() >= atSecond) found.add(index)
                    index -= 1
                }
                return found
            }

            companion object {
                fun unkeyed(runs: List<RealTrainRun>): Runs {
                    val sorted = runs.sortedBy { it.start }
                    val longest = runs.maxOfOrNull { it.end - it.start } ?: 0
                    return Runs(runs = sorted, longest = longest, keys = null, numbers = null)
                }

                fun numbered(runs: List<RealTrainRun>, numbers: List<String>): Runs {
                    val order = runs.indices.sortedBy { runs[it].start }
                    val longest = runs.maxOfOrNull { it.end - it.start } ?: 0
                    return Runs(
                        runs = order.map { runs[it] },
                        longest = longest,
                        keys = null,
                        numbers = order.map { numbers[it] },
                    )
                }

                fun keyed(items: List<Pair<String, RealTrainRun>>): Runs {
                    val sorted = items.sortedWith(compareBy({ it.second.start }, { it.first }))
                    val longest = sorted.maxOfOrNull { it.second.end - it.second.start } ?: 0
                    return Runs(
                        runs = sorted.map { it.second },
                        longest = longest,
                        keys = sorted.map { it.first },
                        numbers = null,
                    )
                }

                fun keyedNamed(items: List<Triple<String, RealTrainRun, String?>>): Runs {
                    val sorted = items.sortedWith(compareBy({ it.second.start }, { it.first }))
                    val longest = sorted.maxOfOrNull { it.second.end - it.second.start } ?: 0
                    val names = sorted.mapNotNull { it.third }
                    return Runs(
                        runs = sorted.map { it.second },
                        longest = longest,
                        keys = sorted.map { it.first },
                        numbers = if (names.size == sorted.size) names else null,
                    )
                }
            }
        }

        internal sealed interface Schedule {
            data class Sets(val timetable: LineTimetable, val sets: Map<String, Runs>) : Schedule
            data class Daily(val runs: Runs) : Schedule
            data class Headway(val round: RealTrainRun, val period: Int) : Schedule
            data class Week(val days: List<Runs>) : Schedule
        }

        fun trainName(line: Line, placeKey: String): String? {
            val sets = (line.schedule as? Schedule.Sets)?.sets ?: return null
            val own = if (placeKey.startsWith("-")) placeKey.substring(1) else placeKey
            val hash = own.lastIndexOf('#')
            if (hash < 0) return null
            val runs = sets[own.substring(0, hash)] ?: return null
            return runs.name(own.substring(hash + 1))
        }

        fun places(
            line: Line,
            atSecond: Double,
            day: RealServiceDay,
            dayBefore: RealServiceDay,
        ): List<TrainPlace> {
            val found = mutableListOf<TrainPlace>()
            fun add(runs: Runs, time: Double, prefix: String) {
                for (index in runs.running(time)) {
                    val place = runs.runs[index].place(time, line.ringKm)
                    if (place != null) {
                        found += TrainPlace(key = "$prefix${runs.key(index)}", km = place.km, towardKm = place.towardKm)
                    }
                }
            }
            when (val schedule = line.schedule) {
                is Schedule.Sets -> {
                    schedule.timetable.setName(day)?.let { name ->
                        schedule.sets[name]?.let { add(it, atSecond, "$name#") }
                    }
                    schedule.timetable.setName(dayBefore)?.let { name ->
                        schedule.sets[name]?.let { add(it, atSecond + 86_400.0, "-$name#") }
                    }
                }
                is Schedule.Daily -> {
                    add(schedule.runs, atSecond, "")
                    add(schedule.runs, atSecond + 86_400.0, "-")
                }
                is Schedule.Week -> {
                    add(schedule.days[WeekTimetable.bit(day)], atSecond, "")
                    add(schedule.days[WeekTimetable.bit(dayBefore)], atSecond + 86_400.0, "-")
                }
                is Schedule.Headway -> {
                    val secInt = atSecond.toInt()
                    val headway = if (isPeakSecond(secInt)) {
                        line.line.peakHeadwaySec ?: line.line.offpeakHeadwaySec
                    } else {
                        line.line.offpeakHeadwaySec ?: line.line.peakHeadwaySec
                    }
                    if (secInt in HEADWAY_HOURS && schedule.period > 0 && headway != null && headway > 0) {
                        val count = maxOf(1, swiftRoundedToInt(schedule.period.toDouble() / headway.toDouble()))
                        val periodDouble = schedule.period.toDouble()
                        for (k in 0 until count) {
                            val time = (atSecond + k.toDouble() * periodDouble / count.toDouble()) % periodDouble
                            val place = schedule.round.place(time, line.ringKm)
                            if (place != null) {
                                found += TrainPlace(key = "h$k", km = place.km, towardKm = place.towardKm)
                            }
                        }
                    }
                }
            }
            return found
        }

        fun trains(
            atSecond: Double,
            day: RealServiceDay,
            dayBefore: RealServiceDay,
            frame: WorldFrame,
            visible: WorldRegion,
        ): List<RealTrainDot> {
            val dots = mutableListOf<RealTrainDot>()
            for (line in lines) {
                for (place in places(line, atSecond, day, dayBefore)) {
                    val here = line.shape.coordinate(place.km)
                    val point = frame.worldPosition(here.latitude, here.longitude)
                    if (point.x < visible.minX || point.x > visible.maxX || point.y < visible.minY || point.y > visible.maxY) {
                        continue
                    }
                    val step = RealTrainRun.way(place.km, place.towardKm, line.ringKm)
                    val delta = if (step >= 0.0) 0.05 else -0.05
                    var aheadKm = place.km + delta
                    val ring = line.ringKm
                    if (ring != null) {
                        aheadKm = (aheadKm + ring) % ring
                    }
                    val ahead = line.shape.coordinate(aheadKm)
                    val aheadPoint = frame.worldPosition(ahead.latitude, ahead.longitude)
                    var dx = aheadPoint.x - point.x
                    var dy = aheadPoint.y - point.y
                    if ((aheadKm <= 0.0 || aheadKm >= line.shape.lengthKm) && ring == null) {
                        val behind = line.shape.coordinate(place.km - delta)
                        val behindPoint = frame.worldPosition(behind.latitude, behind.longitude)
                        dx = point.x - behindPoint.x
                        dy = point.y - behindPoint.y
                    }
                    val length = Math.sqrt(dx * dx + dy * dy)
                    dots += RealTrainDot(
                        id = "${line.system}|${line.line.id}|${place.key}",
                        x = point.x,
                        y = point.y,
                        headingX = if (length > 0.0) dx / length else 1.0,
                        headingY = if (length > 0.0) dy / length else 0.0,
                        color = line.color,
                    )
                }
            }
            return dots
        }

        companion object {
            fun create(
                operations: RailwayOperations,
                frame: WorldFrame,
                bounds: CatalogWorldBounds,
                bought: Set<String> = emptySet(),
                marginMetres: Double = 2_000.0,
            ): RealTrainTraffic {
                val u = WorldCoordinate.UNITS_PER_METRE.toDouble()
                val region = WorldRegion.ofBounds(bounds)
                val c0World = frame.worldPositionFromMetres(
                    east = (region.minX - frame.middleX) / u - marginMetres,
                    south = (region.minY - frame.middleY) / u - marginMetres,
                )
                val c1World = frame.worldPositionFromMetres(
                    east = (region.maxX - frame.middleX) / u + marginMetres,
                    south = (region.maxY - frame.middleY) / u + marginMetres,
                )
                val c0 = frame.coordinate(c0World.x, c0World.y)
                val c1 = frame.coordinate(c1World.x, c1World.y)
                val minLat = swiftMin(c0.latitude, c1.latitude)
                val maxLat = swiftMax(c0.latitude, c1.latitude)
                val minLon = swiftMin(c0.longitude, c1.longitude)
                val maxLon = swiftMax(c0.longitude, c1.longitude)
                return create(operations, bought) { coord ->
                    coord.latitude >= minLat && coord.latitude <= maxLat &&
                        coord.longitude >= minLon && coord.longitude <= maxLon
                }
            }

            fun create(
                operations: RailwayOperations,
                bought: Set<String> = emptySet(),
                isNear: (Coordinate) -> Boolean,
            ): RealTrainTraffic = create(
                operations = operations,
                bought = bought,
                mayBeNear = { _, _ -> true },
                made = { line, sys -> buildLine(line, sys, operations) },
                isNear = isNear,
            )

            internal fun create(
                operations: RailwayOperations,
                bought: Set<String>,
                mayBeNear: (OperationLine, String) -> Boolean,
                made: (OperationLine, String) -> Line?,
                isNear: (Coordinate) -> Boolean,
                crossesNear: ((Coordinate, Coordinate) -> Boolean)? = null,
            ): RealTrainTraffic {
                val built = mutableListOf<Line>()
                val taken = RealForestRailwayEngine.realLines(bought)
                for (system in operations.orderedSystems) {
                    for (line in operations.runningLines(system.id)) {
                        if ("${system.id}:${line.id}" in taken || !mayBeNear(line, system.id)) continue
                        val stationPoints = line.stations.map { Coordinate(it.latitude, it.longitude) }
                        // Decision 2275: or a straight stretch between two of its points crosses near.
                        fun crosses(): Boolean {
                            if (crossesNear == null) return false
                            val shape = if (line.shape.size >= 2) line.shape else stationPoints
                            return (0 until shape.size - 1).any { crossesNear(shape[it], shape[it + 1]) }
                        }
                        if (!line.shape.any(isNear) && !stationPoints.any(isNear) && !crosses()) continue
                        made(line, system.id)?.let { built += it }
                    }
                }
                return RealTrainTraffic(built)
            }

            fun buildLine(line: OperationLine, system: String, operations: RailwayOperations): Line? {
                val stationPoints = line.stations.map { Coordinate(it.latitude, it.longitude) }
                val drawn = RealLineShape.of(line.shape)
                val shape: RealLineShape
                val stationKm: List<Double>
                if (drawn != null && line.stations.all { it.distanceKm != null }) {
                    shape = drawn
                    stationKm = line.stations.map { swiftMin(swiftMax(it.distanceKm ?: 0.0, 0.0), drawn.lengthKm) }
                } else {
                    val straight = RealLineShape.of(stationPoints) ?: return null
                    shape = straight
                    stationKm = straight.cumulativeKm
                }
                val ringKm = if (line.isLoop) shape.lengthKm else null
                val color = line.color?.let { RGB.fromHex(it) }
                    ?: SITE_SYSTEMS[system]?.let { SYSTEM_OPERATOR_COLORS[it] }
                    ?: RGB(128, 128, 128)

                val traWeekSchedule = if (system == "tra") traWeek(line, stationKm, operations) else null
                val timetable = operations.timetable(system)?.lines?.get(line.id)
                val daily = if (timetable == null) operations.dayTrains(line, system) else null
                val schedule: Schedule = when {
                    traWeekSchedule != null -> traWeekSchedule
                    timetable != null -> {
                        val sets = LinkedHashMap<String, Runs>()
                        for ((name, trips) in timetable.sets) {
                            if (trips.any { it.kind != null }) {
                                sets[name] = Runs.keyedNamed(
                                    trips.mapIndexedNotNull { index, trip ->
                                        RealTrainRun.fromTrip(trip, line, stationKm)?.let {
                                            Triple(expressKey(index, trip.kind), it, trip.name)
                                        }
                                    },
                                )
                            } else {
                                sets[name] = Runs.unkeyed(
                                    trips.mapNotNull { RealTrainRun.fromTrip(it, line, stationKm) },
                                )
                            }
                        }
                        Schedule.Sets(timetable, sets)
                    }
                    system == RealForestRailwayEngine.SYSTEM -> {
                        val day = operations.schedule(system) ?: return null
                        Schedule.Daily(RealForestRailwayEngine.runs(daily.orEmpty(), day.trains, line, stationKm, shape.lengthKm) ?: return null)
                    }
                    daily != null -> {
                        val kmByName = HashMap<String, Double>()
                        for (i in line.stations.indices) {
                            kmByName.putIfAbsent(line.stations[i].name, stationKm[i])
                        }
                        val perf = RealTrainPerformance.of(system)
                        val runsList = mutableListOf<RealTrainRun>()
                        val numbersList = mutableListOf<String>()
                        for (train in daily) {
                            val stops = train.stops.mapNotNull { stop ->
                                kmByName[stop.name]?.let {
                                    RealTrainRun.Stop(km = it, arrival = stop.arrivalSecond, departure = stop.departureSecond)
                                }
                            }
                            val builtRun = RealTrainRun.of(stops, perf)
                            if (builtRun != null) {
                                runsList += builtRun
                                numbersList += train.number
                            }
                        }
                        Schedule.Daily(Runs.numbered(runsList, numbersList))
                    }
                    else -> {
                        val round = headwayRun(line, system, stationKm, ringKm)
                        if (round != null && (line.peakHeadwaySec ?: line.offpeakHeadwaySec) != null) {
                            Schedule.Headway(round, period = round.end)
                        } else {
                            return null
                        }
                    }
                }
                return Line(
                    system = system,
                    line = line,
                    color = color,
                    shape = shape,
                    stationKm = stationKm,
                    ringKm = ringKm,
                    schedule = schedule,
                )
            }

            fun traRun(train: WeekTimetable.Train, kmByName: Map<String, Double>): RealTrainRun? {
                var bestStart = 0
                var bestCount = 0
                var start: Int? = null
                for (index in 0..train.stops.size) {
                    if (index < train.stops.size && kmByName[train.stops[index].name] != null) {
                        if (start == null) start = index
                    } else if (start != null) {
                        if (index - start > bestCount) {
                            bestStart = start
                            bestCount = index - start
                        }
                        start = null
                    }
                }
                if (bestCount < 2) return null
                val bestEnd = bestStart + bestCount
                val stops = mutableListOf<RealTrainRun.Stop>()
                for (index in bestStart until bestEnd) {
                    val stop = train.stops[index]
                    if (!stop.stops && index != bestStart && index != bestEnd - 1) continue
                    val km = kmByName[stop.name] ?: continue
                    stops += RealTrainRun.Stop(km = km, arrival = stop.arrival, departure = stop.departure)
                }
                return RealTrainRun.of(stops, RealTrainPerformance.of("tra"))
            }

            internal fun traWeek(line: OperationLine, stationKm: List<Double>, operations: RailwayOperations): Schedule? {
                val week = operations.weekSchedule(TRA_SCHEDULE) ?: return null
                val kmByName = HashMap<String, Double>()
                for (i in line.stations.indices) {
                    kmByName.putIfAbsent(line.stations[i].name, stationKm[i])
                }
                val byBit = Array(8) { mutableListOf<Pair<String, RealTrainRun>>() }
                for (train in week.trains) {
                    val run = traRun(train, kmByName) ?: continue
                    val key = traKey(train.model, train.number)
                    for (bit in 0 until 8) {
                        if ((train.dayBits and (1 shl bit)) != 0) {
                            byBit[bit] += key to run
                        }
                    }
                }
                if (byBit.all { it.isEmpty() }) return null
                return Schedule.Week(byBit.map { Runs.keyed(it) })
            }

            fun traKey(model: String, number: String): String = "$model#$number"

            fun expressKey(tripIndex: Int, kind: Char?): String = if (kind == '2') "E$tripIndex" else tripIndex.toString()

            fun isExpress(placeKey: String): Boolean {
                val hash = placeKey.lastIndexOf('#')
                val run = if (hash >= 0) placeKey.substring(hash + 1) else placeKey
                return run.startsWith("E")
            }

            fun traModel(placeKey: String): String? {
                val cut = placeKey.lastIndexOf('#')
                if (cut < 0) return null
                val model = placeKey.substring(0, cut)
                return if (model.startsWith("-")) model.substring(1) else model
            }

            fun headwayRun(
                line: OperationLine,
                system: String,
                stationKm: List<Double>,
                ringKm: Double?,
            ): RealTrainRun? {
                val n = line.stations.size
                if (n < 2) return null
                val forward = (0 until n).toList()
                val order = if (ringKm != null) forward + 0 else forward + forward.dropLast(1).reversed()
                val speed = SPEED_KMH[system] ?: DEFAULT_SPEED_KMH
                val stops = ArrayList<RealTrainRun.Stop>(order.size)
                var t = 0
                for ((step, station) in order.withIndex()) {
                    var km = stationKm[station]
                    if (step == order.size - 1 && ringKm != null) km = ringKm
                    if (step > 0) {
                        val previous = order[step - 1]
                        val segment = if (ringKm != null) {
                            step - 1
                        } else if (step <= n - 1) {
                            step - 1
                        } else {
                            2 * (n - 1) - step
                        }
                        val runs = line.segmentRunSec
                        val segRun = if (runs != null && segment in runs.indices) runs[segment] else null
                        if (segRun != null && segRun > 0) {
                            t += segRun
                        } else {
                            val prevKm = stops.lastOrNull()?.km ?: stationKm[previous]
                            t += swiftRoundedToInt(Math.abs(km - prevKm) / speed * 3_600.0)
                        }
                    }
                    val dwell = line.stations[station].dwellSec ?: DWELL_SECONDS
                    stops.add(RealTrainRun.Stop(km = km, arrival = t, departure = t + dwell))
                    t += dwell
                }
                return RealTrainRun.of(stops, RealTrainPerformance.of(system))
            }

            fun isShown(referenceSize: Double): Boolean = referenceSize >= SHOWN_FROM_REFERENCE_SIZE
        }
    }

    // endregion

    // region Next-train departure lookup & real train clock

    /** A real line's next departure from a station (`RealNextTrain`). */
    data class RealNextTrain(
        val system: String,
        val line: String,
        val lineName: String,
        val destination: String,
        val second: Int,
    )

    /** Service summary at a station (`RealStationService`). */
    sealed interface RealStationService {
        data class Next(val trains: List<RealNextTrain>) : RealStationService
        data class Headway(
            val system: String,
            val line: String,
            val lineName: String,
            val seconds: Int,
        ) : RealStationService
    }

    /** Matched real station reference for [realServiceText]. */
    data class RealStationRef(
        val chinese: String,
        val siteSystemId: String,
    )

    /** Smoothly gliding game clock for real trains (`RealTrainClock`). */
    data class RealTrainClock(
        val day: Long,
        val today: RealServiceDay,
        val dayBefore: RealServiceDay,
        internal val from: Double,
        internal val to: Double,
        internal val time: Double,
        internal val duration: Double,
    ) {
        fun second(atTime: Double, glides: Boolean = true): Double {
            if (!glides || !(duration > 0.0)) return to
            val share = swiftMin(swiftMax((atTime - time) / duration, 0.0), 1.0)
            return from + (to - from) * share
        }

        val isMoving: Boolean get() = to > from

        fun pace(glides: Boolean = true): Double =
            if (!glides || !(duration > 0.0) || !(to > from)) 0.0 else (to - from) / duration

        companion object {
            fun create(
                nowSeconds: Long,
                isHolidayOnDay: (Long) -> Boolean,
                previous: RealTrainClock? = null,
                time: Double,
            ): RealTrainClock {
                val day = GameTime.floorDivide(nowSeconds, GameTime.SECONDS_PER_DAY)
                val second = (nowSeconds - day * GameTime.SECONDS_PER_DAY).toDouble()
                val today: RealServiceDay
                val dayBefore: RealServiceDay
                if (previous != null && previous.day == day) {
                    today = previous.today
                    dayBefore = previous.dayBefore
                } else {
                    today = RealServiceDay.ofDay(day, isHolidayOnDay(day))
                    dayBefore = RealServiceDay.ofDay(day - 1L, isHolidayOnDay(day - 1L))
                }
                val from: Double
                val duration: Double
                if (previous != null && (previous.day == day || previous.day == day - 1L)) {
                    val last = if (previous.day == day) previous.to else 0.0
                    from = swiftMin(last, second)
                    duration = glideSeconds(previous.time, time)
                } else {
                    from = second
                    duration = TICK_SECONDS
                }
                return RealTrainClock(
                    day = day,
                    today = today,
                    dayBefore = dayBefore,
                    from = from,
                    to = second,
                    time = time,
                    duration = duration,
                )
            }
        }
    }

    // endregion

    // region Shared helpers

    /** `RealTimetables.isPeak(hour:)`: 07:00–09:00 and 17:00–19:30, half-open `[a, b)`. */
    fun isPeakHour(hour: Double): Boolean =
        (hour >= 7.0 && hour < 9.0) || (hour >= 17.0 && hour < 19.5)

    /** `RealTimetables.isPeak(second:)`. */
    fun isPeakSecond(second: Int): Boolean = isPeakHour((second % 86_400).toDouble() / 3_600.0)

    /** `TrainMotion.glideSeconds(since:at:)`. */
    fun glideSeconds(since: Double, at: Double): Double {
        val gap = at - since
        if (!(gap <= MAX_GLIDE_SECONDS)) return TICK_SECONDS
        return swiftMax(gap, MIN_GLIDE_SECONDS)
    }

    /** `RealRailwayOperations.shortName(_:)`. */
    fun shortName(name: String): String {
        val cut = name.indexOfFirst { it == '（' || it == '(' }
        if (cut < 0) return name
        val short = name.substring(0, cut).trim { it == ' ' || it == '\t' || it == '\u3000' || Character.isSpaceChar(it) }
        return short.ifEmpty { name }
    }

    /** `RealStationTransfers.transferStationName(_:)`. */
    fun transferStationName(name: String): String {
        var key = Normalizer.normalize(name, Normalizer.Form.NFKC).replace('臺', '台')
        for (prefix in listOf("高鐵", "台鐵")) {
            if (key.startsWith(prefix)) {
                key = key.substring(prefix.length)
                break
            }
        }
        for (suffix in listOf("火車站", "車站", "站")) {
            if (key.endsWith(suffix)) {
                key = key.substring(0, key.length - suffix.length)
            }
        }
        return key.trim { Character.isWhitespace(it) || it == '\u0085' || it == '\u2028' || it == '\u2029' || Character.isSpaceChar(it) }
    }

    /** `RealRailways.stationKey(_:)`. */
    fun stationKey(name: String): String {
        val stripped = transferStationName(name).replace('臺', '台')
        val out = StringBuilder(stripped.length)
        for (ch in stripped) {
            if (!Character.isWhitespace(ch) && !Character.isSpaceChar(ch) && ch != '\u0085' && ch != '\u2028' && ch != '\u2029') {
                out.append(ch)
            }
        }
        return out.toString().lowercase()
    }

    /** `GameSession.realClockText(_:)`: "08:12". */
    fun realClockText(second: Int): String {
        val s = ((second % 86_400) + 86_400) % 86_400
        val hours = s / 3_600
        val minutes = (s % 3_600) / 60
        val hh = if (hours < 10) "0$hours" else "$hours"
        val mm = if (minutes < 10) "0$minutes" else "$minutes"
        return "$hh:$mm"
    }

    /** `GameSession.realServiceText(of:)` formatted for [matchedStations] at [nowSeconds]. */
    fun realServiceText(
        operations: RailwayOperations,
        matchedStations: List<RealStationRef>,
        nowSeconds: Long,
        isHolidayOnDay: (Long) -> Boolean,
        language: AdvisorLanguage,
        destinationName: (chinese: String, siteSystemId: String) -> String = { chinese, _ -> chinese },
    ): List<String> {
        if (matchedStations.isEmpty()) return emptyList()
        val todayDay = GameTime.floorDivide(nowSeconds, GameTime.SECONDS_PER_DAY)
        val second = (nowSeconds - todayDay * GameTime.SECONDS_PER_DAY).toInt()
        val day = RealServiceDay.ofDay(todayDay, isHolidayOnDay(todayDay))
        val dayBefore = RealServiceDay.ofDay(todayDay - 1L, isHolidayOnDay(todayDay - 1L))
        val lines = mutableListOf<String>()
        val seen = HashSet<String>()
        for (real in matchedStations) {
            val services = operations.service(
                atStationNamed = real.chinese,
                siteSystem = real.siteSystemId,
                after = second,
                on = day,
                dayBefore = dayBefore,
            )
            for (service in services) {
                when (service) {
                    is RealStationService.Next -> {
                        val first = service.trains.firstOrNull() ?: continue
                        if (!seen.add("${first.system}|${first.line}")) continue
                        val order = mutableListOf<String>()
                        for (train in service.trains) {
                            if (train.destination !in order) order += train.destination
                        }
                        val clockSep = language.pick(", ", "、", "、")
                        val waysSep = language.pick("; ", "；", "；")
                        val ways = order.take(2).joinToString(waysSep) { dest ->
                            val to = destinationName(dest, real.siteSystemId)
                            val clocks = service.trains.filter { it.destination == dest }
                                .joinToString(clockSep) { realClockText(it.second) }
                            language.pick("to $to $clocks", "往$to $clocks", "${to}方面 $clocks")
                        }
                        lines += language.pick(
                            "${first.lineName} next: $ways",
                            "${first.lineName} 下一班：$ways",
                            "${first.lineName} 次発：$ways",
                        )
                    }
                    is RealStationService.Headway -> {
                        if (!seen.add("${service.system}|${service.line}")) continue
                        val minutes = maxOf(1, (service.seconds + 30) / 60)
                        lines += language.pick(
                            "${service.lineName}: about every $minutes min",
                            "${service.lineName}：約每 $minutes 分一班",
                            "${service.lineName}：約${minutes}分間隔",
                        )
                    }
                }
            }
        }
        return lines.take(REAL_SERVICE_LINES_SHOWN)
    }

    // endregion
}
