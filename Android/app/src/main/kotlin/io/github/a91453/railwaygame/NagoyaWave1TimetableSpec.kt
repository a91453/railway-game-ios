package io.github.a91453.railwaygame

import kotlin.math.abs

/*
 * Decision 2115: the Android 1:1 copy of iOS's decision 1483
 * (`Sources/GamePresentation/NagoyaWave1TimetableSpec.swift`), itself held to
 * `tools/nagoya-map/nagoya_wave1_timetable_spec.json`: the operating plan of the
 * seven Nagoya Wave 1 lines of [NagoyaWave1WiringSpec], each line's service
 * patterns at the peak, the off-peak standard hour and late at night, the Meijo
 * Line run both ways round its loop, the μSKY airport express, the walking
 * buffers inside the nine interchanges and to the Tokaido Shinkansen, and the
 * consists each line needs.
 *
 * Trains an hour at the peak and off it are the contract's (decision 1405);
 * late-night trains, planning speeds, turnarounds and walking times are decision
 * 1483's game defaults; what the public sources do not give is in
 * [NagoyaWave1TimetableSpec.pendingItems], never guessed. Data and checks only:
 * nothing here runs a train, sells a line or touches a save, and no screen reads
 * it yet. Results are whole seconds, worked out in 64 bits as Swift's `Int`; one
 * that does not fit an `Int` throws [ArithmeticException] and never wraps.
 *
 * Change iOS first: `NagoyaWave1TimetableSpecTest` reads the Swift source and the
 * JSON field by field.
 */

// region Types

/** The three periods a line's service is planned for. */
internal enum class NagoyaWave1ServicePeriod(val rawValue: String) {
    PEAK("peak"),
    OFFPEAK("offpeak"),
    LATE_NIGHT("lateNight"),
}

/**
 * The Meijo Line's two ways round. [CLOCKWISE] runs in rising station numbers
 * (Kanayama, Sakae, Ozone, Motoyama, Aratamabashi, Kanayama).
 *
 * [nameJA] is the operator's name for the direction; which name goes with rising
 * numbers is still pending (`meijoLoop|directionNames`).
 */
internal enum class NagoyaWave1LoopDirection(val rawValue: String, val nameJA: String) {
    CLOCKWISE("clockwise", "右回り"),
    COUNTER_CLOCKWISE("counterClockwise", "左回り"),
}

/**
 * One kind of train on a line: where it calls, how often, how long it takes end
 * to end and what it runs with.
 */
internal data class NagoyaWave1ServicePattern(
    /** `<line>|<slug>`. */
    val id: String,
    /** One of the line's `gameServices`. */
    val gameService: String,
    /** The stations every train of the pattern calls at, in line order. */
    val stops: List<String>,
    /** Stations only some of its trains call at (pending the official list). */
    val partialStops: List<String>,
    /** Trains an hour; `null` where the public sources give only the line's total. */
    val peakTph: Int?,
    val offpeakTph: Int?,
    val lateNightTph: Int?,
    /** End to end (one lap for the loop). */
    val oneWaySeconds: Int,
    /**
     * The planning speed [oneWaySeconds] comes from; `null` when the run time is
     * the contract's own (μSKY's 28 minutes).
     */
    val planningSpeedKmh: Int?,
    /** The contract's rolling-stock series and its longest formation. */
    val series: String,
    val cars: Int,
    /** The 3D model key reserved for Wave 1; no model is in the game yet. */
    val modelKey: String,
) {
    val lineID: String get() = id.split('|').firstOrNull { it.isNotEmpty() } ?: id

    /** Every station a train of the pattern may call at. */
    val served: Set<String> get() = stops.toSet() + partialStops

    fun tph(period: NagoyaWave1ServicePeriod): Int? = when (period) {
        NagoyaWave1ServicePeriod.PEAK -> peakTph
        NagoyaWave1ServicePeriod.OFFPEAK -> offpeakTph
        NagoyaWave1ServicePeriod.LATE_NIGHT -> lateNightTph
    }
}

/**
 * A faster pattern that passes a slower one somewhere on the line; where is
 * pending.
 */
internal data class NagoyaWave1Overtake(val faster: String, val slower: String)

/** A Wave 1 line's operating plan. */
internal data class NagoyaWave1LineOperations(
    val id: String,
    /** The contract's figures (decision 1405). */
    val peakTph: Int,
    val peakHeadwayMin: Double,
    val offpeakTph: Int,
    val offpeakHeadwayMin: Double,
    /** `ceil(offpeakTph / 2)`, a game default. */
    val lateNightTph: Int,
    /** Whether the off-peak figure or its split has more than one source. */
    val offpeakVerified: Boolean,
    /** At each terminus; at Kanayama once a lap for the loop. */
    val minTurnaroundSeconds: Int,
    val patterns: List<NagoyaWave1ServicePattern>,
    val overtakes: List<NagoyaWave1Overtake>,
) {
    fun tph(period: NagoyaWave1ServicePeriod): Int = when (period) {
        NagoyaWave1ServicePeriod.PEAK -> peakTph
        NagoyaWave1ServicePeriod.OFFPEAK -> offpeakTph
        NagoyaWave1ServicePeriod.LATE_NIGHT -> lateNightTph
    }

    /** The pattern with the longest run, which the line's fleet is sized on. */
    val slowestPattern: NagoyaWave1ServicePattern? get() = patterns.maxByOrNull { it.oneWaySeconds }
}

/** The Meijo Line round its loop both ways. */
internal data class NagoyaWave1LoopOperations(
    val lineID: String,
    /** Where both directions' departures are timed: where the loop closes. */
    val referenceStation: String,
    /** The contract's loop order, back to the reference station. */
    val clockwise: List<String>,
    /** The same reversed. */
    val counterClockwise: List<String>,
    /** The least time between a train each way at the reference station. */
    val antiSimultaneousGuardSeconds: Int,
    /** The Meiko Line's through running is left for later (decision 1405). */
    val meikoThroughRunningInWave1: Boolean,
) {
    fun order(direction: NagoyaWave1LoopDirection): List<String> =
        if (direction == NagoyaWave1LoopDirection.CLOCKWISE) clockwise else counterClockwise
}

/** The μSKY from Meitetsu Nagoya to Chubu Centrair. */
internal data class NagoyaWave1AirportExpress(
    val lineID: String,
    val pattern: String,
    val origin: String,
    val railStation: String,
    val airportIATA: String,
    /** The line's other patterns, each of which serves more stations. */
    val strictSubsetOf: List<String>,
)

/** A walk between two members of an interchange, the same both ways. */
internal data class NagoyaWave1TransferPair(val a: String, val b: String, val walkSeconds: Int) {
    fun joins(x: String, y: String): Boolean = (a == x && b == y) || (a == y && b == x)
}

/** A walk from a member to something outside Wave 1. */
internal data class NagoyaWave1ExternalTransfer(
    val member: String,
    val target: String,
    /** `null` while pending. */
    val walkSeconds: Int?,
    val inWave1: Boolean,
)

/** The walks of one of the nine interchanges. */
internal data class NagoyaWave1HubTransfers(
    val hub: String,
    val pairs: List<NagoyaWave1TransferPair>,
    val external: List<NagoyaWave1ExternalTransfer>,
)

/** A Tokaido Shinkansen service and the Wave 1 interchanges it calls at. */
internal data class NagoyaWave1ShinkansenService(val name: String, val stopsAt: List<String>, val partialStopsAt: List<String>)

/**
 * The Tokaido Shinkansen as Wave 1 sees it: outside the wave, met at two
 * interchanges, leaving the region through two border portals.
 */
internal data class NagoyaWave1ShinkansenLink(
    val system: String,
    val inWave1: Boolean,
    val portals: List<String>,
    val services: List<NagoyaWave1ShinkansenService>,
)

/** Something the public sources do not give, left open on purpose. */
internal data class NagoyaWave1TimetablePendingItem(val scope: String, val field: String)

/**
 * The whole plan, in the JSON's shape (the JSON's notes and derived tables are
 * left out; the tests recompute them).
 */
internal data class NagoyaWave1Timetable(
    val version: Int,
    val decision: Int,
    val minTurnaroundFloorSeconds: Int,
    val lines: List<NagoyaWave1LineOperations>,
    val meijoLoop: NagoyaWave1LoopOperations,
    val airportExpress: NagoyaWave1AirportExpress,
    val transfers: List<NagoyaWave1HubTransfers>,
    val shinkansen: NagoyaWave1ShinkansenLink,
    val pendingItems: List<NagoyaWave1TimetablePendingItem>,
)

/** What [NagoyaWave1TimetableSpec.problems] finds wrong. */
internal sealed interface NagoyaWave1TimetableProblem {
    data class Header(val field: String) : NagoyaWave1TimetableProblem
    data object LineSet : NagoyaWave1TimetableProblem
    data class Period(val at: String) : NagoyaWave1TimetableProblem
    data class Stop(val at: String) : NagoyaWave1TimetableProblem
    data class Termini(val pattern: String) : NagoyaWave1TimetableProblem
    data class PatternSet(val line: String) : NagoyaWave1TimetableProblem
    data class Tph(val at: String) : NagoyaWave1TimetableProblem
    data class OneWay(val pattern: String) : NagoyaWave1TimetableProblem
    data class Stock(val pattern: String) : NagoyaWave1TimetableProblem
    data class Turnaround(val line: String) : NagoyaWave1TimetableProblem
    data class Overtake(val pair: String) : NagoyaWave1TimetableProblem
    data class Loop(val what: String) : NagoyaWave1TimetableProblem
    data class LoopGuard(val what: String) : NagoyaWave1TimetableProblem
    data class Airport(val what: String) : NagoyaWave1TimetableProblem
    data class Hub(val hub: String) : NagoyaWave1TimetableProblem
    data class Transfer(val at: String) : NagoyaWave1TimetableProblem
    data class Portal(val what: String) : NagoyaWave1TimetableProblem
    data object Pending : NagoyaWave1TimetableProblem
}

// endregion

internal object NagoyaWave1TimetableSpec {
    const val DECISION = 1483
    const val MIN_TURNAROUND_FLOOR_SECONDS = 120
    const val MIN_WALK_SECONDS = 60
    const val HEADWAY_TOLERANCE_MIN = 0.15
    const val SHINKANSEN_SYSTEM = "tokaidoshinkansen"
    val portalIDs = listOf("portal-tokaido-central", "portal-tokaido-east")
    val shinkansenServices = listOf("のぞみ", "ひかり", "こだま")
    const val MODEL_KEY_PREFIX = "nagoya-wave1/"

    // region Lines

    val meitetsuTA = NagoyaWave1LineOperations(
        id = "meitetsu:TA", peakTph = 17, peakHeadwayMin = 3.5, offpeakTph = 8, offpeakHeadwayMin = 7.5, lateNightTph = 4, offpeakVerified = true, minTurnaroundSeconds = 300,
        patterns = listOf(
            NagoyaWave1ServicePattern(id = "meitetsu:TA|musky", gameService = "μSKY", stops = listOf("NH36", "NH34", "NH33", "TA24"), partialStops = listOf("TA09", "TA22"),
                peakTph = null, offpeakTph = 2, lateNightTph = 0, oneWaySeconds = 1680, planningSpeedKmh = null, series = "2000系 ミュースカイ", cars = 8, modelKey = "nagoya-wave1/meitetsu-2000-musky"),
            NagoyaWave1ServicePattern(id = "meitetsu:TA|ltdexp", gameService = "特急", stops = listOf("NH36", "NH34", "NH33", "TA09", "TA22", "TA24"), partialStops = listOf("TA10", "TA12", "TA16", "TA23"),
                peakTph = null, offpeakTph = 2, lateNightTph = 0, oneWaySeconds = 2193, planningSpeedKmh = 55, series = "2200系", cars = 8, modelKey = "nagoya-wave1/meitetsu-2200"),
            NagoyaWave1ServicePattern(id = "meitetsu:TA|local", gameService = "普通", stops = listOf("NH36", "NH34", "NH33", "TA03", "TA07", "TA09", "TA10", "TA12", "TA16", "TA22", "TA23", "TA24"), partialStops = emptyList(),
                peakTph = null, offpeakTph = 4, lateNightTph = 4, oneWaySeconds = 3015, planningSpeedKmh = 40, series = "3300系等一般車", cars = 6, modelKey = "nagoya-wave1/meitetsu-3300-general"),
        ),
        overtakes = listOf(NagoyaWave1Overtake(faster = "meitetsu:TA|musky", slower = "meitetsu:TA|ltdexp"), NagoyaWave1Overtake(faster = "meitetsu:TA|musky", slower = "meitetsu:TA|local"), NagoyaWave1Overtake(faster = "meitetsu:TA|ltdexp", slower = "meitetsu:TA|local")),
    )

    val tokaido = NagoyaWave1LineOperations(
        id = "jrcentral:CA", peakTph = 15, peakHeadwayMin = 4.0, offpeakTph = 8, offpeakHeadwayMin = 7.5, lateNightTph = 4, offpeakVerified = true, minTurnaroundSeconds = 300,
        patterns = listOf(
            NagoyaWave1ServicePattern(id = "jrcentral:CA|newrapid", gameService = "新快速", stops = listOf("CA42", "CA47", "CA52", "CA54", "CA58", "CA60", "CA66", "CA68", "CA72", "CA74"), partialStops = listOf("CA71"),
                peakTph = null, offpeakTph = 4, lateNightTph = 0, oneWaySeconds = 5282, planningSpeedKmh = 70, series = "313系 5000番台", cars = 8, modelKey = "nagoya-wave1/jrc-313-5000"),
            NagoyaWave1ServicePattern(id = "jrcentral:CA|local", gameService = "普通", stops = listOf("CA42", "CA47", "CA52", "CA54", "CA58", "CA60", "CA61", "CA66", "CA68", "CA71", "CA72", "CA74"), partialStops = emptyList(),
                peakTph = null, offpeakTph = 4, lateNightTph = 4, oneWaySeconds = 8216, planningSpeedKmh = 45, series = "313系 0番台", cars = 4, modelKey = "nagoya-wave1/jrc-313-0"),
        ),
        overtakes = listOf(NagoyaWave1Overtake(faster = "jrcentral:CA|newrapid", slower = "jrcentral:CA|local")),
    )

    val chuo = NagoyaWave1LineOperations(
        id = "jrcentral:CF", peakTph = 14, peakHeadwayMin = 4.3, offpeakTph = 6, offpeakHeadwayMin = 10.0, lateNightTph = 3, offpeakVerified = true, minTurnaroundSeconds = 240,
        patterns = listOf(
            NagoyaWave1ServicePattern(id = "jrcentral:CF|sectrapid", gameService = "區間快速", stops = listOf("CF00", "CF01", "CF03", "CF04", "CF06", "CF07", "CF09", "CF12"), partialStops = listOf("CF02", "CF05", "CF08"),
                peakTph = null, offpeakTph = 3, lateNightTph = 0, oneWaySeconds = 2896, planningSpeedKmh = 45, series = "315系 0番台", cars = 8, modelKey = "nagoya-wave1/jrc-315-0"),
            NagoyaWave1ServicePattern(id = "jrcentral:CF|local", gameService = "普通", stops = listOf("CF00", "CF01", "CF02", "CF03", "CF04", "CF05", "CF06", "CF07", "CF08", "CF09", "CF12"), partialStops = emptyList(),
                peakTph = null, offpeakTph = 3, lateNightTph = 3, oneWaySeconds = 3430, planningSpeedKmh = 38, series = "315系 0番台", cars = 8, modelKey = "nagoya-wave1/jrc-315-0"),
        ),
        overtakes = listOf(NagoyaWave1Overtake(faster = "jrcentral:CF|sectrapid", slower = "jrcentral:CF|local")),
    )

    val kintetsuNagoya = NagoyaWave1LineOperations(
        id = "kintetsu:E", peakTph = 18, peakHeadwayMin = 3.3, offpeakTph = 8, offpeakHeadwayMin = 7.5, lateNightTph = 4, offpeakVerified = false, minTurnaroundSeconds = 300,
        patterns = listOf(
            NagoyaWave1ServicePattern(id = "kintetsu:E|express", gameService = "急行", stops = listOf("E01", "E08", "E11", "E13", "E17", "E21", "E31", "E39"), partialStops = listOf("E24", "E29", "E38"),
                peakTph = null, offpeakTph = 3, lateNightTph = 0, oneWaySeconds = 4353, planningSpeedKmh = 55, series = "5200系", cars = 4, modelKey = "nagoya-wave1/kintetsu-5200"),
            NagoyaWave1ServicePattern(id = "kintetsu:E|local", gameService = "普通", stops = listOf("E01", "E08", "E11", "E13", "E17", "E21", "E24", "E29", "E31", "E38", "E39"), partialStops = emptyList(),
                peakTph = null, offpeakTph = 5, lateNightTph = 4, oneWaySeconds = 5985, planningSpeedKmh = 40, series = "1000、1010、1201、1230系群、9000系等", cars = 3, modelKey = "nagoya-wave1/kintetsu-1000-group"),
        ),
        overtakes = listOf(NagoyaWave1Overtake(faster = "kintetsu:E|express", slower = "kintetsu:E|local")),
    )

    val higashiyama = NagoyaWave1LineOperations(
        id = "nagoyasubway:H", peakTph = 20, peakHeadwayMin = 3.0, offpeakTph = 10, offpeakHeadwayMin = 6.0, lateNightTph = 5, offpeakVerified = false, minTurnaroundSeconds = 180,
        patterns = listOf(
            NagoyaWave1ServicePattern(id = "nagoyasubway:H|local", gameService = "普通", stops = listOf("H01", "H03", "H04", "H08", "H09", "H10", "H12", "H13", "H14", "H16", "H17", "H18", "H20", "H22"), partialStops = emptyList(),
                peakTph = 20, offpeakTph = 10, lateNightTph = 5, oneWaySeconds = 2318, planningSpeedKmh = 32, series = "N1000形", cars = 6, modelKey = "nagoya-wave1/nagoya-subway-n1000"),
        ),
        overtakes = emptyList(),
    )

    val meijo = NagoyaWave1LineOperations(
        id = "nagoyasubway:M", peakTph = 19, peakHeadwayMin = 3.2, offpeakTph = 6, offpeakHeadwayMin = 10.0, lateNightTph = 3, offpeakVerified = false, minTurnaroundSeconds = 120,
        patterns = listOf(
            NagoyaWave1ServicePattern(id = "nagoyasubway:M|loop", gameService = "普通（雙向環狀）", stops = listOf("M01", "M03", "M05", "M06", "M07", "M11", "M12", "M13", "M17", "M18", "M20", "M23"), partialStops = emptyList(),
                peakTph = 19, offpeakTph = 6, lateNightTph = 3, oneWaySeconds = 2970, planningSpeedKmh = 32, series = "2000形", cars = 6, modelKey = "nagoya-wave1/nagoya-subway-2000"),
        ),
        overtakes = emptyList(),
    )

    val aonami = NagoyaWave1LineOperations(
        id = "aonami:AN", peakTph = 6, peakHeadwayMin = 10.0, offpeakTph = 4, offpeakHeadwayMin = 15.0, lateNightTph = 2, offpeakVerified = true, minTurnaroundSeconds = 180,
        patterns = listOf(
            NagoyaWave1ServicePattern(id = "aonami:AN|local", gameService = "普通", stops = listOf("AN01", "AN02", "AN04", "AN06", "AN07", "AN08", "AN09", "AN11"), partialStops = emptyList(),
                peakTph = 6, offpeakTph = 4, lateNightTph = 2, oneWaySeconds = 1440, planningSpeedKmh = 38, series = "1000形", cars = 4, modelKey = "nagoya-wave1/aonami-1000"),
        ),
        overtakes = emptyList(),
    )

    /** The seven lines in the contract's order. */
    val lines: List<NagoyaWave1LineOperations> = listOf(meitetsuTA, tokaido, chuo, kintetsuNagoya, higashiyama, meijo, aonami)

    // endregion

    // region Meijo loop, airport, transfers

    val meijoLoop = NagoyaWave1LoopOperations(
        lineID = "nagoyasubway:M", referenceStation = "M01",
        clockwise = NagoyaWave1WiringSpec.meijo.loopOrder,
        counterClockwise = NagoyaWave1WiringSpec.meijo.loopOrder.reversed(),
        antiSimultaneousGuardSeconds = 60, meikoThroughRunningInWave1 = false,
    )

    val airportExpress = NagoyaWave1AirportExpress(
        lineID = "meitetsu:TA", pattern = "meitetsu:TA|musky", origin = "NH36", railStation = "TA24", airportIATA = "NGO",
        strictSubsetOf = listOf("meitetsu:TA|ltdexp", "meitetsu:TA|local"),
    )

    /**
     * The nine interchanges in the contract's order; a pair on one line (none) or
     * a hub with one member has no walk.
     */
    val transfers: List<NagoyaWave1HubTransfers> = listOf(
        NagoyaWave1HubTransfers(
            hub = "nagoya",
            pairs = listOf(
                NagoyaWave1TransferPair("CA68", "CF00", walkSeconds = 120),
                NagoyaWave1TransferPair("CA68", "H08", walkSeconds = 300),
                NagoyaWave1TransferPair("CA68", "AN01", walkSeconds = 240),
                NagoyaWave1TransferPair("CA68", "NH36", walkSeconds = 300),
                NagoyaWave1TransferPair("CA68", "E01", walkSeconds = 300),
                NagoyaWave1TransferPair("CF00", "H08", walkSeconds = 300),
                NagoyaWave1TransferPair("CF00", "AN01", walkSeconds = 240),
                NagoyaWave1TransferPair("CF00", "NH36", walkSeconds = 300),
                NagoyaWave1TransferPair("CF00", "E01", walkSeconds = 300),
                NagoyaWave1TransferPair("H08", "AN01", walkSeconds = 420),
                NagoyaWave1TransferPair("H08", "NH36", walkSeconds = 300),
                NagoyaWave1TransferPair("H08", "E01", walkSeconds = 300),
                NagoyaWave1TransferPair("AN01", "NH36", walkSeconds = 420),
                NagoyaWave1TransferPair("AN01", "E01", walkSeconds = 420),
                NagoyaWave1TransferPair("NH36", "E01", walkSeconds = 240),
            ),
            external = listOf(
                NagoyaWave1ExternalTransfer(member = "CA68", target = "tokaidoshinkansen", walkSeconds = 180, inWave1 = false),
                NagoyaWave1ExternalTransfer(member = "CF00", target = "tokaidoshinkansen", walkSeconds = 180, inWave1 = false),
                NagoyaWave1ExternalTransfer(member = "H08", target = "tokaidoshinkansen", walkSeconds = 360, inWave1 = false),
                NagoyaWave1ExternalTransfer(member = "AN01", target = "tokaidoshinkansen", walkSeconds = 300, inWave1 = false),
                NagoyaWave1ExternalTransfer(member = "NH36", target = "tokaidoshinkansen", walkSeconds = 420, inWave1 = false),
                NagoyaWave1ExternalTransfer(member = "E01", target = "tokaidoshinkansen", walkSeconds = 420, inWave1 = false),
            ),
        ),
        NagoyaWave1HubTransfers(
            hub = "kanayama",
            pairs = listOf(
                NagoyaWave1TransferPair("NH34", "CA66", walkSeconds = 180),
                NagoyaWave1TransferPair("NH34", "CF01", walkSeconds = 180),
                NagoyaWave1TransferPair("NH34", "M01", walkSeconds = 240),
                NagoyaWave1TransferPair("CA66", "CF01", walkSeconds = 120),
                NagoyaWave1TransferPair("CA66", "M01", walkSeconds = 240),
                NagoyaWave1TransferPair("CF01", "M01", walkSeconds = 240),
            ),
            external = emptyList(),
        ),
        NagoyaWave1HubTransfers(
            hub = "sakae",
            pairs = listOf(
                NagoyaWave1TransferPair("H10", "M05", walkSeconds = 180),
            ),
            external = emptyList(),
        ),
        NagoyaWave1HubTransfers(
            hub = "ozone",
            pairs = listOf(
                NagoyaWave1TransferPair("CF04", "M12", walkSeconds = 240),
            ),
            external = emptyList(),
        ),
        NagoyaWave1HubTransfers(
            hub = "chikusa",
            pairs = listOf(
                NagoyaWave1TransferPair("CF03", "H12", walkSeconds = 180),
            ),
            external = emptyList(),
        ),
        NagoyaWave1HubTransfers(
            hub = "motoyama",
            pairs = listOf(
                NagoyaWave1TransferPair("H16", "M17", walkSeconds = 180),
            ),
            external = emptyList(),
        ),
        NagoyaWave1HubTransfers(
            hub = "chubu-airport",
            pairs = emptyList(),
            external = listOf(
                NagoyaWave1ExternalTransfer(member = "TA24", target = "airport:NGO", walkSeconds = null, inWave1 = false),
            ),
        ),
        NagoyaWave1HubTransfers(
            hub = "gifu",
            pairs = emptyList(),
            external = listOf(
                NagoyaWave1ExternalTransfer(member = "CA74", target = "outside:meitetsu-gifu", walkSeconds = null, inWave1 = false),
            ),
        ),
        NagoyaWave1HubTransfers(
            hub = "toyohashi",
            pairs = emptyList(),
            external = listOf(
                NagoyaWave1ExternalTransfer(member = "CA42", target = "tokaidoshinkansen", walkSeconds = 180, inWave1 = false),
            ),
        ),
    )

    val shinkansen = NagoyaWave1ShinkansenLink(
        system = "tokaidoshinkansen", inWave1 = false, portals = listOf("portal-tokaido-central", "portal-tokaido-east"),
        services = listOf(
            NagoyaWave1ShinkansenService(name = "のぞみ", stopsAt = listOf("nagoya"), partialStopsAt = emptyList()),
            NagoyaWave1ShinkansenService(name = "ひかり", stopsAt = listOf("nagoya"), partialStopsAt = listOf("toyohashi")),
            NagoyaWave1ShinkansenService(name = "こだま", stopsAt = listOf("nagoya", "toyohashi"), partialStopsAt = emptyList()),
        ),
    )

    /** The pending ledger, as [requiredPendingItems] derives it. */
    val pendingItems: List<NagoyaWave1TimetablePendingItem> = listOf(
        NagoyaWave1TimetablePendingItem("timetable", "departureSecondsByStation"),
        NagoyaWave1TimetablePendingItem("patterns", "oneWaySeconds"),
        NagoyaWave1TimetablePendingItem("transfers", "walkSeconds"),
        NagoyaWave1TimetablePendingItem("meitetsu:TA", "peakTph.split"),
        NagoyaWave1TimetablePendingItem("meitetsu:TA", "lateNightTph"),
        NagoyaWave1TimetablePendingItem("meitetsu:TA", "nightStabling.depot"),
        NagoyaWave1TimetablePendingItem("meitetsu:TA", "modelKeys"),
        NagoyaWave1TimetablePendingItem("meitetsu:TA|musky", "partialStops"),
        NagoyaWave1TimetablePendingItem("meitetsu:TA|ltdexp", "partialStops"),
        NagoyaWave1TimetablePendingItem("meitetsu:TA|musky>meitetsu:TA|ltdexp", "atStations"),
        NagoyaWave1TimetablePendingItem("meitetsu:TA|musky>meitetsu:TA|local", "atStations"),
        NagoyaWave1TimetablePendingItem("meitetsu:TA|ltdexp>meitetsu:TA|local", "atStations"),
        NagoyaWave1TimetablePendingItem("jrcentral:CA", "peakTph.split"),
        NagoyaWave1TimetablePendingItem("jrcentral:CA", "lateNightTph"),
        NagoyaWave1TimetablePendingItem("jrcentral:CA", "nightStabling.depot"),
        NagoyaWave1TimetablePendingItem("jrcentral:CA", "modelKeys"),
        NagoyaWave1TimetablePendingItem("jrcentral:CA|newrapid", "partialStops"),
        NagoyaWave1TimetablePendingItem("jrcentral:CA|newrapid>jrcentral:CA|local", "atStations"),
        NagoyaWave1TimetablePendingItem("jrcentral:CF", "peakTph.split"),
        NagoyaWave1TimetablePendingItem("jrcentral:CF", "lateNightTph"),
        NagoyaWave1TimetablePendingItem("jrcentral:CF", "nightStabling.depot"),
        NagoyaWave1TimetablePendingItem("jrcentral:CF", "modelKeys"),
        NagoyaWave1TimetablePendingItem("jrcentral:CF|sectrapid", "partialStops"),
        NagoyaWave1TimetablePendingItem("jrcentral:CF|sectrapid>jrcentral:CF|local", "atStations"),
        NagoyaWave1TimetablePendingItem("kintetsu:E", "peakTph.split"),
        NagoyaWave1TimetablePendingItem("kintetsu:E", "offpeakTph"),
        NagoyaWave1TimetablePendingItem("kintetsu:E", "lateNightTph"),
        NagoyaWave1TimetablePendingItem("kintetsu:E", "nightStabling.depot"),
        NagoyaWave1TimetablePendingItem("kintetsu:E", "modelKeys"),
        NagoyaWave1TimetablePendingItem("kintetsu:E|express", "partialStops"),
        NagoyaWave1TimetablePendingItem("kintetsu:E|express>kintetsu:E|local", "atStations"),
        NagoyaWave1TimetablePendingItem("nagoyasubway:H", "offpeakTph"),
        NagoyaWave1TimetablePendingItem("nagoyasubway:H", "lateNightTph"),
        NagoyaWave1TimetablePendingItem("nagoyasubway:H", "nightStabling.depot"),
        NagoyaWave1TimetablePendingItem("nagoyasubway:H", "modelKeys"),
        NagoyaWave1TimetablePendingItem("nagoyasubway:M", "offpeakTph"),
        NagoyaWave1TimetablePendingItem("nagoyasubway:M", "lateNightTph"),
        NagoyaWave1TimetablePendingItem("nagoyasubway:M", "nightStabling.depot"),
        NagoyaWave1TimetablePendingItem("nagoyasubway:M", "modelKeys"),
        NagoyaWave1TimetablePendingItem("aonami:AN", "lateNightTph"),
        NagoyaWave1TimetablePendingItem("aonami:AN", "nightStabling.depot"),
        NagoyaWave1TimetablePendingItem("aonami:AN", "modelKeys"),
        NagoyaWave1TimetablePendingItem("meijoLoop", "directionNames"),
        NagoyaWave1TimetablePendingItem("meijoLoop", "counterClockwiseTph"),
        NagoyaWave1TimetablePendingItem("airportExpress", "flightBankWindows"),
        NagoyaWave1TimetablePendingItem("chubu-airport|airport:NGO", "walkSeconds"),
        NagoyaWave1TimetablePendingItem("gifu|outside:meitetsu-gifu", "walkSeconds"),
        NagoyaWave1TimetablePendingItem("shinkansen", "connectionWindows"),
    )

    val timetable = NagoyaWave1Timetable(
        version = 1, decision = DECISION, minTurnaroundFloorSeconds = MIN_TURNAROUND_FLOOR_SECONDS, lines = lines,
        meijoLoop = meijoLoop, airportExpress = airportExpress, transfers = transfers, shinkansen = shinkansen,
        pendingItems = pendingItems,
    )

    // endregion

    // region Arithmetic

    /** `ceil(a / b)` for `a >= 0`, `b > 0`, on whole numbers. */
    fun ceilDiv(a: Long, b: Long): Long = Math.addExact(a, b - 1) / b

    /** `ceil(round(lengthKm × 1000) × 3600 / (planningSpeedKmh × 1000))`. */
    fun oneWaySeconds(lengthKm: Double, planningSpeedKmh: Int): Int =
        Math.toIntExact(ceilDiv(Math.multiplyExact(Math.round(lengthKm * 1_000), 3_600L), planningSpeedKmh * 1_000L))

    fun lateNightTph(offpeakTph: Int): Int = Math.toIntExact(ceilDiv(offpeakTph.toLong(), 2))

    /**
     * [tph] departures in seconds past the hour, the i-th at
     * `phaseSeconds + i × 3600 / tph` (whole-number division).
     */
    fun evenDepartures(tph: Int, phaseSeconds: Int = 0): List<Int> =
        if (tph > 0) List(tph) { Math.addExact(phaseSeconds, (it * 3_600L / tph).toInt()) } else emptyList()

    /** How far the counter-clockwise trains are set after the clockwise ones. */
    fun loopPhaseSeconds(tph: Int): Int = if (tph > 0) (3_600L / (2L * tph)).toInt() else 0

    fun circularGapSeconds(a: Int, b: Int): Int {
        val d = (abs(a.toLong() - b) % 3_600).toInt()
        return minOf(d, 3_600 - d)
    }

    // endregion

    // region Queries

    fun lineOperations(id: String, timetable: NagoyaWave1Timetable = this.timetable): NagoyaWave1LineOperations? =
        timetable.lines.firstOrNull { it.id == id }

    /** The line's patterns, fastest first as listed; empty for a line not in Wave 1. */
    fun servicePatterns(lineID: String): List<NagoyaWave1ServicePattern> = lineOperations(lineID)?.patterns.orEmpty()

    private fun isLoop(lineID: String, timetable: NagoyaWave1Timetable): Boolean = timetable.meijoLoop.lineID == lineID

    private fun roundTrip(pattern: NagoyaWave1ServicePattern, turnaround: Int, loop: Boolean): Int {
        val oneWay = pattern.oneWaySeconds.toLong() + turnaround
        return Math.toIntExact(if (loop) oneWay else 2 * oneWay)
    }

    private fun consists(roundTripSeconds: Int, tph: Int, loop: Boolean): Int =
        Math.toIntExact((if (loop) 2 else 1) * ceilDiv(roundTripSeconds.toLong() * tph, 3_600))

    /**
     * Both ends with their turnarounds; one lap with Kanayama's recovery for the
     * loop.
     */
    fun roundTripSeconds(pattern: NagoyaWave1ServicePattern, timetable: NagoyaWave1Timetable = this.timetable): Int? {
        val line = lineOperations(pattern.lineID, timetable) ?: return null
        return roundTrip(pattern, line.minTurnaroundSeconds, isLoop(line.id, timetable))
    }

    /**
     * `ceil(roundTripSeconds × tph / 3600)`, both directions for the loop; `null`
     * where the pattern's trains an hour are pending.
     */
    fun requiredActiveConsists(pattern: NagoyaWave1ServicePattern, period: NagoyaWave1ServicePeriod): Int? {
        val tph = pattern.tph(period) ?: return null
        val trip = roundTripSeconds(pattern) ?: return null
        return consists(trip, tph, isLoop(pattern.lineID, timetable))
    }

    /**
     * The line's upper bound: its slowest pattern's round trip at the line's
     * trains an hour.
     */
    fun fleet(lineID: String, period: NagoyaWave1ServicePeriod, timetable: NagoyaWave1Timetable = this.timetable): Int? {
        val line = lineOperations(lineID, timetable) ?: return null
        val slowest = line.slowestPattern ?: return null
        val loop = isLoop(lineID, timetable)
        return consists(roundTrip(slowest, line.minTurnaroundSeconds, loop), line.tph(period), loop)
    }

    /** Every train out at the peak is stabled overnight. */
    fun nightStablingConsists(lineID: String): Int? = fleet(lineID, NagoyaWave1ServicePeriod.PEAK)

    /**
     * The line's even departures in the period, from its first terminus (the
     * clockwise ones for the loop).
     */
    fun departureTemplate(lineID: String, period: NagoyaWave1ServicePeriod): List<Int> =
        lineOperations(lineID)?.let { evenDepartures(it.tph(period)) }.orEmpty()

    /**
     * The Meijo Line's departures from Kanayama (M01) in the period, in seconds
     * past the hour (the minute is the value / 60).
     */
    fun loopDispatchSchedule(direction: NagoyaWave1LoopDirection, period: NagoyaWave1ServicePeriod): List<Int> {
        val tph = lineOperations(meijoLoop.lineID)?.tph(period) ?: return emptyList()
        return evenDepartures(tph, phaseSeconds = if (direction == NagoyaWave1LoopDirection.CLOCKWISE) 0 else loopPhaseSeconds(tph))
    }

    /** The least time between a train each way at Kanayama in the period. */
    fun closestLoopDepartureGapSeconds(period: NagoyaWave1ServicePeriod): Int = closestGapSeconds(
        loopDispatchSchedule(NagoyaWave1LoopDirection.CLOCKWISE, period),
        loopDispatchSchedule(NagoyaWave1LoopDirection.COUNTER_CLOCKWISE, period),
    ) ?: 3_600

    private fun closestGapSeconds(clockwise: List<Int>, counter: List<Int>): Int? =
        clockwise.flatMap { a -> counter.map { circularGapSeconds(a, it) } }.minOrNull()

    private fun lineOfStation(lines: List<NagoyaWave1Line>): Map<String, String> = buildMap {
        for (line in lines) for (station in line.stations) if (station.code !in this) put(station.code, line.id)
    }

    private val lineOfStation: Map<String, String> = lineOfStation(NagoyaWave1WiringSpec.lines)

    /**
     * The walk at [hub] from [fromLine]'s platforms to [toLine]'s, the same both
     * ways; [toLine] (or [fromLine]) may be the Tokaido Shinkansen. `null` for the
     * same line, a line not at the hub or a walk still pending.
     */
    fun transferBufferSeconds(hub: String, fromLine: String, toLine: String): Int? {
        if (fromLine == toLine) return null
        val interchange = NagoyaWave1Interchange.wave1.firstOrNull { it.id == hub } ?: return null
        val walks = transfers.firstOrNull { it.hub == hub } ?: return null
        fun member(line: String): String? = interchange.members.firstOrNull { lineOfStation[it] == line }
        if (fromLine == SHINKANSEN_SYSTEM || toLine == SHINKANSEN_SYSTEM) {
            val code = member(if (fromLine == SHINKANSEN_SYSTEM) toLine else fromLine) ?: return null
            return walks.external.firstOrNull { it.member == code && it.target == SHINKANSEN_SYSTEM }?.walkSeconds
        }
        val from = member(fromLine) ?: return null
        val to = member(toLine) ?: return null
        return walks.pairs.firstOrNull { it.joins(from, to) }?.walkSeconds
    }

    /**
     * The window to plan a connection in: from the walk to the walk plus one gap
     * of [toLine]'s trains in the period. `null` where either end is missing (the
     * Shinkansen's gap is outside Wave 1).
     */
    fun connectionWindow(hub: String, fromLine: String, toLine: String, period: NagoyaWave1ServicePeriod): IntRange? {
        val walk = transferBufferSeconds(hub, fromLine, toLine) ?: return null
        val tph = lineOperations(toLine)?.tph(period) ?: return null
        if (tph <= 0) return null
        return walk..(walk + ceilDiv(3_600, tph.toLong()).toInt())
    }

    // endregion

    // region Pending

    /** The ledger the data implies, in its order. */
    fun requiredPendingItems(timetable: NagoyaWave1Timetable): List<NagoyaWave1TimetablePendingItem> = buildList {
        fun item(scope: String, field: String) = add(NagoyaWave1TimetablePendingItem(scope, field))
        item("timetable", "departureSecondsByStation")
        item("patterns", "oneWaySeconds")
        item("transfers", "walkSeconds")
        for (line in timetable.lines) {
            if (line.patterns.any { it.peakTph == null }) item(line.id, "peakTph.split")
            if (!line.offpeakVerified) item(line.id, "offpeakTph")
            item(line.id, "lateNightTph")
            item(line.id, "nightStabling.depot")
            item(line.id, "modelKeys")
            for (pattern in line.patterns) if (pattern.partialStops.isNotEmpty()) item(pattern.id, "partialStops")
            for (overtake in line.overtakes) item("${overtake.faster}>${overtake.slower}", "atStations")
        }
        item("meijoLoop", "directionNames")
        item("meijoLoop", "counterClockwiseTph")
        item("airportExpress", "flightBankWindows")
        for (hub in timetable.transfers) {
            for (link in hub.external) if (link.walkSeconds == null) item("${hub.hub}|${link.target}", "walkSeconds")
        }
        item("shinkansen", "connectionWindows")
    }

    // endregion

    // region Checker

    /** The timetable against decision 1476's wiring spec. */
    fun validateAgainstWiringSpec(): List<NagoyaWave1TimetableProblem> = problems(timetable)

    fun problems(
        timetable: NagoyaWave1Timetable,
        lines: List<NagoyaWave1Line> = NagoyaWave1WiringSpec.lines,
        interchanges: List<NagoyaWave1Interchange> = NagoyaWave1Interchange.wave1,
        airport: NagoyaWave1Airport = NagoyaWave1Airport.chubuCentrair,
        portals: List<JapanCorridorBorderPortalSpec> = JapanCorridorBorderPortalCatalog.all,
    ): List<NagoyaWave1TimetableProblem> = buildList {
        if (timetable.version != 1 || timetable.decision != DECISION) add(NagoyaWave1TimetableProblem.Header("version"))
        if (timetable.minTurnaroundFloorSeconds != MIN_TURNAROUND_FLOOR_SECONDS) {
            add(NagoyaWave1TimetableProblem.Header("minTurnaroundFloorSeconds"))
        }
        if (timetable.lines.map { it.id } == lines.map { it.id }) {
            for ((operations, line) in timetable.lines.zip(lines)) addAll(lineProblems(operations, line, timetable, airport))
            addAll(loopProblems(timetable, lines))
            addAll(airportProblems(timetable, airport))
        } else {
            add(NagoyaWave1TimetableProblem.LineSet)
        }
        addAll(transferProblems(timetable, lines, interchanges))
        addAll(shinkansenProblems(timetable, portals))
        if (timetable.pendingItems != requiredPendingItems(timetable)) add(NagoyaWave1TimetableProblem.Pending)
    }.distinct()

    private fun <T> isStrictSubset(some: Set<T>, all: Set<T>): Boolean = some.size < all.size && all.containsAll(some)

    private fun lineProblems(
        operations: NagoyaWave1LineOperations,
        line: NagoyaWave1Line,
        timetable: NagoyaWave1Timetable,
        airport: NagoyaWave1Airport,
    ): List<NagoyaWave1TimetableProblem> = buildList {
        val id = line.id
        addAll(periodProblems(operations, line))

        // Patterns: one per game service, on the line's own stations, in order,
        // end to end.
        val services = operations.patterns.map { it.gameService }
        if (services.sorted() != line.gameServices.sorted() || services.toSet().size != services.size) {
            add(NagoyaWave1TimetableProblem.PatternSet(id))
        }
        val ids = operations.patterns.map { it.id }
        if (ids.toSet().size != ids.size || ids.any { !it.startsWith("$id|") }) add(NagoyaWave1TimetableProblem.PatternSet(id))
        for (pattern in operations.patterns) addAll(patternProblems(pattern, line, airport))
        for (period in NagoyaWave1ServicePeriod.entries) {
            val at = "$id|${period.rawValue}"
            val values = operations.patterns.map { it.tph(period) }
            if (values.size == 1 && values != listOf(operations.tph(period))) add(NagoyaWave1TimetableProblem.Tph(at))
            if (period != NagoyaWave1ServicePeriod.PEAK && values.any { it == null }) add(NagoyaWave1TimetableProblem.Tph(at))
            val known = values.filterNotNull()
            if (known.size == values.size && known.sumOf { it.toLong() } != operations.tph(period).toLong()) {
                add(NagoyaWave1TimetableProblem.Tph("$at|sum"))
            }
        }

        // Turnarounds of at least the floor.
        if (operations.minTurnaroundSeconds < timetable.minTurnaroundFloorSeconds ||
            operations.minTurnaroundSeconds < MIN_TURNAROUND_FLOOR_SECONDS
        ) {
            add(NagoyaWave1TimetableProblem.Turnaround(id))
        }

        // Overtakes: every station the faster always calls at is one the slower
        // may call at, not the other way round, and it is quicker.
        for (overtake in operations.overtakes) {
            val fast = operations.patterns.firstOrNull { it.id == overtake.faster }
            val slow = operations.patterns.firstOrNull { it.id == overtake.slower }
            if (fast == null || slow == null || !isStrictSubset(fast.stops.toSet(), slow.served) || fast.oneWaySeconds >= slow.oneWaySeconds) {
                add(NagoyaWave1TimetableProblem.Overtake("${overtake.faster}>${overtake.slower}"))
            }
        }
    }

    /**
     * Periods: the contract's figures, headways `60 / tph`, late night half the
     * off-peak, rounded up.
     */
    private fun periodProblems(operations: NagoyaWave1LineOperations, line: NagoyaWave1Line): List<NagoyaWave1TimetableProblem> = buildList {
        val id = line.id
        val service = line.service
        if (operations.peakTph != service.peakTph || operations.peakHeadwayMin != service.peakHeadwayMin) {
            add(NagoyaWave1TimetableProblem.Period("$id|peak"))
        }
        if (operations.offpeakTph != service.offpeakTph || operations.offpeakHeadwayMin != service.offpeakHeadwayMin) {
            add(NagoyaWave1TimetableProblem.Period("$id|offpeak"))
        }
        val headways = listOf(
            Triple(operations.peakTph, operations.peakHeadwayMin, "peak"),
            Triple(operations.offpeakTph, operations.offpeakHeadwayMin, "offpeak"),
        )
        for ((tph, minutes, name) in headways) {
            if (tph <= 0 || abs(60 / tph.toDouble() - minutes) > HEADWAY_TOLERANCE_MIN) {
                add(NagoyaWave1TimetableProblem.Period("$id|${name}Headway"))
            }
        }
        if (operations.offpeakTph <= 0 || operations.lateNightTph != lateNightTph(operations.offpeakTph)) {
            add(NagoyaWave1TimetableProblem.Period("$id|lateNight"))
        }
    }

    private fun patternProblems(
        pattern: NagoyaWave1ServicePattern,
        line: NagoyaWave1Line,
        airport: NagoyaWave1Airport,
    ): List<NagoyaWave1TimetableProblem> = buildList {
        val codes = line.stations.map { it.code }
        for (code in pattern.stops + pattern.partialStops) {
            if (code !in codes) add(NagoyaWave1TimetableProblem.Stop("${pattern.id}|$code"))
        }
        val positions = pattern.stops.map(codes::indexOf).filter { it >= 0 }
        if (positions != positions.sorted() || positions.toSet().size != positions.size) {
            add(NagoyaWave1TimetableProblem.Stop("${pattern.id}|order"))
        }
        if (pattern.stops.any { it in pattern.partialStops }) add(NagoyaWave1TimetableProblem.Stop("${pattern.id}|partial"))
        val endToEnd = when (val topology = line.topology) {
            is NagoyaWave1Topology.Loop -> pattern.stops == codes && pattern.partialStops.isEmpty()
            is NagoyaWave1Topology.Linear -> pattern.stops.isNotEmpty() && listOf(pattern.stops.first(), pattern.stops.last()) == topology.termini
        }
        if (!endToEnd) add(NagoyaWave1TimetableProblem.Termini(pattern.id))
        for (period in NagoyaWave1ServicePeriod.entries) {
            if ((pattern.tph(period) ?: 0) < 0) add(NagoyaWave1TimetableProblem.Tph("${pattern.id}|${period.rawValue}"))
        }
        val speed = pattern.planningSpeedKmh
        val runsToPlan = if (speed != null) {
            speed > 0 && pattern.oneWaySeconds == oneWaySeconds(line.lengthKm, speed)
        } else {
            pattern.oneWaySeconds == airport.fastestRailToMeitetsuNagoyaMin * 60
        }
        if (!runsToPlan) add(NagoyaWave1TimetableProblem.OneWay(pattern.id))
        if (line.rollingStock.firstOrNull { it.series == pattern.series }?.cars?.maxOrNull() != pattern.cars ||
            !pattern.modelKey.startsWith(MODEL_KEY_PREFIX)
        ) {
            add(NagoyaWave1TimetableProblem.Stock(pattern.id))
        }
    }

    private fun loopProblems(timetable: NagoyaWave1Timetable, wiring: List<NagoyaWave1Line>): List<NagoyaWave1TimetableProblem> {
        val loop = timetable.meijoLoop
        val line = wiring.firstOrNull { it.id == loop.lineID }
        val topology = line?.topology as? NagoyaWave1Topology.Loop
        val operations = timetable.lines.firstOrNull { it.id == loop.lineID }
        if (line == null || topology == null || operations == null || operations.patterns.size != 1) {
            return listOf(NagoyaWave1TimetableProblem.Loop("line"))
        }
        return buildList {
            if (loop.clockwise != line.loopOrder) add(NagoyaWave1TimetableProblem.Loop("clockwise"))
            if (loop.counterClockwise != line.loopOrder.reversed()) add(NagoyaWave1TimetableProblem.Loop("counterClockwise"))
            for (direction in NagoyaWave1LoopDirection.entries) {
                val ring = loop.order(direction)
                if (ring.firstOrNull() != topology.closesAt || ring.lastOrNull() != topology.closesAt) {
                    add(NagoyaWave1TimetableProblem.Loop("${direction.rawValue}|closed"))
                }
            }
            if (loop.referenceStation != topology.closesAt) add(NagoyaWave1TimetableProblem.Loop("referenceStation"))
            if (loop.meikoThroughRunningInWave1) add(NagoyaWave1TimetableProblem.Loop("meiko"))
            val guardSeconds = maxOf(loop.antiSimultaneousGuardSeconds, 60)
            if (loop.antiSimultaneousGuardSeconds < 60) add(NagoyaWave1TimetableProblem.LoopGuard("guard"))
            for (period in NagoyaWave1ServicePeriod.entries) {
                val tph = operations.tph(period)
                val gap = closestGapSeconds(evenDepartures(tph), evenDepartures(tph, phaseSeconds = loopPhaseSeconds(tph))) ?: 0
                if (gap < guardSeconds) add(NagoyaWave1TimetableProblem.LoopGuard(period.rawValue))
            }
        }
    }

    private fun airportProblems(timetable: NagoyaWave1Timetable, airport: NagoyaWave1Airport): List<NagoyaWave1TimetableProblem> {
        val express = timetable.airportExpress
        val line = timetable.lines.firstOrNull { it.id == express.lineID }
        val pattern = line?.patterns?.firstOrNull { it.id == express.pattern }
        if (express.lineID != airport.railLine || express.railStation != airport.railStation || express.airportIATA != airport.iata ||
            line == null || pattern == null
        ) {
            return listOf(NagoyaWave1TimetableProblem.Airport("line"))
        }
        return buildList {
            if (pattern.stops.firstOrNull() != express.origin || pattern.stops.lastOrNull() != express.railStation) {
                add(NagoyaWave1TimetableProblem.Airport("ends"))
            }
            if (pattern.oneWaySeconds != airport.fastestRailToMeitetsuNagoyaMin * 60) add(NagoyaWave1TimetableProblem.Airport("oneWay"))
            val others = line.patterns.filter { it.id != pattern.id }
            if (express.strictSubsetOf.sorted() != others.map { it.id }.sorted()) add(NagoyaWave1TimetableProblem.Airport("strictSubsetOf"))
            for (other in others) {
                if (!isStrictSubset(pattern.served, other.served)) add(NagoyaWave1TimetableProblem.Airport("subset|${other.id}"))
            }
        }
    }

    private fun transferProblems(
        timetable: NagoyaWave1Timetable,
        wiring: List<NagoyaWave1Line>,
        interchanges: List<NagoyaWave1Interchange>,
    ): List<NagoyaWave1TimetableProblem> {
        if (timetable.transfers.map { it.hub } != interchanges.map { it.id }) return listOf(NagoyaWave1TimetableProblem.Hub("set"))
        val lineOf = lineOfStation(wiring)
        return buildList {
            for ((walks, hub) in timetable.transfers.zip(interchanges)) {
                val expected = HashSet<Set<String>>()
                for ((i, a) in hub.members.withIndex()) {
                    for (b in hub.members.drop(i + 1)) if (lineOf[a] != lineOf[b]) expected.add(setOf(a, b))
                }
                for (pair in walks.pairs) {
                    val at = "${hub.id}|${pair.a}-${pair.b}"
                    if (pair.a !in hub.members || pair.b !in hub.members || pair.a == pair.b) add(NagoyaWave1TimetableProblem.Transfer(at))
                    if (pair.walkSeconds < MIN_WALK_SECONDS) add(NagoyaWave1TimetableProblem.Transfer("$at|walk"))
                }
                val seen = walks.pairs.map { setOf(it.a, it.b) }
                if (seen.toSet() != expected || seen.size != expected.size) add(NagoyaWave1TimetableProblem.Hub(hub.id))
                for (link in walks.external) {
                    val at = "${hub.id}|${link.target}"
                    if (link.member !in hub.members || link.inWave1) add(NagoyaWave1TimetableProblem.Transfer(at))
                    if (link.walkSeconds != null && link.walkSeconds < MIN_WALK_SECONDS) add(NagoyaWave1TimetableProblem.Transfer("$at|walk"))
                }
            }
        }
    }

    private fun shinkansenProblems(
        timetable: NagoyaWave1Timetable,
        portals: List<JapanCorridorBorderPortalSpec>,
    ): List<NagoyaWave1TimetableProblem> = buildList {
        val link = timetable.shinkansen
        val nagoya = JapanCorridorRegionID.JP_NAGOYA
        if (link.system != SHINKANSEN_SYSTEM || link.inWave1) add(NagoyaWave1TimetableProblem.Portal("system"))
        if (link.portals.sorted() != portalIDs.sorted()) add(NagoyaWave1TimetableProblem.Portal("set"))
        for (id in link.portals) {
            val portal = JapanCorridorBorderPortalCatalog.portal(id, portals)
            if (portal == null || SHINKANSEN_SYSTEM !in portal.systemIDs || (portal.fromRegion != nagoya && portal.toRegion != nagoya)) {
                add(NagoyaWave1TimetableProblem.Portal(id))
            }
        }
        if (link.services.map { it.name } != shinkansenServices) add(NagoyaWave1TimetableProblem.Portal("services"))
        for (service in link.services) {
            for (hub in service.stopsAt + service.partialStopsAt) {
                val walks = timetable.transfers.firstOrNull { it.hub == hub }?.external.orEmpty()
                if (walks.none { it.target == SHINKANSEN_SYSTEM }) add(NagoyaWave1TimetableProblem.Portal("${service.name}|$hub"))
            }
        }
    }

    // endregion
}
