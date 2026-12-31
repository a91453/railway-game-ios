package io.github.a91453.railwaygame

import kotlin.math.abs

/*
 * Decision 2109: the Android copy of iOS's decision 1387 & 1402
 * (Sources/GamePresentation/TaiwanSouthLinkSpec.swift), the Taiwan Railway
 * South-Link Line (南迴線, 枋寮–臺東) as a value-type route profile, and the
 * rules a timetable on it must keep.
 *
 * The line is single track and electrified from end to end except for one
 * double stretch between 中央號誌 and 古莊號誌. Fourteen points lie along it:
 * the twelve of the weekday timetable (decision 1367, 2026-10-19, 44 trains)
 * and the two signal posts the timetable has no times for. 枋野 is a signal
 * station: trains meet there, but no passenger boards or alights (`stop = false`).
 * 內獅 has one track and no passing loop, so two trains never meet there.
 *
 * Pure data and validation rules only: nothing here lays track, changes saves or
 * GameCore, or renders yet. Change iOS first: TaiwanSouthLinkSpecTest reads the
 * Swift source and JSON contracts and holds every table, constant, enum and hash
 * lock to them.
 */

/** Which way a South-Link train runs. */
internal enum class SouthLinkDirection(val rawValue: String) {
    /** 枋寮 towards 臺東. */
    EASTBOUND("eastbound"),

    /** 臺東 towards 枋寮. */
    WESTBOUND("westbound"),
}

/** One of the fourteen points along the line, in the line's order. */
internal data class SouthLinkLocation(
    /** The name the timetable uses (the signal posts by the data contract's names). */
    val name: String,
    /** The four-digit station code, or null where the contract has none. */
    val code: String?,
    /** Distance from 枋寮 in metres, or null where no source gives one. */
    val metresFromFangliao: Int?,
    /** A signal station or post: trains may stand or meet, passengers may not board or alight. */
    val isSignalOnly: Boolean,
    /** A loop where two trains of a single-track stretch can meet. */
    val hasPassingLoop: Boolean,
    /** The most tracks one direction can stand on, or null (a terminal, or a signal post with no source). */
    val passingTracks: Int?,
    /** Whether the weekday timetable lists it. */
    val inTimetable: Boolean,
    /**
     * Its longest platform today in whole metres (decision 1402: the shortest official
     * reading, else OpenStreetMap's, rounded down), or null where decision 1402 lists none
     * (no EMU3000 calls there).
     */
    val plannedPlatformMetres: Int?,
) {
    /** Whether a passenger train may call here. */
    val allowsPassengerStop: Boolean get() = !isSignalOnly
}

/** A stretch between two neighbouring points with the same main tracks. */
internal data class SouthLinkSegment(
    val from: String,
    val to: String,
    /** Main tracks: 1 or 2. */
    val tracks: Int,
    val electrified: Boolean,
) {
    val isDoubleTrack: Boolean get() = tracks >= 2
}

/** A position in millionths of a degree. */
internal data class SouthLinkCoordinate(
    val latitudeMicrodegrees: Int,
    val longitudeMicrodegrees: Int,
) {
    /** Whether [other] is within [tolerance] millionths of a degree on both axes. */
    fun isNear(other: SouthLinkCoordinate, tolerance: Int): Boolean =
        abs(latitudeMicrodegrees.toLong() - other.latitudeMicrodegrees.toLong()) <= tolerance.toLong() &&
            abs(longitudeMicrodegrees.toLong() - other.longitudeMicrodegrees.toLong()) <= tolerance.toLong()
}

/** Where the South-Link Line meets another line at one of its ends. */
internal data class SouthLinkJunction(
    /** The shared station, a South-Link terminal. */
    val station: String,
    val otherLine: String,
    /** The other line's station next to the junction. */
    val otherNeighbour: String,
    /** The South-Link station next to the junction. */
    val southLinkNeighbour: String,
    val coordinate: SouthLinkCoordinate,
)

/** The consists the platform check knows, with their car counts. */
internal enum class SouthLinkConsist(
    val rawValue: String,
    val cars: Int,
) {
    /** EMU3000 自強, 12 cars. */
    EMU3000("emu3000", cars = 12),

    /** Push-pull 自強, 14 cars. */
    PUSH_PULL("pushPull", cars = 14),

    /** 區間快, 8 cars. */
    LOCAL_EXPRESS("localExpress", cars = 8),
    ;

    /** End-to-end length in whole metres, rounded up: 244, 285 and 163. */
    val requiredPlatformMetres: Int
        get() = (cars * CAR_PITCH_UNITS + UNITS_PER_METRE - 1) / UNITS_PER_METRE

    companion object {
        /** Decision 1372: a real Taiwan Railway car's pitch in world units (20.3 m at 64 units a metre, rounded). */
        const val CAR_PITCH_UNITS = 1299

        /** World units a metre (decision 1372). */
        const val UNITS_PER_METRE = 64
    }
}

/** One timetable entry of a run. */
internal data class SouthLinkStopTime(
    val name: String,
    val arrSec: Int,
    val depSec: Int,
    /** Whether the train calls (true) or passes (false, its times interpolated by the source). */
    val stop: Boolean,
)

/** A train's run along the line, its stops in running order. */
internal data class SouthLinkRun(
    val train: String,
    val stops: List<SouthLinkStopTime>,
    /** The consist checked against platforms, or null to skip that check. */
    val consist: SouthLinkConsist? = null,
)

/** A meet the timetable plans: two opposing trains at one point. */
internal data class SouthLinkMeet(
    val station: String,
    val eastbound: String,
    val westbound: String,
)

/**
 * A stretch between two neighbouring meet loops of the timetable, which two
 * opposing trains may share only if it holds double track.
 */
internal data class SouthLinkBlock(
    /** Its 枋寮 end. */
    val from: String,
    /** Its 臺東 end. */
    val to: String,
    /** The points between, in the line's order. */
    val via: List<String>,
    val containsDoubleTrack: Boolean,
)

/** When a train holds a block: from leaving its entry to reaching its exit. */
internal data class SouthLinkOccupancy(
    val block: SouthLinkBlock,
    val train: String,
    val direction: SouthLinkDirection,
    val enterSec: Int,
    val leaveSec: Int,
    /** Whether the train calls at both ends, so both times are the source's own and not interpolated. */
    val timed: Boolean,
)

/** What a consist finds at a point's platform. */
internal sealed interface SouthLinkPlatformVerdict {
    data class Fits(val spareMetres: Int) : SouthLinkPlatformVerdict
    data class TooShort(val shortMetres: Int) : SouthLinkPlatformVerdict

    /** No platform length is planned there yet. */
    data object Unmeasured : SouthLinkPlatformVerdict

    /** A signal station: no passenger platform. */
    data object NoPassengerPlatform : SouthLinkPlatformVerdict
    data object UnknownStation : SouthLinkPlatformVerdict
}

/** A rule a run, meet or junction breaks. */
internal sealed interface SouthLinkIssue {
    data class TooFewStops(val train: String) : SouthLinkIssue
    data class UnknownStation(val train: String, val station: String) : SouthLinkIssue
    data class NotConsecutive(val train: String, val after: String, val station: String) : SouthLinkIssue
    data class TimeRunsBackwards(val train: String, val station: String) : SouthLinkIssue
    data class PassengerStopAtSignalStation(val train: String, val station: String) : SouthLinkIssue
    data class SingleTrackConflict(
        val from: String,
        val to: String,
        val eastbound: String,
        val westbound: String,
        val overlapSeconds: Int,
    ) : SouthLinkIssue

    data class UnknownMeetLocation(val station: String) : SouthLinkIssue
    data class MeetWithoutPassingLoop(val station: String, val eastbound: String, val westbound: String) :
        SouthLinkIssue

    data class PlatformTooShort(
        val train: String,
        val station: String,
        val requiredMetres: Int,
        val plannedMetres: Int,
    ) : SouthLinkIssue

    data class JunctionNotTerminal(val station: String) : SouthLinkIssue
    data class JunctionMissingOnOtherLine(val station: String, val line: String) : SouthLinkIssue
    data class JunctionNeighbourMismatch(
        val station: String,
        val line: String,
        val expected: String,
        val found: String?,
    ) : SouthLinkIssue

    data class JunctionOverlap(val line: String, val station: String) : SouthLinkIssue
    data class JunctionCoordinateMismatch(val station: String, val line: String) : SouthLinkIssue
}

/** Something worth a look that is not a broken rule. */
internal sealed interface SouthLinkAdvisory {
    /** Two opposing trains share the block with the double stretch: they meet on it or at its signal posts. */
    data class MeetInsideDoubleSection(
        val from: String,
        val to: String,
        val eastbound: String,
        val westbound: String,
    ) : SouthLinkAdvisory

    /**
     * Two opposing trains overlap on a single block, but at least one end time is
     * an interpolated pass, so the overlap may not be real.
     */
    data class InterpolatedOverlap(
        val from: String,
        val to: String,
        val eastbound: String,
        val westbound: String,
        val overlapSeconds: Int,
    ) : SouthLinkAdvisory

    /** A consist calls where no platform length is planned. */
    data class PlatformUnmeasured(val train: String, val station: String) : SouthLinkAdvisory
}

/** The checks' findings. */
internal data class SouthLinkReport(
    val issues: List<SouthLinkIssue>,
    val advisories: List<SouthLinkAdvisory>,
) {
    val isValid: Boolean get() = issues.isEmpty()
}

/** The counts a whole day's timetable is checked against. */
internal data class SouthLinkTimetableSummary(
    val trains: Int,
    val eastbound: Int,
    val westbound: Int,
    /** Runs that cross 枋野. */
    val throughFangye: Int,
    /** Runs that call at 枋野: always 0. */
    val fangyeStops: Int,
    val firstDepartureSec: Int?,
    val lastArrivalSec: Int?,
)

/** The South-Link Line's points, stretches, junctions and timetable contract (decision 1387). */
internal object TaiwanSouthLinkSpec {
    const val LINE_NAME = "南迴線"

    /** The id decision 1367's run extractor gives the line. */
    const val RUNS_ID = "southlink"

    /** The signal station every run passes. */
    const val FANGYE = "枋野"

    /** The fourteen points, 枋寮 to 臺東. */
    val locations: List<SouthLinkLocation> = listOf(
        station("枋寮", "5120", 0, loop = true, tracks = 2, platform = 300),
        station("加祿", "5130", 5_360, loop = true, tracks = 4),
        station("內獅", "5140", 8_710, loop = false, tracks = 1),
        station("枋山", "5160", 13_630, loop = true, tracks = 2),
        SouthLinkLocation(
            name = "枋野",
            code = "5170",
            metresFromFangliao = 20_590,
            isSignalOnly = true,
            hasPassingLoop = true,
            passingTracks = 3,
            inTimetable = true,
            plannedPlatformMetres = null,
        ),
        signalPost("中央號誌"),
        signalPost("古莊號誌"),
        station("大武", "5190", 43_760, loop = true, tracks = 3, platform = 300),
        station("瀧溪", "5200", 55_450, loop = true, tracks = 3, platform = 200),
        station("金崙", "5210", 63_750, loop = true, tracks = 3, platform = 240),
        station("太麻里", "5220", 74_710, loop = true, tracks = 2, platform = 300),
        station("知本", "5230", 86_490, loop = true, tracks = 2, platform = 300),
        station("康樂", "5240", 93_510, loop = true, tracks = 2, platform = 200),
        station("臺東", "6000", 98_080, loop = true, tracks = null, platform = 300),
    )

    /** The thirteen stretches between neighbouring points: all electrified, single except 中央號誌–古莊號誌. */
    val segments: List<SouthLinkSegment> = locations.zipWithNext { west, east ->
        val double = west.name == "中央號誌" && east.name == "古莊號誌"
        SouthLinkSegment(from = west.name, to = east.name, tracks = if (double) 2 else 1, electrified = true)
    }

    /** 屏東線 at 枋寮 and 臺東線 at 臺東. */
    val junctions: List<SouthLinkJunction> = listOf(
        SouthLinkJunction(
            station = "枋寮",
            otherLine = "屏東線",
            otherNeighbour = "東海",
            southLinkNeighbour = "加祿",
            coordinate = SouthLinkCoordinate(latitudeMicrodegrees = 22_368_247, longitudeMicrodegrees = 120_595_286),
        ),
        SouthLinkJunction(
            station = "臺東",
            otherLine = "臺東線",
            otherNeighbour = "山里",
            southLinkNeighbour = "康樂",
            coordinate = SouthLinkCoordinate(latitudeMicrodegrees = 22_793_468, longitudeMicrodegrees = 121_122_361),
        ),
    )

    /** About 50 m: how far a junction's position on the other line's data may lie from this one. */
    const val JUNCTION_TOLERANCE_MICRODEGREES = 450

    /** Decision 1367's weekday timetable (2026-10-19). */
    const val TIMETABLE_DATE = "20261019"

    val timetableContract = SouthLinkTimetableSummary(
        trains = 44,
        eastbound = 22,
        westbound = 22,
        throughFangye = 40,
        fangyeStops = 0,
        firstDepartureSec = 21_120,
        lastArrivalSec = 85_620,
    )

    /** The four runs that do not cross 枋野: 枋寮↔加祿 and 臺東↔知本. */
    val shortTurnTrains: List<String> = listOf("3303", "3310", "402", "417")

    /** Decision 1402's `south_emu3000_calls`: each station's calls by trains named 3000 in the bundled timetable. */
    val emu3000Calls: Map<String, Int> = linkedMapOf(
        "臺東" to 26,
        "康樂" to 2,
        "知本" to 23,
        "太麻里" to 19,
        "金崙" to 13,
        "瀧溪" to 2,
        "大武" to 19,
        "枋寮" to 26,
    )

    /**
     * Decision 1402's `south_emu3000_short`: stations where EMU3000s call but the
     * adopted platform cannot take twelve cars. Kept on the short side on purpose,
     * so the platform check flags these calls until the platforms are measured.
     */
    val emu3000ShortStations: List<String> = listOf("瀧溪", "金崙", "康樂")

    fun location(named: String): SouthLinkLocation? = locations.firstOrNull { it.name == named }

    /** The twelve points the timetable lists, in order. */
    val timetableStations: List<String>
        get() = locations.filter { it.inTimetable }.map { it.name }

    /** The eleven points passengers may use. */
    val passengerStations: List<String>
        get() = locations.filter { it.inTimetable && it.allowsPassengerStop }.map { it.name }

    /** The points with a meet loop. */
    val passingLoopStations: List<String>
        get() = locations.filter { it.hasPassingLoop }.map { it.name }

    /** Whether a double stretch begins or ends at [name]. */
    fun bordersDoubleTrack(name: String): Boolean =
        segments.any { it.isDoubleTrack && (it.from == name || it.to == name) }

    /** Whether two opposing trains may meet at [at]: a loop, or an end of the double stretch. */
    fun allowsMeet(at: String): Boolean {
        val place = location(named = at) ?: return false
        return place.hasPassingLoop || bordersDoubleTrack(at)
    }

    /** The blocks between neighbouring timetable loops, 枋寮 to 臺東. */
    val blocks: List<SouthLinkBlock>
        get() {
            val names = locations.map { it.name }
            val ends = locations.filter { it.inTimetable && it.hasPassingLoop }.map { it.name }
            return ends.zipWithNext().mapNotNull { (west, east) ->
                val first = names.indexOf(west)
                val last = names.indexOf(east)
                if (first < 0 || last < 0) return@mapNotNull null
                val via = names.subList(first + 1, last).toList()
                val double = segments.subList(first, last).any { it.isDoubleTrack }
                SouthLinkBlock(from = west, to = east, via = via, containsDoubleTrack = double)
            }
        }

    private fun station(
        name: String,
        code: String,
        metres: Int,
        loop: Boolean,
        tracks: Int?,
        platform: Int? = null,
    ) = SouthLinkLocation(
        name = name,
        code = code,
        metresFromFangliao = metres,
        isSignalOnly = false,
        hasPassingLoop = loop,
        passingTracks = tracks,
        inTimetable = true,
        plannedPlatformMetres = platform,
    )

    private fun signalPost(name: String) = SouthLinkLocation(
        name = name,
        code = null,
        metresFromFangliao = null,
        isSignalOnly = true,
        hasPassingLoop = false,
        passingTracks = null,
        inTimetable = false,
        plannedPlatformMetres = null,
    )
}

/** The South-Link timetable rules (decision 1387). */
internal object SouthLinkPassingValidator {
    /** Every check over a day's runs and planned meets. */
    fun validate(runs: List<SouthLinkRun>, meets: List<SouthLinkMeet> = emptyList()): SouthLinkReport {
        val issues = mutableListOf<SouthLinkIssue>()
        val advisories = mutableListOf<SouthLinkAdvisory>()
        val wellFormed = mutableListOf<SouthLinkRun>()
        for (run in runs) {
            val own = validate(run = run)
            issues += own
            if (own.isNotEmpty()) continue
            wellFormed += run
            val platform = platformFindings(of = run)
            issues += platform.issues
            advisories += platform.advisories
        }
        val blocks = blockFindings(of = wellFormed)
        issues += blocks.issues
        advisories += blocks.advisories
        issues += validate(meets = meets)
        return SouthLinkReport(issues = issues, advisories = advisories)
    }

    /**
     * One run's own rules: known stations in consecutive line order, times that
     * never run backwards, and no passenger stop at a signal station.
     */
    fun validate(run: SouthLinkRun): List<SouthLinkIssue> {
        if (run.stops.size < 2) return listOf(SouthLinkIssue.TooFewStops(train = run.train))
        val order = TaiwanSouthLinkSpec.timetableStations
        val issues = mutableListOf<SouthLinkIssue>()
        val indices = mutableListOf<Int>()
        for (stop in run.stops) {
            val index = order.indexOf(stop.name)
            if (index < 0) {
                issues += SouthLinkIssue.UnknownStation(train = run.train, station = stop.name)
                continue
            }
            indices += index
        }
        if (issues.isNotEmpty()) return issues
        val step = if (indices[1] > indices[0]) 1 else -1
        for (position in 1 until indices.size) {
            if (indices[position] != indices[position - 1] + step) {
                issues += SouthLinkIssue.NotConsecutive(
                    train = run.train,
                    after = run.stops[position - 1].name,
                    station = run.stops[position].name,
                )
            }
        }
        for ((position, stop) in run.stops.withIndex()) {
            val late = position > 0 && stop.arrSec < run.stops[position - 1].depSec
            if (stop.depSec < stop.arrSec || late) {
                issues += SouthLinkIssue.TimeRunsBackwards(train = run.train, station = stop.name)
            }
            val place = TaiwanSouthLinkSpec.location(named = stop.name)
            if (stop.stop && place != null && !place.allowsPassengerStop) {
                issues += SouthLinkIssue.PassengerStopAtSignalStation(train = run.train, station = stop.name)
            }
        }
        return issues
    }

    /**
     * The run's direction, from its first two stations; null when either is not a
     * timetable station or they are the same.
     */
    fun direction(of: SouthLinkRun): SouthLinkDirection? {
        if (of.stops.size < 2) return null
        val order = TaiwanSouthLinkSpec.timetableStations
        val first = order.indexOf(of.stops[0].name)
        val second = order.indexOf(of.stops[1].name)
        if (first < 0 || second < 0 || first == second) return null
        return if (second > first) SouthLinkDirection.EASTBOUND else SouthLinkDirection.WESTBOUND
    }

    /** The blocks a run holds and when. */
    fun occupancies(of: SouthLinkRun): List<SouthLinkOccupancy> {
        val direction = direction(of = of) ?: return emptyList()
        val byName = LinkedHashMap<String, SouthLinkStopTime>()
        for (stop in of.stops) {
            byName[stop.name] = stop
        }
        return TaiwanSouthLinkSpec.blocks.mapNotNull { block ->
            val west = byName[block.from] ?: return@mapNotNull null
            val east = byName[block.to] ?: return@mapNotNull null
            val entry = if (direction == SouthLinkDirection.EASTBOUND) west else east
            val exit = if (direction == SouthLinkDirection.EASTBOUND) east else west
            SouthLinkOccupancy(
                block = block,
                train = of.train,
                direction = direction,
                enterSec = entry.depSec,
                leaveSec = exit.arrSec,
                timed = entry.stop && exit.stop,
            )
        }
    }

    /**
     * Opposing trains on one block at once: allowed on the block with the double
     * stretch, an error on a single block when both trains' times at both ends are
     * their own calls, and an advisory when an end time is an interpolated pass.
     */
    fun blockFindings(of: List<SouthLinkRun>): SouthLinkReport {
        val all = of.flatMap { occupancies(of = it) }
        val east = all.filter { it.direction == SouthLinkDirection.EASTBOUND }
        val west = all.filter { it.direction == SouthLinkDirection.WESTBOUND }
        val issues = mutableListOf<SouthLinkIssue>()
        val advisories = mutableListOf<SouthLinkAdvisory>()
        for (a in east) {
            for (b in west) {
                if (a.block != b.block || a.enterSec >= b.leaveSec || b.enterSec >= a.leaveSec) continue
                val overlap = minOf(a.leaveSec, b.leaveSec) - maxOf(a.enterSec, b.enterSec)
                val block = a.block
                when {
                    block.containsDoubleTrack -> advisories += SouthLinkAdvisory.MeetInsideDoubleSection(
                        from = block.from,
                        to = block.to,
                        eastbound = a.train,
                        westbound = b.train,
                    )
                    a.timed && b.timed -> issues += SouthLinkIssue.SingleTrackConflict(
                        from = block.from,
                        to = block.to,
                        eastbound = a.train,
                        westbound = b.train,
                        overlapSeconds = overlap,
                    )
                    else -> advisories += SouthLinkAdvisory.InterpolatedOverlap(
                        from = block.from,
                        to = block.to,
                        eastbound = a.train,
                        westbound = b.train,
                        overlapSeconds = overlap,
                    )
                }
            }
        }
        return SouthLinkReport(issues = issues, advisories = advisories)
    }

    /** Planned meets only at a loop or an end of the double stretch. */
    fun validate(meets: List<SouthLinkMeet>): List<SouthLinkIssue> = meets.mapNotNull { meet ->
        if (TaiwanSouthLinkSpec.location(named = meet.station) == null) {
            SouthLinkIssue.UnknownMeetLocation(station = meet.station)
        } else if (!TaiwanSouthLinkSpec.allowsMeet(at = meet.station)) {
            SouthLinkIssue.MeetWithoutPassingLoop(
                station = meet.station,
                eastbound = meet.eastbound,
                westbound = meet.westbound,
            )
        } else {
            null
        }
    }

    /** Whether a consist fits a point's planned platform. */
    fun platformVerdict(forConsist: SouthLinkConsist, at: String): SouthLinkPlatformVerdict {
        val place = TaiwanSouthLinkSpec.location(named = at) ?: return SouthLinkPlatformVerdict.UnknownStation
        if (!place.allowsPassengerStop) return SouthLinkPlatformVerdict.NoPassengerPlatform
        val planned = place.plannedPlatformMetres ?: return SouthLinkPlatformVerdict.Unmeasured
        return compare(requiredMetres = forConsist.requiredPlatformMetres, plannedMetres = planned)
    }

    fun compare(requiredMetres: Int, plannedMetres: Int): SouthLinkPlatformVerdict =
        if (plannedMetres >= requiredMetres) {
            SouthLinkPlatformVerdict.Fits(spareMetres = plannedMetres - requiredMetres)
        } else {
            SouthLinkPlatformVerdict.TooShort(shortMetres = requiredMetres - plannedMetres)
        }

    /** Each call of a run with a consist against the planned platforms. */
    fun platformFindings(of: SouthLinkRun): SouthLinkReport {
        val consist = of.consist ?: return SouthLinkReport(issues = emptyList(), advisories = emptyList())
        val issues = mutableListOf<SouthLinkIssue>()
        val advisories = mutableListOf<SouthLinkAdvisory>()
        for (stop in of.stops) {
            if (!stop.stop) continue
            when (val verdict = platformVerdict(forConsist = consist, at = stop.name)) {
                is SouthLinkPlatformVerdict.TooShort -> issues += SouthLinkIssue.PlatformTooShort(
                    train = of.train,
                    station = stop.name,
                    requiredMetres = consist.requiredPlatformMetres,
                    plannedMetres = consist.requiredPlatformMetres - verdict.shortMetres,
                )
                SouthLinkPlatformVerdict.Unmeasured -> advisories += SouthLinkAdvisory.PlatformUnmeasured(
                    train = of.train,
                    station = stop.name,
                )
                is SouthLinkPlatformVerdict.Fits,
                SouthLinkPlatformVerdict.NoPassengerPlatform,
                SouthLinkPlatformVerdict.UnknownStation,
                -> Unit
            }
        }
        return SouthLinkReport(issues = issues, advisories = advisories)
    }

    /** A junction against the other line's stations, in its own order, and its position of the shared station. */
    fun validate(
        junction: SouthLinkJunction,
        otherLineStations: List<String>,
        otherCoordinate: SouthLinkCoordinate,
    ): List<SouthLinkIssue> {
        val issues = mutableListOf<SouthLinkIssue>()
        val own = TaiwanSouthLinkSpec.timetableStations
        val name = junction.station
        if (own.firstOrNull() == name || own.lastOrNull() == name) {
            val neighbour = if (own.firstOrNull() == name) own.getOrNull(1) else own.getOrNull(own.size - 2)
            if (neighbour != junction.southLinkNeighbour) {
                issues += SouthLinkIssue.JunctionNeighbourMismatch(
                    station = name,
                    line = TaiwanSouthLinkSpec.LINE_NAME,
                    expected = junction.southLinkNeighbour,
                    found = neighbour,
                )
            }
        } else {
            issues += SouthLinkIssue.JunctionNotTerminal(station = name)
        }
        if (otherLineStations.firstOrNull() == name || otherLineStations.lastOrNull() == name) {
            val neighbour = if (otherLineStations.firstOrNull() == name) {
                otherLineStations.getOrNull(1)
            } else {
                otherLineStations.getOrNull(otherLineStations.size - 2)
            }
            if (neighbour != junction.otherNeighbour) {
                issues += SouthLinkIssue.JunctionNeighbourMismatch(
                    station = name,
                    line = junction.otherLine,
                    expected = junction.otherNeighbour,
                    found = neighbour,
                )
            }
        } else {
            issues += SouthLinkIssue.JunctionMissingOnOtherLine(station = name, line = junction.otherLine)
        }
        val ownNames = TaiwanSouthLinkSpec.locations.map { it.name }.toSet()
        for (station in otherLineStations) {
            if (station != name && station in ownNames) {
                issues += SouthLinkIssue.JunctionOverlap(line = junction.otherLine, station = station)
            }
        }
        if (!junction.coordinate.isNear(otherCoordinate, tolerance = TaiwanSouthLinkSpec.JUNCTION_TOLERANCE_MICRODEGREES)) {
            issues += SouthLinkIssue.JunctionCoordinateMismatch(station = name, line = junction.otherLine)
        }
        return issues
    }

    /** A day's runs counted the way the timetable contract is. */
    fun summarize(runs: List<SouthLinkRun>): SouthLinkTimetableSummary {
        val fangye = TaiwanSouthLinkSpec.FANGYE
        return SouthLinkTimetableSummary(
            trains = runs.size,
            eastbound = runs.count { direction(of = it) == SouthLinkDirection.EASTBOUND },
            westbound = runs.count { direction(of = it) == SouthLinkDirection.WESTBOUND },
            throughFangye = runs.count { run -> run.stops.any { it.name == fangye } },
            fangyeStops = runs.count { run -> run.stops.any { it.name == fangye && it.stop } },
            firstDepartureSec = runs.mapNotNull { it.stops.firstOrNull()?.depSec }.minOrNull(),
            lastArrivalSec = runs.mapNotNull { it.stops.lastOrNull()?.arrSec }.maxOrNull(),
        )
    }
}
