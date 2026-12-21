package io.github.a91453.railwaygame

/**
 * Decision 1577 (BLUEPRINT-MULTILINE-DRAFT-SPEC), as decision 1728 ports it
 * to Android: the tables of a blueprint draft that holds several new lines at
 * once, and the rules that read them, a port of iOS
 * `Sources/GamePresentation/BlueprintMultilineDraftSpec.swift` and
 * `BlueprintMultilineDraftEngine.swift`.
 *
 * - the cost of a blueprint, or of one phase of it: track on the elevation
 *   ladder times the water crossing times the track count, land, demolished
 *   buildings, stations and crossovers, a segment two lines share paid once;
 * - the checks a blueprint must pass before anything is built;
 * - the atomic commit gate: all of the selection or none of it, never
 *   spending into the reserve buffer, cash before credit, and an undo that
 *   gives back exactly what was spent with no fee;
 * - the ridership and payback estimate, with its warnings;
 * - the sixteen standard cases and the canonical text, pinned to the same
 *   64-bit FNV-1a digest as iOS and `blueprint_multiline_draft_audit.py`.
 *
 * Draft state of the presentation layer only: nothing here reads or changes
 * GameCore. Every number is a whole number, in `Long` as Swift's 64-bit `Int`
 * (credits reach tens of billions); pure functions of their arguments.
 */

// MARK: - The tables' types

/** The seven tiers of the elevation cost ladder, from deepest to highest. */
enum class BlueprintMultilineDraftElevationTier(
    val raw: String,
    /** −3 (deep tunnel) to +3 (high viaduct); 0 is at grade. */
    val tier: Int,
    /** Credits a metre of one dry track (game default). */
    val baseCreditsPerMeter: Long,
    /** How much of the land under the route is bought, in permille (game default). */
    val footprintPermille: Long,
) {
    DEEP_TUNNEL("deepTunnel", -3, 180_000, 0),
    CUT_AND_COVER("cutAndCover", -2, 115_000, 1_000),
    CUTTING("cutting", -1, 52_000, 1_000),
    AT_GRADE("atGrade", 0, 30_000, 1_000),
    EMBANKMENT("embankment", 1, 41_000, 1_200),
    VIADUCT("viaduct", 2, 86_000, 400),
    HIGH_VIADUCT("highViaduct", 3, 132_000, 450),
}

/** What a segment crosses: nothing, a river, a bay or the sea, or the water bored under. */
enum class BlueprintMultilineDraftWaterCrossing(
    val raw: String,
    /** The cost multiplier, in permille (game default). */
    val permille: Long,
) {
    NONE("none", 1_000),
    RIVER_BRIDGE("riverBridge", 1_650),
    BAY_SEA_BRIDGE("baySeaBridge", 2_600),
    UNDERWATER_SHIELD_TUNNEL("underwaterShieldTunnel", 3_100),
    ;

    /**
     * The tiers the crossing can be built on: a river bridge from an
     * embankment up, a bay or sea bridge only on a viaduct, a shield tunnel
     * only bored deep.
     */
    val allowedTiers: List<BlueprintMultilineDraftElevationTier>
        get() {
            val lowest = when (this) {
                NONE -> return BlueprintMultilineDraftElevationTier.entries.toList()
                UNDERWATER_SHIELD_TUNNEL -> return listOf(BlueprintMultilineDraftElevationTier.DEEP_TUNNEL)
                RIVER_BRIDGE -> 1
                BAY_SEA_BRIDGE -> 2
            }
            return BlueprintMultilineDraftElevationTier.entries.filter { it.tier >= lowest }
        }
}

/** How many tracks a segment lays. */
enum class BlueprintMultilineDraftTrackCount(
    val raw: String,
    val tracks: Int,
    /** The cost multiplier, in permille (game default). */
    val permille: Long,
) {
    SINGLE("single", 1, 1_000),
    DOUBLE("double", 2, 1_750),
    QUADRUPLE("quadruple", 4, 3_150),
}

/** The land a segment's route takes. */
enum class BlueprintMultilineDraftLandClass(
    val raw: String,
    /** Credits a metre of one track's width (game default). */
    val creditsPerMeter: Long,
) {
    NONE("none", 0),
    RURAL("rural", 4_000),
    SUBURBAN("suburban", 18_000),
    URBAN("urban", 65_000),
}

/** A crossover between the tracks of a double or quadruple segment. */
enum class BlueprintMultilineDraftCrossoverKind(
    val raw: String,
    /** Credits (game default). */
    val credits: Long,
) {
    SINGLE("single", 45_000_000),
    SCISSORS("scissors", 110_000_000),
}

/** How a line is powered; two lines on one track must agree. */
enum class BlueprintMultilineDraftPower(val raw: String) {
    DC1500_OVERHEAD("dc1500Overhead"),
    AC25KV_OVERHEAD("ac25kvOverhead"),
    DC750_THIRD_RAIL("dc750ThirdRail"),
    NON_ELECTRIFIED("nonElectrified"),
}

/** Which batch of the blueprint a line is built in. */
enum class BlueprintMultilineDraftPhase(val raw: String) {
    PHASE1("phase1"),
    PHASE2("phase2"),
}

/** What one commit builds. */
enum class BlueprintMultilineDraftSelection(val raw: String) {
    /** Phase 1's lines and their stations. */
    PHASE1_ONLY("phase1Only"),

    /** Phase 2's lines, Phase 1 already built: a station or a shared segment Phase 1 built is not paid again. */
    PHASE2_AFTER_PHASE1("phase2AfterPhase1"),

    /** Every line at once. */
    ALL_PHASES("allPhases"),
}

/** A station of the blueprint. */
data class BlueprintMultilineDraftStation(
    val id: String,
    /** The station's own level; it sets the station's price class. */
    val tier: BlueprintMultilineDraftElevationTier,
    val platformTracks: Long,
    /** The riders a day who live or work within reach of the station. */
    val catchmentRiders: Long,
    /** The existing lines a passenger can change to here; above zero, the station joins the blueprint to the network already built. */
    val existingTransfers: Long,
)

/** The track between two consecutive stations of a line. */
data class BlueprintMultilineDraftSegment(
    val meters: Long,
    val tier: BlueprintMultilineDraftElevationTier,
    val water: BlueprintMultilineDraftWaterCrossing,
    val tracks: BlueprintMultilineDraftTrackCount,
    val land: BlueprintMultilineDraftLandClass,
    val demolishedBuildings: Long,
)

/** A crossover on one of a line's segments. */
data class BlueprintMultilineDraftCrossover(
    /** The index of the segment in the line's `segments`. */
    val segment: Int,
    val kind: BlueprintMultilineDraftCrossoverKind,
)

/** One line of the blueprint: its stations in order and one segment between each two. */
data class BlueprintMultilineDraftLine(
    val id: String,
    val gaugeMm: Int,
    val power: BlueprintMultilineDraftPower,
    val phase: BlueprintMultilineDraftPhase,
    val stationIDs: List<String>,
    val segments: List<BlueprintMultilineDraftSegment>,
    val crossovers: List<BlueprintMultilineDraftCrossover> = emptyList(),
)

/** The whole blueprint: every station and line the player has drawn and not yet built. */
data class BlueprintMultilineDraft(
    val stations: List<BlueprintMultilineDraftStation>,
    val lines: List<BlueprintMultilineDraftLine>,
)

/** The money a commit draws on, as the draft reads it. */
data class BlueprintMultilineDraftLedger(
    val cashCredits: Long,
    val creditLimitCredits: Long,
    val creditDrawnCredits: Long,
    /** Kept back for running the network in an emergency; a commit may not spend into it. */
    val reserveBufferCredits: Long,
)

/** One operating scenario: a blueprint drawn from the catalogue, a ledger, what to build, and the verdict the gate must give. */
data class BlueprintMultilineDraftScenario(
    val id: String,
    val stationIDs: List<String>,
    val lineIDs: List<String>,
    val ledger: BlueprintMultilineDraftLedger,
    val selection: BlueprintMultilineDraftSelection,
    /** `["approved"]`, or the blockers' codes in order. */
    val expected: List<String>,
)

/** Whether a fact is arithmetic that holds whatever the values, or a game value chosen for play. */
enum class BlueprintMultilineDraftFactCategory(val raw: String) {
    EXACT_MATH("exactMath"),
    GAME_DEFAULT("gameDefault"),
}

/** One row of the fact ledger. */
data class BlueprintMultilineDraftFact(val key: String, val category: BlueprintMultilineDraftFactCategory, val note: String)

/** One named game value. */
data class BlueprintMultilineDraftRate(val key: String, val value: Long)

// MARK: - The tables

/** Decision 1577's tables. */
object BlueprintMultilineDraftSpec {
    const val DECISION = 1_577
    const val TASK = "BLUEPRINT-MULTILINE-DRAFT-SPEC"

    /** The gauges a blueprint line may use, in millimetres. */
    val legalGaugesMm: List<Int> = listOf(762, 1_067, 1_435)

    // Game values.
    const val BUILDING_COMPENSATION_CREDITS = 25_000_000L
    const val STATION_UNDERGROUND_CREDITS = 900_000_000L
    const val STATION_SURFACE_CREDITS = 300_000_000L
    const val STATION_ELEVATED_CREDITS = 600_000_000L
    const val STATION_PLATFORM_TRACK_CREDITS = 80_000_000L
    const val SEGMENT_METERS_MIN = 1L
    const val SEGMENT_METERS_MAX = 100_000L
    const val CAPTURE_PERMILLE = 180L
    const val TRANSFER_BONUS_PERMILLE = 120L
    const val TRANSFER_BONUS_CAP = 3L
    const val INTERCHANGE_BONUS_PERMILLE = 80L
    const val INTERCHANGE_BONUS_CAP = 3L
    const val TRIP_SHARE_PERMILLE = 450L
    const val TRIP_METERS_MIN = 2_000L
    const val TRIP_METERS_MAX = 25_000L
    const val FARE_BASE_CREDITS = 25L
    const val FARE_PER_KM_CREDITS = 4L
    const val TRACK_UPKEEP_PER_100000 = 3L
    const val STATION_UPKEEP_CREDITS = 200_000L
    const val CROSSOVER_UPKEEP_CREDITS = 30_000L
    const val SLOW_PAYBACK_DAYS = 7_300L
    const val UNDO_FEE_CREDITS = 0L

    /** Every value above, by the key the fact ledger and the audit use. */
    val rates: List<BlueprintMultilineDraftRate> = listOf(
        BlueprintMultilineDraftRate("buildingCompensationCredits", BUILDING_COMPENSATION_CREDITS),
        BlueprintMultilineDraftRate("stationUndergroundCredits", STATION_UNDERGROUND_CREDITS),
        BlueprintMultilineDraftRate("stationSurfaceCredits", STATION_SURFACE_CREDITS),
        BlueprintMultilineDraftRate("stationElevatedCredits", STATION_ELEVATED_CREDITS),
        BlueprintMultilineDraftRate("stationPlatformTrackCredits", STATION_PLATFORM_TRACK_CREDITS),
        BlueprintMultilineDraftRate("segmentMetersMin", SEGMENT_METERS_MIN),
        BlueprintMultilineDraftRate("segmentMetersMax", SEGMENT_METERS_MAX),
        BlueprintMultilineDraftRate("capturePermille", CAPTURE_PERMILLE),
        BlueprintMultilineDraftRate("transferBonusPermille", TRANSFER_BONUS_PERMILLE),
        BlueprintMultilineDraftRate("transferBonusCap", TRANSFER_BONUS_CAP),
        BlueprintMultilineDraftRate("interchangeBonusPermille", INTERCHANGE_BONUS_PERMILLE),
        BlueprintMultilineDraftRate("interchangeBonusCap", INTERCHANGE_BONUS_CAP),
        BlueprintMultilineDraftRate("tripSharePermille", TRIP_SHARE_PERMILLE),
        BlueprintMultilineDraftRate("tripMetersMin", TRIP_METERS_MIN),
        BlueprintMultilineDraftRate("tripMetersMax", TRIP_METERS_MAX),
        BlueprintMultilineDraftRate("fareBaseCredits", FARE_BASE_CREDITS),
        BlueprintMultilineDraftRate("farePerKmCredits", FARE_PER_KM_CREDITS),
        BlueprintMultilineDraftRate("trackUpkeepPer100000", TRACK_UPKEEP_PER_100000),
        BlueprintMultilineDraftRate("stationUpkeepCredits", STATION_UPKEEP_CREDITS),
        BlueprintMultilineDraftRate("crossoverUpkeepCredits", CROSSOVER_UPKEEP_CREDITS),
        BlueprintMultilineDraftRate("slowPaybackDays", SLOW_PAYBACK_DAYS),
        BlueprintMultilineDraftRate("undoFeeCredits", UNDO_FEE_CREDITS),
    )

    // MARK: - The catalogue

    private fun station(
        id: String,
        tier: BlueprintMultilineDraftElevationTier,
        platforms: Long,
        catchment: Long,
        transfers: Long,
    ) = BlueprintMultilineDraftStation(id, tier, platforms, catchment, transfers)

    private fun segment(
        meters: Long,
        tier: BlueprintMultilineDraftElevationTier,
        water: BlueprintMultilineDraftWaterCrossing,
        tracks: BlueprintMultilineDraftTrackCount,
        land: BlueprintMultilineDraftLandClass,
        buildings: Long,
    ) = BlueprintMultilineDraftSegment(meters, tier, water, tracks, land, buildings)

    private val deep = BlueprintMultilineDraftElevationTier.DEEP_TUNNEL
    private val cutAndCover = BlueprintMultilineDraftElevationTier.CUT_AND_COVER
    private val cutting = BlueprintMultilineDraftElevationTier.CUTTING
    private val atGrade = BlueprintMultilineDraftElevationTier.AT_GRADE
    private val embankment = BlueprintMultilineDraftElevationTier.EMBANKMENT
    private val viaduct = BlueprintMultilineDraftElevationTier.VIADUCT
    private val highViaduct = BlueprintMultilineDraftElevationTier.HIGH_VIADUCT
    private val dry = BlueprintMultilineDraftWaterCrossing.NONE
    private val river = BlueprintMultilineDraftWaterCrossing.RIVER_BRIDGE
    private val sea = BlueprintMultilineDraftWaterCrossing.BAY_SEA_BRIDGE
    private val shield = BlueprintMultilineDraftWaterCrossing.UNDERWATER_SHIELD_TUNNEL
    private val single = BlueprintMultilineDraftTrackCount.SINGLE
    private val double = BlueprintMultilineDraftTrackCount.DOUBLE
    private val quadruple = BlueprintMultilineDraftTrackCount.QUADRUPLE
    private val noLand = BlueprintMultilineDraftLandClass.NONE
    private val rural = BlueprintMultilineDraftLandClass.RURAL
    private val suburban = BlueprintMultilineDraftLandClass.SUBURBAN
    private val urban = BlueprintMultilineDraftLandClass.URBAN
    private val dc1500 = BlueprintMultilineDraftPower.DC1500_OVERHEAD
    private val phase1 = BlueprintMultilineDraftPhase.PHASE1
    private val phase2 = BlueprintMultilineDraftPhase.PHASE2

    private fun crossover(segment: Int, kind: BlueprintMultilineDraftCrossoverKind) = BlueprintMultilineDraftCrossover(segment, kind)

    /** The ten stations the scenarios draw from. */
    val stations: List<BlueprintMultilineDraftStation> = listOf(
        station("S01", deep, 4, 180_000, 2),
        station("S02", cutAndCover, 2, 90_000, 0),
        station("S03", viaduct, 2, 40_000, 0),
        station("S04", atGrade, 2, 55_000, 1),
        station("S05", viaduct, 2, 30_000, 0),
        station("S06", cutAndCover, 2, 70_000, 0),
        station("S07", atGrade, 4, 20_000, 0),
        station("S08", embankment, 2, 25_000, 0),
        station("S09", highViaduct, 4, 60_000, 1),
        station("S10", atGrade, 1, 5_000, 0),
    )

    /** The quadruple viaduct between S04 and S07, which L4 owns and the clashing lines L7 and L8 try to share. */
    private val quadrupleS04S07 = segment(4_000, viaduct, dry, quadruple, urban, 12)

    /** The lines the scenarios draw from: L1 to L6 are one sound network; L7 to L11 each break one rule. */
    val lines: List<BlueprintMultilineDraftLine> = listOf(
        BlueprintMultilineDraftLine(
            "L1", 1_067, dc1500, phase1, listOf("S01", "S02", "S04"),
            listOf(
                segment(2_400, deep, dry, double, urban, 0),
                segment(1_800, cutAndCover, dry, double, urban, 6),
            ),
            listOf(crossover(1, BlueprintMultilineDraftCrossoverKind.SCISSORS)),
        ),
        BlueprintMultilineDraftLine(
            "L2", 1_067, dc1500, phase1, listOf("S04", "S03", "S05"),
            listOf(
                segment(3_000, viaduct, river, double, suburban, 2),
                segment(2_200, embankment, dry, double, suburban, 4),
            ),
            listOf(crossover(0, BlueprintMultilineDraftCrossoverKind.SINGLE)),
        ),
        BlueprintMultilineDraftLine(
            "L3", 1_435, BlueprintMultilineDraftPower.AC25KV_OVERHEAD, phase2, listOf("S01", "S06"),
            listOf(segment(6_500, deep, shield, double, noLand, 0)),
        ),
        BlueprintMultilineDraftLine(
            "L4", 1_067, dc1500, phase1, listOf("S04", "S07", "S09"),
            listOf(
                quadrupleS04S07,
                segment(3_500, highViaduct, dry, quadruple, suburban, 3),
            ),
            listOf(
                crossover(0, BlueprintMultilineDraftCrossoverKind.SCISSORS),
                crossover(1, BlueprintMultilineDraftCrossoverKind.SINGLE),
            ),
        ),
        BlueprintMultilineDraftLine(
            "L5", 1_067, dc1500, phase2, listOf("S07", "S08"),
            listOf(segment(2_800, cutting, dry, single, rural, 0)),
        ),
        BlueprintMultilineDraftLine(
            "L6", 1_067, dc1500, phase2, listOf("S05", "S09"),
            listOf(segment(5_200, highViaduct, sea, double, noLand, 0)),
        ),
        BlueprintMultilineDraftLine("L7", 1_435, dc1500, phase1, listOf("S04", "S07"), listOf(quadrupleS04S07)),
        BlueprintMultilineDraftLine(
            "L8", 1_067, BlueprintMultilineDraftPower.DC750_THIRD_RAIL, phase1, listOf("S04", "S07"), listOf(quadrupleS04S07),
        ),
        BlueprintMultilineDraftLine(
            "L9", 1_067, dc1500, phase1, listOf("S02", "S08"),
            listOf(segment(3_000, atGrade, sea, single, rural, 0)),
        ),
        BlueprintMultilineDraftLine(
            "L10", 1_067, dc1500, phase1, listOf("S07", "S08"),
            listOf(segment(2_800, cutting, dry, single, rural, 0)),
            listOf(crossover(0, BlueprintMultilineDraftCrossoverKind.SINGLE)),
        ),
        BlueprintMultilineDraftLine(
            "L11", 1_000, dc1500, phase2, listOf("S07", "S08"),
            listOf(segment(2_800, cutting, dry, single, rural, 0)),
        ),
    )

    // MARK: - The twelve scenarios

    private fun ledger(cash: Long, limit: Long, drawn: Long, reserve: Long) =
        BlueprintMultilineDraftLedger(cash, limit, drawn, reserve)

    val ampleLedger: BlueprintMultilineDraftLedger = ledger(40_000_000_000, 10_000_000_000, 0, 2_000_000_000)
    private val fullNetwork = listOf("S01", "S02", "S03", "S04", "S05", "S06", "S07", "S08", "S09")
    private val phase1Core = listOf("S01", "S02", "S03", "S04", "S05", "S07", "S09")
    private val soundLines = listOf("L1", "L2", "L3", "L4", "L5", "L6")

    private fun scenario(
        id: String,
        stations: List<String>,
        lines: List<String>,
        ledger: BlueprintMultilineDraftLedger,
        selection: BlueprintMultilineDraftSelection,
        expected: List<String>,
    ) = BlueprintMultilineDraftScenario(id, stations, lines, ledger, selection, expected)

    private val only1 = BlueprintMultilineDraftSelection.PHASE1_ONLY
    private val all = BlueprintMultilineDraftSelection.ALL_PHASES

    /** Four the gate approves and eight it blocks, each for one reason. */
    val scenarios: List<BlueprintMultilineDraftScenario> = listOf(
        scenario("phase1Core", phase1Core, listOf("L1", "L2", "L4"), ampleLedger, only1, listOf("approved")),
        scenario(
            "fullNetworkOnCredit", fullNetwork, soundLines,
            ledger(20_000_000_000, 15_000_000_000, 1_000_000_000, 1_500_000_000), all, listOf("approved"),
        ),
        scenario(
            "phase2AfterPhase1", fullNetwork, soundLines, ampleLedger,
            BlueprintMultilineDraftSelection.PHASE2_AFTER_PHASE1, listOf("approved"),
        ),
        scenario("airportExpress", listOf("S01", "S02", "S04", "S06"), listOf("L1", "L3"), ampleLedger, all, listOf("approved")),
        scenario(
            "shortOfFunds", phase1Core, listOf("L1", "L2", "L4"),
            ledger(8_000_000_000, 2_000_000_000, 500_000_000, 500_000_000), only1, listOf("insufficientFunds:2587587500"),
        ),
        scenario(
            "reserveBreached", phase1Core, listOf("L1", "L2", "L4"),
            ledger(11_000_000_000, 2_000_000_000, 0, 1_500_000_000), only1, listOf("reserveBreached:587587500"),
        ),
        scenario("isolatedHalt", listOf("S01", "S02", "S04", "S10"), listOf("L1"), ampleLedger, all, listOf("isolatedStation:S10")),
        scenario("gaugeClash", listOf("S04", "S07", "S09"), listOf("L4", "L7"), ampleLedger, all, listOf("gaugeMix:S04~S07")),
        scenario("powerClash", listOf("S04", "S07", "S09"), listOf("L4", "L8"), ampleLedger, all, listOf("powerMix:S04~S07")),
        scenario("duplicateStation", listOf("S01", "S02", "S04", "S04"), listOf("L1"), ampleLedger, all, listOf("duplicateStation:S04")),
        scenario("seaBridgeAtGrade", listOf("S01", "S02", "S04", "S08"), listOf("L1", "L9"), ampleLedger, all, listOf("waterTier:L9#0")),
        scenario(
            "crossoverOnSingle", listOf("S04", "S07", "S08", "S09"), listOf("L4", "L10"), ampleLedger, all,
            listOf("crossoverSingle:L10#0"),
        ),
    )

    // MARK: - The fact ledger

    private val exactFacts: List<Pair<String, String>> = listOf(
        "rule.segmentCost" to "track = round(m x base x water x tracks / 1,000,000), half up",
        "rule.landCost" to "land = round(m x rate x tracks x footprint / 1,000,000), half up",
        "rule.totalCost" to "total = track + land + buildings + stations + crossovers",
        "rule.segmentCount" to "a line has one segment fewer than its stations",
        "rule.sharedSegment" to "a station pair two lines share is built once, by its first owner",
        "rule.headroom" to "headroom = cash + (limit - drawn) - reserve",
        "rule.spendOrder" to "cash first, then the credit line",
        "rule.payback" to "payback days = ceil(total / (revenue - upkeep))",
        "rule.undo" to "undo restores the ledger before the commit exactly",
    )

    /** The exact rules first, then every game value. */
    val facts: List<BlueprintMultilineDraftFact> = buildList {
        exactFacts.forEach { add(BlueprintMultilineDraftFact(it.first, BlueprintMultilineDraftFactCategory.EXACT_MATH, it.second)) }
        fun game(key: String, note: String) = add(BlueprintMultilineDraftFact(key, BlueprintMultilineDraftFactCategory.GAME_DEFAULT, note))
        for (tier in BlueprintMultilineDraftElevationTier.entries) {
            game("tier." + tier.raw + ".base", tier.baseCreditsPerMeter.toString() + " credits/m")
            game("tier." + tier.raw + ".footprint", tier.footprintPermille.toString() + " permille")
        }
        for (water in BlueprintMultilineDraftWaterCrossing.entries) game("water." + water.raw, water.permille.toString() + " permille")
        for (tracks in BlueprintMultilineDraftTrackCount.entries) game("tracks." + tracks.raw, tracks.permille.toString() + " permille")
        for (land in BlueprintMultilineDraftLandClass.entries) game("land." + land.raw, land.creditsPerMeter.toString() + " credits/m")
        for (kind in BlueprintMultilineDraftCrossoverKind.entries) game("crossover." + kind.raw, kind.credits.toString() + " credits")
        for (item in rates) game("rate." + item.key, item.value.toString())
    }
}

// MARK: - The engine's answers

/** Why the gate will not build the selection. */
sealed interface BlueprintMultilineDraftIssue {
    /** The issue as the audit writes it. */
    val code: String

    data class DuplicateStation(val id: String) : BlueprintMultilineDraftIssue {
        override val code get() = "duplicateStation:$id"
    }

    data class DuplicateLine(val id: String) : BlueprintMultilineDraftIssue {
        override val code get() = "duplicateLine:$id"
    }

    data class IllegalGauge(val line: String, val gaugeMm: Int) : BlueprintMultilineDraftIssue {
        override val code get() = "illegalGauge:$line:$gaugeMm"
    }

    data class TooFewStations(val line: String) : BlueprintMultilineDraftIssue {
        override val code get() = "tooFewStations:$line"
    }

    data class SegmentCount(val line: String) : BlueprintMultilineDraftIssue {
        override val code get() = "segmentCount:$line"
    }

    data class UnknownStation(val line: String, val station: String) : BlueprintMultilineDraftIssue {
        override val code get() = "unknownStation:$line:$station"
    }

    data class RepeatStation(val line: String, val station: String) : BlueprintMultilineDraftIssue {
        override val code get() = "repeatStation:$line:$station"
    }

    data class SegmentLength(val line: String, val segment: Int) : BlueprintMultilineDraftIssue {
        override val code get() = "segmentLength:$line#$segment"
    }

    data class WaterTier(val line: String, val segment: Int) : BlueprintMultilineDraftIssue {
        override val code get() = "waterTier:$line#$segment"
    }

    data class CrossoverSegment(val line: String, val segment: Int) : BlueprintMultilineDraftIssue {
        override val code get() = "crossoverSegment:$line#$segment"
    }

    data class CrossoverSingle(val line: String, val segment: Int) : BlueprintMultilineDraftIssue {
        override val code get() = "crossoverSingle:$line#$segment"
    }

    data class GaugeMix(val pair: String) : BlueprintMultilineDraftIssue {
        override val code get() = "gaugeMix:$pair"
    }

    data class PowerMix(val pair: String) : BlueprintMultilineDraftIssue {
        override val code get() = "powerMix:$pair"
    }

    data class SharedSegment(val pair: String) : BlueprintMultilineDraftIssue {
        override val code get() = "sharedSegment:$pair"
    }

    data class IsolatedStation(val id: String) : BlueprintMultilineDraftIssue {
        override val code get() = "isolatedStation:$id"
    }

    data class Unanchored(val firstStation: String) : BlueprintMultilineDraftIssue {
        override val code get() = "unanchored:$firstStation"
    }

    data object EmptySelection : BlueprintMultilineDraftIssue {
        override val code get() = "emptySelection"
    }

    data class InsufficientFunds(val shortfallCredits: Long) : BlueprintMultilineDraftIssue {
        override val code get() = "insufficientFunds:$shortfallCredits"
    }

    data class ReserveBreached(val shortfallCredits: Long) : BlueprintMultilineDraftIssue {
        override val code get() = "reserveBreached:$shortfallCredits"
    }
}

/** A warning the gate shows without blocking. */
sealed interface BlueprintMultilineDraftWarning {
    val code: String

    /** The commit draws this much on the credit line. */
    data class DrawsCredit(val credits: Long) : BlueprintMultilineDraftWarning {
        override val code get() = "drawsCredit:$credits"
    }

    /** The upkeep a day is at least the fares a day. */
    data object OperatingLoss : BlueprintMultilineDraftWarning {
        override val code get() = "operatingLoss"
    }

    /** The cost takes longer than `SLOW_PAYBACK_DAYS` to earn back. */
    data class SlowPayback(val days: Long) : BlueprintMultilineDraftWarning {
        override val code get() = "slowPayback:$days"
    }
}

/** What a selection costs, by part. */
data class BlueprintMultilineDraftCost(
    val lineIDs: List<String>,
    val trackCredits: Long,
    val landCredits: Long,
    val buildingCredits: Long,
    val stationCredits: Long,
    val stationCount: Int,
    val crossoverCredits: Long,
    val crossoverCount: Int,
) {
    val totalCredits: Long get() = trackCredits + landCredits + buildingCredits + stationCredits + crossoverCredits
}

/** The riders, fares, upkeep and payback a selection is expected to bring. */
data class BlueprintMultilineDraftEstimate(
    val ridersPerDay: Long,
    val routeMeters: Long,
    val tripMeters: Long,
    val fareCredits: Long,
    val revenueCreditsPerDay: Long,
    val upkeepCreditsPerDay: Long,
    /** Days to earn back the cost; `null` when the line loses money a day. */
    val paybackDays: Long?,
    val warnings: List<BlueprintMultilineDraftWarning>,
) {
    val netCreditsPerDay: Long get() = revenueCreditsPerDay - upkeepCreditsPerDay
}

/** What an approved commit did, enough to undo it. */
data class BlueprintMultilineDraftReceipt(
    val selection: BlueprintMultilineDraftSelection,
    val lineIDs: List<String>,
    val chargedCredits: Long,
    val cashSpentCredits: Long,
    val creditDrawnCredits: Long,
    val before: BlueprintMultilineDraftLedger,
    val after: BlueprintMultilineDraftLedger,
)

/** The gate's answer: blocked with every reason, or approved with a receipt. A blocked answer leaves the ledger as it was. */
data class BlueprintMultilineDraftVerdict(
    val blockers: List<BlueprintMultilineDraftIssue>,
    val cost: BlueprintMultilineDraftCost,
    val estimate: BlueprintMultilineDraftEstimate,
    val ledgerAfter: BlueprintMultilineDraftLedger,
    val warnings: List<BlueprintMultilineDraftWarning>,
    val receipt: BlueprintMultilineDraftReceipt?,
) {
    val isApproved: Boolean get() = blockers.isEmpty()

    /** `["approved"]`, or the blockers' codes. */
    val codes: List<String> get() = if (blockers.isEmpty()) listOf("approved") else blockers.map { it.code }
}

/** What an undo leaves. */
sealed interface BlueprintMultilineDraftUndoOutcome {
    /** The ledger as it was before the commit; nothing is charged. */
    data class Restored(val ledger: BlueprintMultilineDraftLedger) : BlueprintMultilineDraftUndoOutcome

    /** The ledger moved since the commit; nothing is changed. */
    data object Stale : BlueprintMultilineDraftUndoOutcome
}

/** One standard case, its value and its category. */
data class BlueprintMultilineDraftStandardCase(val name: String, val value: Long, val category: BlueprintMultilineDraftFactCategory)

// MARK: - The rules

/** Decision 1577's rules. */
object BlueprintMultilineDraftEngine {
    /** The canonical text's FNV-1a 64; the audit pins the same value. */
    val canonicalDigest: ULong = 0x2168_CBC7_F90C_1845uL

    // MARK: Arithmetic

    /** `numerator / denominator`, half up; both non-negative. */
    fun roundDiv(numerator: Long, denominator: Long): Long = (numerator + denominator / 2) / denominator

    /** `numerator / denominator`, rounded up; both non-negative. */
    fun ceilDiv(numerator: Long, denominator: Long): Long = (numerator + denominator - 1) / denominator

    /** The key of a station pair, the smaller ID first. */
    fun pairKey(a: String, b: String): String = if (a < b) "$a~$b" else "$b~$a"

    // MARK: Prices

    fun trackCredits(segment: BlueprintMultilineDraftSegment): Long =
        roundDiv(segment.meters * segment.tier.baseCreditsPerMeter * segment.water.permille * segment.tracks.permille, 1_000_000)

    fun landCredits(segment: BlueprintMultilineDraftSegment): Long =
        roundDiv(segment.meters * segment.land.creditsPerMeter * segment.tracks.permille * segment.tier.footprintPermille, 1_000_000)

    fun stationCredits(station: BlueprintMultilineDraftStation): Long {
        val base = when {
            station.tier.tier <= -2 -> BlueprintMultilineDraftSpec.STATION_UNDERGROUND_CREDITS
            station.tier.tier >= 2 -> BlueprintMultilineDraftSpec.STATION_ELEVATED_CREDITS
            else -> BlueprintMultilineDraftSpec.STATION_SURFACE_CREDITS
        }
        return base + station.platformTracks * BlueprintMultilineDraftSpec.STATION_PLATFORM_TRACK_CREDITS
    }

    // MARK: Lines

    /** The segments a line can pair with its stations. */
    private fun pairedSegmentCount(line: BlueprintMultilineDraftLine): Int =
        maxOf(0, minOf(line.stationIDs.size - 1, line.segments.size))

    /** The lines by phase, then by their place in the blueprint. */
    private fun ordered(draft: BlueprintMultilineDraft): List<BlueprintMultilineDraftLine> =
        BlueprintMultilineDraftPhase.entries.flatMap { phase -> draft.lines.filter { it.phase == phase } }

    /** The lines standing once the selection is built. */
    fun builtLines(draft: BlueprintMultilineDraft, selection: BlueprintMultilineDraftSelection): List<BlueprintMultilineDraftLine> =
        if (selection == BlueprintMultilineDraftSelection.PHASE1_ONLY) {
            draft.lines.filter { it.phase == BlueprintMultilineDraftPhase.PHASE1 }
        } else {
            draft.lines
        }

    /** The lines the selection pays for. */
    fun chargedLines(draft: BlueprintMultilineDraft, selection: BlueprintMultilineDraftSelection): List<BlueprintMultilineDraftLine> =
        when (selection) {
            BlueprintMultilineDraftSelection.PHASE1_ONLY -> draft.lines.filter { it.phase == BlueprintMultilineDraftPhase.PHASE1 }
            BlueprintMultilineDraftSelection.PHASE2_AFTER_PHASE1 -> draft.lines.filter { it.phase == BlueprintMultilineDraftPhase.PHASE2 }
            BlueprintMultilineDraftSelection.ALL_PHASES -> draft.lines
        }

    /** The first station of each ID. */
    private fun stationsByID(draft: BlueprintMultilineDraft): Map<String, BlueprintMultilineDraftStation> {
        val found = LinkedHashMap<String, BlueprintMultilineDraftStation>()
        for (item in draft.stations) if (item.id !in found) found[item.id] = item
        return found
    }

    /**
     * The groups of stations the lines' segments join, each led by the
     * station seen first, in the order their leaders were seen.
     */
    fun components(lines: List<BlueprintMultilineDraftLine>): List<List<String>> {
        val order = ArrayList<String>()
        val neighbours = LinkedHashMap<String, MutableList<String>>()
        for (line in lines) {
            for (id in line.stationIDs) {
                if (id !in neighbours) {
                    neighbours[id] = ArrayList()
                    order.add(id)
                }
            }
            for (index in 0 until maxOf(0, line.stationIDs.size - 1)) {
                val a = line.stationIDs[index]
                val b = line.stationIDs[index + 1]
                neighbours.getOrPut(a) { ArrayList() }.add(b)
                neighbours.getOrPut(b) { ArrayList() }.add(a)
            }
        }
        val seen = HashSet<String>()
        val groups = ArrayList<List<String>>()
        for (start in order) {
            if (start in seen) continue
            val group = arrayListOf(start)
            val queue = arrayListOf(start)
            seen.add(start)
            while (queue.isNotEmpty()) {
                val next = queue.removeAt(queue.size - 1)
                for (other in neighbours[next].orEmpty()) {
                    if (other in seen) continue
                    seen.add(other)
                    group.add(other)
                    queue.add(other)
                }
            }
            groups.add(group)
        }
        return groups
    }

    // MARK: Checks

    /**
     * Every reason the blueprint, built up to the selection, is unsound, in
     * the audit's order; empty when it is sound.
     */
    fun issues(draft: BlueprintMultilineDraft, selection: BlueprintMultilineDraftSelection): List<BlueprintMultilineDraftIssue> {
        val out = ArrayList<BlueprintMultilineDraftIssue>()
        val stationIDs = HashSet<String>()
        val duplicated = HashSet<String>()
        for (item in draft.stations) {
            if (item.id in stationIDs && item.id !in duplicated) {
                out.add(BlueprintMultilineDraftIssue.DuplicateStation(item.id))
                duplicated.add(item.id)
            }
            stationIDs.add(item.id)
        }
        val lineIDs = HashSet<String>()
        for (line in draft.lines) {
            if (line.id in lineIDs) out.add(BlueprintMultilineDraftIssue.DuplicateLine(line.id))
            lineIDs.add(line.id)
        }
        for (line in draft.lines) {
            if (line.gaugeMm !in BlueprintMultilineDraftSpec.legalGaugesMm) {
                out.add(BlueprintMultilineDraftIssue.IllegalGauge(line.id, line.gaugeMm))
            }
            if (line.stationIDs.size < 2) out.add(BlueprintMultilineDraftIssue.TooFewStations(line.id))
            if (line.segments.size != maxOf(line.stationIDs.size - 1, 0)) out.add(BlueprintMultilineDraftIssue.SegmentCount(line.id))
            val repeated = ArrayList<String>()
            line.stationIDs.forEachIndexed { index, id ->
                if (id !in stationIDs) out.add(BlueprintMultilineDraftIssue.UnknownStation(line.id, id))
                if (line.stationIDs.subList(0, index).contains(id) && id !in repeated) {
                    repeated.add(id)
                    out.add(BlueprintMultilineDraftIssue.RepeatStation(line.id, id))
                }
            }
            line.segments.forEachIndexed { index, segment ->
                if (segment.meters < BlueprintMultilineDraftSpec.SEGMENT_METERS_MIN ||
                    segment.meters > BlueprintMultilineDraftSpec.SEGMENT_METERS_MAX
                ) {
                    out.add(BlueprintMultilineDraftIssue.SegmentLength(line.id, index))
                }
                if (segment.tier !in segment.water.allowedTiers) out.add(BlueprintMultilineDraftIssue.WaterTier(line.id, index))
            }
            for (crossover in line.crossovers) {
                if (crossover.segment < 0 || crossover.segment >= line.segments.size) {
                    out.add(BlueprintMultilineDraftIssue.CrossoverSegment(line.id, crossover.segment))
                } else if (line.segments[crossover.segment].tracks.tracks < 2) {
                    out.add(BlueprintMultilineDraftIssue.CrossoverSingle(line.id, crossover.segment))
                }
            }
        }
        // A station pair two lines share is one track: one gauge, one power, one build.
        val owners = HashMap<String, Pair<BlueprintMultilineDraftLine, BlueprintMultilineDraftSegment>>()
        val reported = HashSet<String>()
        for (line in ordered(draft)) {
            for (index in 0 until pairedSegmentCount(line)) {
                val key = pairKey(line.stationIDs[index], line.stationIDs[index + 1])
                val owner = owners[key]
                if (owner == null) {
                    owners[key] = line to line.segments[index]
                    continue
                }
                val (first, firstSegment) = owner
                if (first.gaugeMm != line.gaugeMm && reported.add("g$key")) out.add(BlueprintMultilineDraftIssue.GaugeMix(key))
                if (first.power != line.power && reported.add("p$key")) out.add(BlueprintMultilineDraftIssue.PowerMix(key))
                if (firstSegment != line.segments[index] && reported.add("s$key")) out.add(BlueprintMultilineDraftIssue.SharedSegment(key))
            }
        }
        val served = draft.lines.flatMap { it.stationIDs }.toHashSet()
        val isolated = HashSet<String>()
        for (item in draft.stations) {
            if (item.id !in served && isolated.add(item.id)) out.add(BlueprintMultilineDraftIssue.IsolatedStation(item.id))
        }
        val byID = stationsByID(draft)
        val groups = components(builtLines(draft, selection))
        if (groups.size > 1) {
            for (group in groups) {
                if (group.none { id -> (byID[id]?.existingTransfers ?: 0L) > 0L }) {
                    out.add(BlueprintMultilineDraftIssue.Unanchored(group[0]))
                }
            }
        }
        if (chargedLines(draft, selection).isEmpty()) out.add(BlueprintMultilineDraftIssue.EmptySelection)
        return out
    }

    // MARK: Cost

    /**
     * What the selection costs: each shared station pair paid once, by the
     * first line of the earliest phase to have it; in Phase 2 after Phase 1,
     * nothing Phase 1 built is paid again.
     */
    fun cost(draft: BlueprintMultilineDraft, selection: BlueprintMultilineDraftSelection): BlueprintMultilineDraftCost {
        val charged = chargedLines(draft, selection)
        val owners = HashMap<String, String>()
        for (line in ordered(draft)) {
            for (index in 0 until pairedSegmentCount(line)) {
                val key = pairKey(line.stationIDs[index], line.stationIDs[index + 1])
                if (key !in owners) owners[key] = line.id + "#" + index
            }
        }
        var track = 0L
        var land = 0L
        var buildings = 0L
        var crossovers = 0L
        var crossoverCount = 0
        for (line in charged) {
            for (index in 0 until pairedSegmentCount(line)) {
                val key = pairKey(line.stationIDs[index], line.stationIDs[index + 1])
                if (owners[key] != line.id + "#" + index) continue
                val segment = line.segments[index]
                track += trackCredits(segment)
                land += landCredits(segment)
                buildings += segment.demolishedBuildings * BlueprintMultilineDraftSpec.BUILDING_COMPENSATION_CREDITS
            }
            for (crossover in line.crossovers) crossovers += crossover.kind.credits
            crossoverCount += line.crossovers.size
        }
        val builtInPhase1 = draft.lines.filter { it.phase == BlueprintMultilineDraftPhase.PHASE1 }.flatMap { it.stationIDs }.toHashSet()
        val byID = stationsByID(draft)
        val paid = ArrayList<String>()
        for (line in charged) {
            for (id in line.stationIDs) {
                if (id in paid || id !in byID) continue
                if (selection == BlueprintMultilineDraftSelection.PHASE2_AFTER_PHASE1 && id in builtInPhase1) continue
                paid.add(id)
            }
        }
        val stations = paid.fold(0L) { sum, id -> sum + (byID[id]?.let(::stationCredits) ?: 0L) }
        return BlueprintMultilineDraftCost(
            lineIDs = charged.map { it.id }, trackCredits = track, landCredits = land, buildingCredits = buildings,
            stationCredits = stations, stationCount = paid.size, crossoverCredits = crossovers, crossoverCount = crossoverCount,
        )
    }

    // MARK: Ridership and payback

    /**
     * The riders a day, fares, upkeep and payback of what the selection
     * builds: its lines' stations (with what Phase 1 built), its own upkeep.
     */
    fun estimate(
        draft: BlueprintMultilineDraft,
        selection: BlueprintMultilineDraftSelection,
        cost: BlueprintMultilineDraftCost,
    ): BlueprintMultilineDraftEstimate {
        val spec = BlueprintMultilineDraftSpec
        val charged = chargedLines(draft, selection)
        val byID = stationsByID(draft)
        val served = ArrayList<String>()
        val serving = HashMap<String, Long>()
        for (line in charged) {
            for (id in line.stationIDs) {
                if (id !in served) served.add(id)
                serving[id] = (serving[id] ?: 0L) + 1L
            }
        }
        var riders = 0L
        for (id in served) {
            val station = byID[id] ?: continue
            val base = station.catchmentRiders * spec.CAPTURE_PERMILLE / 1_000
            val transfers = minOf(station.existingTransfers, spec.TRANSFER_BONUS_CAP) * spec.TRANSFER_BONUS_PERMILLE
            val interchange = minOf(maxOf((serving[id] ?: 0L) - 1L, 0L), spec.INTERCHANGE_BONUS_CAP) * spec.INTERCHANGE_BONUS_PERMILLE
            riders += base + base * (transfers + interchange) / 1_000
        }
        val routeMeters = charged.fold(0L) { sum, line -> sum + line.segments.fold(0L) { inner, segment -> inner + segment.meters } }
        val averageLine = if (charged.isEmpty()) 0L else routeMeters / charged.size
        val trip = maxOf(spec.TRIP_METERS_MIN, minOf(spec.TRIP_METERS_MAX, averageLine * spec.TRIP_SHARE_PERMILLE / 1_000))
        val fare = spec.FARE_BASE_CREDITS + trip * spec.FARE_PER_KM_CREDITS / 1_000
        val revenue = riders * fare
        val upkeep = cost.trackCredits * spec.TRACK_UPKEEP_PER_100000 / 100_000 +
            cost.stationCount * spec.STATION_UPKEEP_CREDITS +
            cost.crossoverCount * spec.CROSSOVER_UPKEEP_CREDITS
        val net = revenue - upkeep
        val payback = if (net > 0) ceilDiv(cost.totalCredits, net) else null
        val warnings = ArrayList<BlueprintMultilineDraftWarning>()
        if (payback != null) {
            if (payback > spec.SLOW_PAYBACK_DAYS) warnings.add(BlueprintMultilineDraftWarning.SlowPayback(payback))
        } else {
            warnings.add(BlueprintMultilineDraftWarning.OperatingLoss)
        }
        return BlueprintMultilineDraftEstimate(
            ridersPerDay = riders, routeMeters = routeMeters, tripMeters = trip, fareCredits = fare,
            revenueCreditsPerDay = revenue, upkeepCreditsPerDay = upkeep, paybackDays = payback, warnings = warnings,
        )
    }

    // MARK: The atomic commit gate

    /**
     * Builds all of the selection or none of it. Blocked when the blueprint
     * is unsound, when the cost is more than cash and the credit still free,
     * or when it would spend into the reserve buffer; then the ledger is
     * returned as it was. Approved, it spends cash first and draws the rest
     * on credit.
     */
    fun commit(
        draft: BlueprintMultilineDraft,
        ledger: BlueprintMultilineDraftLedger,
        selection: BlueprintMultilineDraftSelection,
    ): BlueprintMultilineDraftVerdict {
        val found = issues(draft, selection)
        val priced = cost(draft, selection)
        val expected = estimate(draft, selection, priced)
        fun blocked(reasons: List<BlueprintMultilineDraftIssue>) =
            BlueprintMultilineDraftVerdict(reasons, priced, expected, ledger, emptyList(), null)
        if (found.isNotEmpty()) return blocked(found)
        val total = priced.totalCredits
        val liquidity = ledger.cashCredits + ledger.creditLimitCredits - ledger.creditDrawnCredits
        val headroom = liquidity - ledger.reserveBufferCredits
        if (total > liquidity) return blocked(listOf(BlueprintMultilineDraftIssue.InsufficientFunds(total - liquidity)))
        if (total > headroom) return blocked(listOf(BlueprintMultilineDraftIssue.ReserveBreached(total - headroom)))
        val fromCash = minOf(total, ledger.cashCredits)
        val drawn = total - fromCash
        val after = BlueprintMultilineDraftLedger(
            cashCredits = ledger.cashCredits - fromCash, creditLimitCredits = ledger.creditLimitCredits,
            creditDrawnCredits = ledger.creditDrawnCredits + drawn, reserveBufferCredits = ledger.reserveBufferCredits,
        )
        val warnings = ArrayList<BlueprintMultilineDraftWarning>()
        if (drawn > 0) warnings.add(BlueprintMultilineDraftWarning.DrawsCredit(drawn))
        warnings.addAll(expected.warnings)
        val receipt = BlueprintMultilineDraftReceipt(
            selection = selection, lineIDs = priced.lineIDs, chargedCredits = total,
            cashSpentCredits = fromCash, creditDrawnCredits = drawn, before = ledger, after = after,
        )
        return BlueprintMultilineDraftVerdict(emptyList(), priced, expected, after, warnings, receipt)
    }

    /** Undoes a commit with no fee: the ledger before it, exactly, when nothing has moved since; otherwise nothing changes. */
    fun undo(receipt: BlueprintMultilineDraftReceipt, current: BlueprintMultilineDraftLedger): BlueprintMultilineDraftUndoOutcome =
        if (current == receipt.after) BlueprintMultilineDraftUndoOutcome.Restored(receipt.before) else BlueprintMultilineDraftUndoOutcome.Stale

    // MARK: Scenarios

    /** The blueprint a scenario draws from the catalogue; `null` when it names something the catalogue does not have. */
    fun blueprint(scenario: BlueprintMultilineDraftScenario): BlueprintMultilineDraft? {
        val stations = scenario.stationIDs.map { id -> BlueprintMultilineDraftSpec.stations.firstOrNull { it.id == id } ?: return null }
        val lines = scenario.lineIDs.map { id -> BlueprintMultilineDraftSpec.lines.firstOrNull { it.id == id } ?: return null }
        return BlueprintMultilineDraft(stations, lines)
    }

    fun verdict(scenario: BlueprintMultilineDraftScenario): BlueprintMultilineDraftVerdict? =
        blueprint(scenario)?.let { commit(it, scenario.ledger, scenario.selection) }

    // MARK: Standard cases

    fun standardCases(): List<BlueprintMultilineDraftStandardCase> {
        fun segment(
            meters: Long,
            tier: BlueprintMultilineDraftElevationTier,
            water: BlueprintMultilineDraftWaterCrossing,
            tracks: BlueprintMultilineDraftTrackCount,
            land: BlueprintMultilineDraftLandClass = BlueprintMultilineDraftLandClass.NONE,
        ) = BlueprintMultilineDraftSegment(meters, tier, water, tracks, land, 0)
        fun item(name: String, value: Long, category: BlueprintMultilineDraftFactCategory) =
            BlueprintMultilineDraftStandardCase(name, value, category)
        val game = BlueprintMultilineDraftFactCategory.GAME_DEFAULT
        val exact = BlueprintMultilineDraftFactCategory.EXACT_MATH
        val dry = BlueprintMultilineDraftWaterCrossing.NONE
        val full = BlueprintMultilineDraftSpec.scenarios.firstOrNull { it.id == "fullNetworkOnCredit" }
        val fullVerdict = full?.let(::verdict)
        val fullCost = fullVerdict?.cost
        val before = full?.ledger
        val after = fullVerdict?.ledgerAfter
        var undoFee = -1L
        val receipt = fullVerdict?.receipt
        if (fullCost != null && before != null && after != null && receipt != null) {
            val refund = (before.cashCredits - after.cashCredits) + (after.creditDrawnCredits - before.creditDrawnCredits)
            undoFee = refund - fullCost.totalCredits +
                if (undo(receipt, after) == BlueprintMultilineDraftUndoOutcome.Restored(before)) 0L else 1L
        }
        val partsGap = fullCost?.let {
            it.totalCredits - (it.trackCredits + it.landCredits + it.buildingCredits + it.stationCredits + it.crossoverCredits)
        } ?: -1L
        val route = BlueprintMultilineDraftSpec.lines.take(6).fold(0L) { sum, line -> sum + line.segments.fold(0L) { inner, piece -> inner + piece.meters } }
        val ledger = BlueprintMultilineDraftLedger(5_000_000_000, 2_000_000_000, 500_000_000, 1_000_000_000)
        val underground = BlueprintMultilineDraftStation("X", BlueprintMultilineDraftElevationTier.DEEP_TUNNEL, 4, 0, 0)
        return listOf(
            item("track.atGrade.1000m.dry.single", trackCredits(segment(1_000, BlueprintMultilineDraftElevationTier.AT_GRADE, dry, BlueprintMultilineDraftTrackCount.SINGLE)), game),
            item("track.deepTunnel.1000m.dry.double", trackCredits(segment(1_000, BlueprintMultilineDraftElevationTier.DEEP_TUNNEL, dry, BlueprintMultilineDraftTrackCount.DOUBLE)), game),
            item(
                "track.highViaduct.1000m.baySea.quadruple",
                trackCredits(segment(1_000, BlueprintMultilineDraftElevationTier.HIGH_VIADUCT, BlueprintMultilineDraftWaterCrossing.BAY_SEA_BRIDGE, BlueprintMultilineDraftTrackCount.QUADRUPLE)),
                game,
            ),
            item(
                "track.deepTunnel.1000m.underwater.double",
                trackCredits(segment(1_000, BlueprintMultilineDraftElevationTier.DEEP_TUNNEL, BlueprintMultilineDraftWaterCrossing.UNDERWATER_SHIELD_TUNNEL, BlueprintMultilineDraftTrackCount.DOUBLE)),
                game,
            ),
            item("ladder.deepTunnelOverAtGrade.permille", BlueprintMultilineDraftElevationTier.DEEP_TUNNEL.baseCreditsPerMeter * 1_000 / BlueprintMultilineDraftElevationTier.AT_GRADE.baseCreditsPerMeter, game),
            item(
                "ladder.maxStack.permille",
                BlueprintMultilineDraftWaterCrossing.UNDERWATER_SHIELD_TUNNEL.permille * BlueprintMultilineDraftTrackCount.QUADRUPLE.permille / 1_000,
                game,
            ),
            item(
                "track.embankment.7m.river.double.roundsHalfUp",
                trackCredits(segment(7, BlueprintMultilineDraftElevationTier.EMBANKMENT, BlueprintMultilineDraftWaterCrossing.RIVER_BRIDGE, BlueprintMultilineDraftTrackCount.DOUBLE)),
                exact,
            ),
            item(
                "land.viaduct.1000m.urban.double",
                landCredits(segment(1_000, BlueprintMultilineDraftElevationTier.VIADUCT, dry, BlueprintMultilineDraftTrackCount.DOUBLE, BlueprintMultilineDraftLandClass.URBAN)),
                game,
            ),
            item("station.underground.4platforms", stationCredits(underground), game),
            item("funds.headroom", ledger.cashCredits + ledger.creditLimitCredits - ledger.creditDrawnCredits - ledger.reserveBufferCredits, exact),
            item("payback.ceil.1000000001over1000000", ceilDiv(1_000_000_001, 1_000_000), exact),
            item("route.catalogueL1toL6.meters", route, exact),
            item("fullNetwork.total.equalsParts", partsGap, exact),
            item("fullNetwork.ridersPerDay", fullVerdict?.estimate?.ridersPerDay ?: -1L, game),
            item("fullNetwork.tripMeters", fullVerdict?.estimate?.tripMeters ?: -1L, game),
            item("fullNetwork.undoFee", undoFee, exact),
        )
    }

    // MARK: Canonical text and digest

    /** The canonical text, one row a line, the audit's `canonical_lines`. */
    fun canonicalLines(): List<String> {
        fun join(items: List<String>) = items.joinToString(",")
        val spec = BlueprintMultilineDraftSpec
        val out = arrayListOf("decision|" + spec.DECISION + "|" + spec.TASK)
        for (tier in BlueprintMultilineDraftElevationTier.entries) {
            out.add("tier|" + tier.raw + "|" + tier.tier + "|" + tier.baseCreditsPerMeter + "|" + tier.footprintPermille)
        }
        for (water in BlueprintMultilineDraftWaterCrossing.entries) {
            out.add("water|" + water.raw + "|" + water.permille + "|" + join(water.allowedTiers.map { it.raw }))
        }
        for (tracks in BlueprintMultilineDraftTrackCount.entries) {
            out.add("tracks|" + tracks.raw + "|" + tracks.tracks + "|" + tracks.permille)
        }
        for (land in BlueprintMultilineDraftLandClass.entries) out.add("land|" + land.raw + "|" + land.creditsPerMeter)
        for (kind in BlueprintMultilineDraftCrossoverKind.entries) out.add("crossover|" + kind.raw + "|" + kind.credits)
        out.add("power|" + join(BlueprintMultilineDraftPower.entries.map { it.raw }))
        out.add("gauges|" + join(spec.legalGaugesMm.map { it.toString() }))
        for (item in spec.rates) out.add("rate|" + item.key + "|" + item.value)
        for (item in spec.stations) {
            out.add(
                "station|" + item.id + "|" + item.tier.raw + "|" + item.platformTracks + "|" + item.catchmentRiders + "|" +
                    item.existingTransfers,
            )
        }
        for (line in spec.lines) {
            out.add("line|" + line.id + "|" + line.gaugeMm + "|" + line.power.raw + "|" + line.phase.raw + "|" + join(line.stationIDs))
            line.segments.forEachIndexed { index, piece ->
                out.add(
                    "segment|" + line.id + "#" + index + "|" + piece.meters + "|" + piece.tier.raw + "|" + piece.water.raw +
                        "|" + piece.tracks.raw + "|" + piece.land.raw + "|" + piece.demolishedBuildings,
                )
            }
            for (crossover in line.crossovers) out.add("crossoverAt|" + line.id + "#" + crossover.segment + "|" + crossover.kind.raw)
        }
        for (scenario in spec.scenarios) {
            val ledger = scenario.ledger
            out.add(
                "scenario|" + scenario.id + "|" + scenario.selection.raw + "|" + join(scenario.stationIDs) + "|" + join(scenario.lineIDs) +
                    "|ledger=" + join(
                        listOf(ledger.cashCredits, ledger.creditLimitCredits, ledger.creditDrawnCredits, ledger.reserveBufferCredits)
                            .map { it.toString() },
                    ),
            )
            val result = verdict(scenario)
            if (result == null) {
                out.add("verdict|" + scenario.id + "|unknown")
                continue
            }
            val cost = result.cost
            val estimate = result.estimate
            val after = result.ledgerAfter
            out.add("verdict|" + scenario.id + "|" + join(result.codes))
            out.add(
                "cost|" + scenario.id + "|" + join(cost.lineIDs) + "|" +
                    listOf(cost.trackCredits, cost.landCredits, cost.buildingCredits, cost.stationCredits, cost.crossoverCredits, cost.totalCredits)
                        .joinToString("|"),
            )
            out.add(
                "estimate|" + scenario.id + "|" +
                    listOf(
                        estimate.ridersPerDay, estimate.tripMeters, estimate.fareCredits, estimate.revenueCreditsPerDay,
                        estimate.upkeepCreditsPerDay, estimate.netCreditsPerDay,
                    ).joinToString("|") +
                    "|" + (estimate.paybackDays?.toString() ?: "-"),
            )
            out.add(
                "after|" + scenario.id + "|" +
                    join(listOf(after.cashCredits, after.creditLimitCredits, after.creditDrawnCredits, after.reserveBufferCredits).map { it.toString() }) +
                    "|" + (if (result.warnings.isEmpty()) "-" else join(result.warnings.map { it.code })),
            )
        }
        for (item in standardCases()) out.add("case|" + item.name + "|" + item.value + "|" + item.category.raw)
        for (fact in spec.facts) out.add("fact|" + fact.key + "|" + fact.category.raw)
        return out
    }

    fun fnv1a64(text: String): ULong {
        var value = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.toByteArray(Charsets.UTF_8)) {
            value = value xor (byte.toInt() and 0xFF).toULong()
            value *= 0x0000_0100_0000_01B3uL
        }
        return value
    }

    /** The digest of the canonical text. */
    fun digest(): ULong = fnv1a64(canonicalLines().joinToString("\n"))

    /** The digest as sixteen upper-case hex digits. */
    fun hex(value: ULong): String = value.toString(16).uppercase().padStart(16, '0')
}
