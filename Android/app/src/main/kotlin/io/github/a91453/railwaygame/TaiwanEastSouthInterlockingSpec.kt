package io.github.a91453.railwaygame

import kotlin.math.abs

/*
 * Decision 2098 (Android port of iOS decision 1510, TAIWAN-EAST-SOUTH-SINGLE-TRACK-INTERLOCKING-SPEC):
 * the Taiwan Railway's east coast corridor, the 臺東線 (花蓮–臺東) and the 南迴線
 * (臺東–枋寮), as one value-type corridor, and the interlocking, siding, priority
 * and meet-shift rules a timetable on it is checked against.
 *
 * Rules and data only, in whole numbers: seconds, millimetres, percent and score
 * points. Nothing here lays track, reads the world or runs a train; GameCore is
 * untouched. The engine is `TaiwanEastSouthInterlockingEngine.kt`.
 *
 * Value by value the same as `Sources/GamePresentation/TaiwanEastSouthInterlockingSpec.swift`.
 * `TaiwanEastSouthInterlockingEngineTest` reads the Swift files and holds this one
 * to them, so change the two together.
 */

/** Where a value comes from (decision 1510). */
internal enum class EastSouthValueSource(val rawValue: String) {
    /** A unit or a value derived by arithmetic. */
    EXACT_MATH("exactMath"),

    /** A public fact about the line. */
    PUBLIC_RAILWAY_FACT("publicRailwayFact"),

    /** A representative value still to be tuned. */
    GAME_DEFAULT("gameDefault"),
}

/** A named whole-number constant of the rules. */
internal data class EastSouthConstant(
    val name: String,
    val value: Int,
    val unit: String,
    val source: EastSouthValueSource,
)

/** Which line a node belongs to. */
internal enum class EastSouthLine(val rawValue: String) {
    /** 臺東線, 花蓮–臺東. */
    TAITUNG_LINE("taitungLine"),

    /** 南迴線, 臺東–枋寮. */
    SOUTH_LINK_LINE("southLinkLine"),
}

/** Single or double main track between two neighbouring nodes. */
internal enum class EastSouthTrackKind(val rawValue: String) {
    SINGLE_TRACK("singleTrack"),
    DOUBLE_TRACK("doubleTrack"),
}

/** Where a consist that has ended its service must be cleared to. */
internal enum class EastSouthClearanceTarget(val rawValue: String) {
    /** Not a clearance point. */
    NONE("none"),

    /** A depot section (機務段或機務分段) next to the station. */
    DEPOT_SECTION("depotSection"),

    /** A dedicated stabling siding (專屬留置線). */
    STABLING_SIDING("stablingSiding"),
}

/** A station or signal post of the corridor, in corridor order from 花蓮. */
internal data class EastSouthNode(
    /** Position from 花蓮 (0) to 枋寮. */
    val index: Int,
    val name: String,
    val line: EastSouthLine,
    /** A signal post or signal station: trains meet, passengers do not board. */
    val isSignalPost: Boolean,
    /** Main tracks through the node (2 at a double-track end). */
    val mainTracks: Int,
    /** Side tracks a train can stand on to meet or be overtaken. */
    val sidingTracks: Int,
    /** Effective standing length of the shortest side track in mm, 0 when there is none. */
    val sidingEffectiveLengthMM: Int,
    /** A terminal where ended consists must be cleared off the platform tracks (花蓮, 玉里, 臺東, 枋寮). */
    val isTerminalClearanceStation: Boolean,
    val clearanceTarget: EastSouthClearanceTarget,
    /** The source of the track counts and length. */
    val source: EastSouthValueSource,
) {
    val totalTracks: Int get() = mainTracks + sidingTracks
}

/** The stretch between two neighbouring nodes. */
internal data class EastSouthSegment(
    val from: String,
    val to: String,
    val kind: EastSouthTrackKind,
    /** One-way standard running time of a local train, seconds. */
    val localRunSec: Int,
    val kindSource: EastSouthValueSource,
    val runSource: EastSouthValueSource,
)

/** The four train classes, highest priority first. */
internal enum class EastSouthTier(val rawValue: String) {
    /** 普悠瑪、太魯閣、EMU3000 新自強. */
    EXPRESS_TILT("expressTilt"),

    /** PP 自強、觀光列車. */
    LIMITED_EXPRESS("limitedExpress"),

    /** 莒光號. */
    SEMI_EXPRESS("semiExpress"),

    /** 區間車. */
    LOCAL("local"),
}

/** A class's priority weight and running time. */
internal data class EastSouthTierRule(
    val tier: EastSouthTier,
    /** Weight in the meet-shift delay score. */
    val weight: Int,
    /** Running time as a percentage of the local's, rounded up. */
    val runPercent: Int,
    val source: EastSouthValueSource,
)

/** A consist the siding check knows. */
internal data class EastSouthConsist(
    val id: String,
    val displayName: String,
    val tier: EastSouthTier,
    /** Vehicles, locomotives included. */
    val cars: Int,
    /** `cars × nominalCarLengthMM`. */
    val lengthMM: Int,
    val source: EastSouthValueSource,
)

/** Which way a train runs along the corridor. */
internal enum class EastSouthDirection(val rawValue: String) {
    /** 花蓮 → 臺東 → 枋寮 (index rising, "south"). */
    TOWARD_FANGLIAO("towardFangliao"),

    /** 枋寮 → 臺東 → 花蓮 (index falling, "north"). */
    TOWARD_HUALIEN("towardHualien"),
}

/** Which track a train stands on at a stop. */
internal enum class EastSouthTrackUse(val rawValue: String) {
    MAIN("main"),
    SIDING("siding"),
}

/** One timetable entry of a run. */
internal data class EastSouthStop(
    val node: String,
    val arrSec: Int,
    val depSec: Int,
    val track: EastSouthTrackUse,
)

/** A train's run, its stops at neighbouring nodes in running order. */
internal data class EastSouthRun(
    val train: String,
    val consist: String,
    val stops: List<EastSouthStop>,
    /** The run ends its service at its last stop. */
    val isServiceEnded: Boolean,
    /** An ended consist leaves the platform track to its clearance target at the last stop's [EastSouthStop.depSec]; otherwise it stands there for good. */
    val clearedToStabling: Boolean,
)

/** A timetable scenario: runs checked together. */
internal data class EastSouthTimetableScenario(
    val id: String,
    val title: String,
    val runs: List<EastSouthRun>,
)

/** One of the two trains of a planned meet, with its plan at the meet station. */
internal data class EastSouthMeetTrain(
    val train: String,
    val consist: String,
    val plannedArrivalSec: Int,
    val plannedDepartureSec: Int,
)

/** A planned meet and the delay one of its trains runs late by. */
internal data class EastSouthMeetShiftScenario(
    val id: String,
    val title: String,
    val originalMeet: String,
    val towardFangliao: EastSouthMeetTrain,
    val towardHualien: EastSouthMeetTrain,
    val delayedTrain: EastSouthDirection,
    val delaySec: Int,
)

/** One of two same-direction trains leaving the first node of a path. */
internal data class EastSouthOvertakeTrain(
    val train: String,
    val consist: String,
    val departureSec: Int,
)

/** A slower leader and a follower over neighbouring nodes. */
internal data class EastSouthOvertakeScenario(
    val id: String,
    val title: String,
    val path: List<String>,
    val leader: EastSouthOvertakeTrain,
    val follower: EastSouthOvertakeTrain,
)

/** The kind of input a scenario holds. */
internal enum class EastSouthScenarioKind(val rawValue: String) {
    TIMETABLE("timetable"),
    MEET_SHIFT("meetShift"),
    OVERTAKE("overtake"),
}

/** The index of the twelve scenarios. */
internal data class EastSouthScenarioEntry(
    val id: String,
    val title: String,
    val kind: EastSouthScenarioKind,
)

/** A standard case: a scenario, small overrides and the exact output. */
internal data class EastSouthStandardCase(
    val id: String,
    val scenario: String,
    /** Meet-shift scenarios: the delay used instead of the scenario's. */
    val delaySecOverride: Int?,
    /** Timetable scenarios: seconds added to every time of the last run. */
    val timeShiftLastRunSec: Int,
    /** Timetable scenarios: every ended consist is cleared to stabling. */
    val clearIdleTrains: Boolean,
    val expected: String,
)

/** The corridor's nodes and segments, so tests can check a changed copy. */
internal data class EastSouthTopology(
    val nodes: List<EastSouthNode>,
    val segments: List<EastSouthSegment>,
) {
    fun node(named: String): EastSouthNode? = nodes.firstOrNull { it.name == named }

    /** The segment between two neighbouring indices, in either order. */
    fun segment(between: Int, and: Int): EastSouthSegment? {
        val low = minOf(between, and)
        if (abs(between - and) != 1 || low < 0 || low >= segments.size) return null
        return segments[low]
    }

    companion object {
        val registry = EastSouthTopology(
            nodes = TaiwanEastSouthInterlockingRegistry.nodes,
            segments = TaiwanEastSouthInterlockingRegistry.segments,
        )
    }
}

/** The corridor, constants, consists, classes, scenarios and standard cases (decision 1510). */
internal object TaiwanEastSouthInterlockingRegistry {
    const val DECISION = 1510
    const val SPEC_ID = "TAIWAN-EAST-SOUTH-SINGLE-TRACK-INTERLOCKING-SPEC"

    val constants: List<EastSouthConstant> = listOf(
        EastSouthConstant(name = "headwayBufferSec", value = 180, unit = "s", source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthConstant(name = "opposingClearanceSec", value = 60, unit = "s", source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthConstant(name = "berthSafetyMarginMM", value = 10_000, unit = "mm", source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthConstant(name = "meetShiftPenaltyScore", value = 240, unit = "score", source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthConstant(name = "stationDwellSec", value = 30, unit = "s", source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthConstant(name = "nominalCarLengthMM", value = 20_000, unit = "mm", source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthConstant(name = "minimumMeetTracks", value = 2, unit = "tracks", source = EastSouthValueSource.EXACT_MATH),
        EastSouthConstant(name = "percentDenominator", value = 100, unit = "percent", source = EastSouthValueSource.EXACT_MATH),
    )

    fun constant(name: String): Int = constants.firstOrNull { it.name == name }?.value ?: 0

    val headwayBufferSec: Int get() = constant("headwayBufferSec")
    val opposingClearanceSec: Int get() = constant("opposingClearanceSec")
    val berthSafetyMarginMM: Int get() = constant("berthSafetyMarginMM")
    val meetShiftPenaltyScore: Int get() = constant("meetShiftPenaltyScore")
    val stationDwellSec: Int get() = constant("stationDwellSec")
    val nominalCarLengthMM: Int get() = constant("nominalCarLengthMM")
    val minimumMeetTracks: Int get() = constant("minimumMeetTracks")
    val percentDenominator: Int get() = constant("percentDenominator")

    /**
     * Twenty-three nodes, 花蓮 to 枋寮: thirteen of the 臺東線 and ten of the
     * 南迴線, the three signal posts of the 枋野 stretch included.
     */
    val nodes: List<EastSouthNode> = listOf(
        EastSouthNode(index = 0, name = "花蓮", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 2, sidingTracks = 4, sidingEffectiveLengthMM = 340_000, isTerminalClearanceStation = true, clearanceTarget = EastSouthClearanceTarget.DEPOT_SECTION, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 1, name = "吉安", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 2, sidingTracks = 1, sidingEffectiveLengthMM = 300_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 2, name = "壽豐", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 1, sidingEffectiveLengthMM = 280_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 3, name = "鳳林", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 2, sidingEffectiveLengthMM = 300_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 4, name = "光復", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 2, sidingEffectiveLengthMM = 300_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 5, name = "瑞穗", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 2, sidingEffectiveLengthMM = 300_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 6, name = "玉里", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 2, sidingTracks = 2, sidingEffectiveLengthMM = 340_000, isTerminalClearanceStation = true, clearanceTarget = EastSouthClearanceTarget.DEPOT_SECTION, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 7, name = "東竹", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 1, sidingEffectiveLengthMM = 220_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 8, name = "富里", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 1, sidingEffectiveLengthMM = 260_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 9, name = "池上", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 2, sidingEffectiveLengthMM = 300_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 10, name = "關山", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 2, sidingEffectiveLengthMM = 300_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 11, name = "鹿野", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 1, sidingEffectiveLengthMM = 280_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 12, name = "臺東", line = EastSouthLine.TAITUNG_LINE, isSignalPost = false, mainTracks = 2, sidingTracks = 3, sidingEffectiveLengthMM = 340_000, isTerminalClearanceStation = true, clearanceTarget = EastSouthClearanceTarget.DEPOT_SECTION, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 13, name = "康樂", line = EastSouthLine.SOUTH_LINK_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 1, sidingEffectiveLengthMM = 260_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 14, name = "知本", line = EastSouthLine.SOUTH_LINK_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 2, sidingEffectiveLengthMM = 300_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 15, name = "太麻里", line = EastSouthLine.SOUTH_LINK_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 1, sidingEffectiveLengthMM = 280_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 16, name = "金崙", line = EastSouthLine.SOUTH_LINK_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 1, sidingEffectiveLengthMM = 240_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 17, name = "大武", line = EastSouthLine.SOUTH_LINK_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 2, sidingEffectiveLengthMM = 280_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 18, name = "古莊號誌", line = EastSouthLine.SOUTH_LINK_LINE, isSignalPost = true, mainTracks = 2, sidingTracks = 0, sidingEffectiveLengthMM = 0, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 19, name = "中央號誌", line = EastSouthLine.SOUTH_LINK_LINE, isSignalPost = true, mainTracks = 2, sidingTracks = 0, sidingEffectiveLengthMM = 0, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 20, name = "枋野", line = EastSouthLine.SOUTH_LINK_LINE, isSignalPost = true, mainTracks = 1, sidingTracks = 2, sidingEffectiveLengthMM = 300_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 21, name = "枋山", line = EastSouthLine.SOUTH_LINK_LINE, isSignalPost = false, mainTracks = 1, sidingTracks = 1, sidingEffectiveLengthMM = 280_000, isTerminalClearanceStation = false, clearanceTarget = EastSouthClearanceTarget.NONE, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthNode(index = 22, name = "枋寮", line = EastSouthLine.SOUTH_LINK_LINE, isSignalPost = false, mainTracks = 2, sidingTracks = 2, sidingEffectiveLengthMM = 320_000, isTerminalClearanceStation = true, clearanceTarget = EastSouthClearanceTarget.STABLING_SIDING, source = EastSouthValueSource.GAME_DEFAULT),
    )

    /** Twenty-two segments between neighbouring nodes, 花蓮 to 枋寮. */
    val segments: List<EastSouthSegment> = listOf(
        EastSouthSegment(from = "花蓮", to = "吉安", kind = EastSouthTrackKind.DOUBLE_TRACK, localRunSec = 300, kindSource = EastSouthValueSource.PUBLIC_RAILWAY_FACT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "吉安", to = "壽豐", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 1_080, kindSource = EastSouthValueSource.GAME_DEFAULT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "壽豐", to = "鳳林", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 1_200, kindSource = EastSouthValueSource.GAME_DEFAULT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "鳳林", to = "光復", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 720, kindSource = EastSouthValueSource.GAME_DEFAULT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "光復", to = "瑞穗", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 1_320, kindSource = EastSouthValueSource.GAME_DEFAULT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "瑞穗", to = "玉里", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 1_440, kindSource = EastSouthValueSource.GAME_DEFAULT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "玉里", to = "東竹", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 900, kindSource = EastSouthValueSource.GAME_DEFAULT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "東竹", to = "富里", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 540, kindSource = EastSouthValueSource.GAME_DEFAULT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "富里", to = "池上", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 720, kindSource = EastSouthValueSource.GAME_DEFAULT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "池上", to = "關山", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 600, kindSource = EastSouthValueSource.GAME_DEFAULT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "關山", to = "鹿野", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 960, kindSource = EastSouthValueSource.GAME_DEFAULT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "鹿野", to = "臺東", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 1_080, kindSource = EastSouthValueSource.GAME_DEFAULT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "臺東", to = "康樂", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 360, kindSource = EastSouthValueSource.PUBLIC_RAILWAY_FACT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "康樂", to = "知本", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 420, kindSource = EastSouthValueSource.PUBLIC_RAILWAY_FACT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "知本", to = "太麻里", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 720, kindSource = EastSouthValueSource.PUBLIC_RAILWAY_FACT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "太麻里", to = "金崙", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 660, kindSource = EastSouthValueSource.PUBLIC_RAILWAY_FACT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "金崙", to = "大武", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 1_200, kindSource = EastSouthValueSource.PUBLIC_RAILWAY_FACT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "大武", to = "古莊號誌", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 300, kindSource = EastSouthValueSource.PUBLIC_RAILWAY_FACT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "古莊號誌", to = "中央號誌", kind = EastSouthTrackKind.DOUBLE_TRACK, localRunSec = 600, kindSource = EastSouthValueSource.GAME_DEFAULT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "中央號誌", to = "枋野", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 600, kindSource = EastSouthValueSource.PUBLIC_RAILWAY_FACT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "枋野", to = "枋山", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 480, kindSource = EastSouthValueSource.PUBLIC_RAILWAY_FACT, runSource = EastSouthValueSource.GAME_DEFAULT),
        EastSouthSegment(from = "枋山", to = "枋寮", kind = EastSouthTrackKind.SINGLE_TRACK, localRunSec = 720, kindSource = EastSouthValueSource.PUBLIC_RAILWAY_FACT, runSource = EastSouthValueSource.GAME_DEFAULT),
    )

    /** The four classes: weight 4 to 1, running time 80 % to 100 % of a local's. */
    val tiers: List<EastSouthTierRule> = listOf(
        EastSouthTierRule(tier = EastSouthTier.EXPRESS_TILT, weight = 4, runPercent = 80, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthTierRule(tier = EastSouthTier.LIMITED_EXPRESS, weight = 3, runPercent = 85, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthTierRule(tier = EastSouthTier.SEMI_EXPRESS, weight = 2, runPercent = 90, source = EastSouthValueSource.GAME_DEFAULT),
        EastSouthTierRule(tier = EastSouthTier.LOCAL, weight = 1, runPercent = 100, source = EastSouthValueSource.GAME_DEFAULT),
    )

    /** The consists, each `cars × nominalCarLengthMM` long. */
    val consists: List<EastSouthConsist> = listOf(
        EastSouthConsist(id = "emu3000x12", displayName = "EMU3000 新自強 12 節", tier = EastSouthTier.EXPRESS_TILT, cars = 12, lengthMM = 240_000, source = EastSouthValueSource.EXACT_MATH),
        EastSouthConsist(id = "temu2000x8", displayName = "TEMU2000 普悠瑪 8 節", tier = EastSouthTier.EXPRESS_TILT, cars = 8, lengthMM = 160_000, source = EastSouthValueSource.EXACT_MATH),
        EastSouthConsist(id = "temu1000x8", displayName = "TEMU1000 太魯閣 8 節", tier = EastSouthTier.EXPRESS_TILT, cars = 8, lengthMM = 160_000, source = EastSouthValueSource.EXACT_MATH),
        EastSouthConsist(id = "pushPullx14", displayName = "PP 自強 14 輛（含兩端機車）", tier = EastSouthTier.LIMITED_EXPRESS, cars = 14, lengthMM = 280_000, source = EastSouthValueSource.EXACT_MATH),
        EastSouthConsist(id = "chukuangx9", displayName = "莒光號 9 輛（含機車）", tier = EastSouthTier.SEMI_EXPRESS, cars = 9, lengthMM = 180_000, source = EastSouthValueSource.EXACT_MATH),
        EastSouthConsist(id = "localx5", displayName = "區間車 5 節", tier = EastSouthTier.LOCAL, cars = 5, lengthMM = 100_000, source = EastSouthValueSource.EXACT_MATH),
    )

    fun consist(id: String): EastSouthConsist? = consists.firstOrNull { it.id == id }

    fun rule(forTier: EastSouthTier): EastSouthTierRule? = tiers.firstOrNull { it.tier == forTier }

    /** The twelve scenarios. */
    val scenarios: List<EastSouthScenarioEntry> = listOf(
        EastSouthScenarioEntry(id = "S01", title = "玉里–東竹–富里單線正常交會", kind = EastSouthScenarioKind.TIMETABLE),
        EastSouthScenarioEntry(id = "S02", title = "12 節 EMU3000 誤入東竹短股道", kind = EastSouthScenarioKind.TIMETABLE),
        EastSouthScenarioEntry(id = "S03", title = "古莊／中央號誌雙線段對向交會", kind = EastSouthScenarioKind.TIMETABLE),
        EastSouthScenarioEntry(id = "S04", title = "知本–太麻里單線對向區間重疊", kind = EastSouthScenarioKind.TIMETABLE),
        EastSouthScenarioEntry(id = "S05", title = "光復–瑞穗同向追尾閉塞違規", kind = EastSouthScenarioKind.TIMETABLE),
        EastSouthScenarioEntry(id = "S06", title = "太魯閣於瑞穗超越區間車", kind = EastSouthScenarioKind.OVERTAKE),
        EastSouthScenarioEntry(id = "S07", title = "普悠瑪延誤 480 秒交會由關山移至池上", kind = EastSouthScenarioKind.MEET_SHIFT),
        EastSouthScenarioEntry(id = "S08", title = "普悠瑪小延誤 60 秒維持關山交會", kind = EastSouthScenarioKind.MEET_SHIFT),
        EastSouthScenarioEntry(id = "S09", title = "臺東終到停班車佔進站股道", kind = EastSouthScenarioKind.TIMETABLE),
        EastSouthScenarioEntry(id = "S10", title = "花蓮–吉安雙線對向放行", kind = EastSouthScenarioKind.TIMETABLE),
        EastSouthScenarioEntry(id = "S11", title = "富里股道全滿溢位", kind = EastSouthScenarioKind.TIMETABLE),
        EastSouthScenarioEntry(id = "S12", title = "金崙一帶 PP 自強無可容交會股道", kind = EastSouthScenarioKind.MEET_SHIFT),
    )

    val timetableScenarios: List<EastSouthTimetableScenario> = listOf(
        EastSouthTimetableScenario(
            id = "S01",
            title = "玉里–東竹–富里單線正常交會",
            runs = listOf(
                EastSouthRun(
                    train = "區間車南下",
                    consist = "localx5",
                    stops = listOf(
                        EastSouthStop(node = "玉里", arrSec = 30_000, depSec = 30_000, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "東竹", arrSec = 30_900, depSec = 31_260, track = EastSouthTrackUse.SIDING),
                        EastSouthStop(node = "富里", arrSec = 31_800, depSec = 31_800, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
                EastSouthRun(
                    train = "普悠瑪北上",
                    consist = "temu2000x8",
                    stops = listOf(
                        EastSouthStop(node = "富里", arrSec = 30_600, depSec = 30_600, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "東竹", arrSec = 31_032, depSec = 31_032, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "玉里", arrSec = 31_752, depSec = 31_752, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
            ),
        ),
        EastSouthTimetableScenario(
            id = "S02",
            title = "12 節 EMU3000 誤入東竹短股道",
            runs = listOf(
                EastSouthRun(
                    train = "區間車南下",
                    consist = "localx5",
                    stops = listOf(
                        EastSouthStop(node = "玉里", arrSec = 30_300, depSec = 30_300, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "東竹", arrSec = 31_200, depSec = 31_200, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "富里", arrSec = 31_740, depSec = 31_740, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
                EastSouthRun(
                    train = "EMU3000北上",
                    consist = "emu3000x12",
                    stops = listOf(
                        EastSouthStop(node = "富里", arrSec = 30_600, depSec = 30_600, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "東竹", arrSec = 31_032, depSec = 31_300, track = EastSouthTrackUse.SIDING),
                        EastSouthStop(node = "玉里", arrSec = 32_020, depSec = 32_020, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
            ),
        ),
        EastSouthTimetableScenario(
            id = "S03",
            title = "古莊／中央號誌雙線段對向交會",
            runs = listOf(
                EastSouthRun(
                    train = "EMU3000往枋寮",
                    consist = "emu3000x12",
                    stops = listOf(
                        EastSouthStop(node = "大武", arrSec = 50_000, depSec = 50_000, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "古莊號誌", arrSec = 50_240, depSec = 50_240, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "中央號誌", arrSec = 50_720, depSec = 50_720, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "枋野", arrSec = 51_200, depSec = 51_200, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
                EastSouthRun(
                    train = "普悠瑪往臺東",
                    consist = "temu2000x8",
                    stops = listOf(
                        EastSouthStop(node = "枋野", arrSec = 50_100, depSec = 50_100, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "中央號誌", arrSec = 50_580, depSec = 50_580, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "古莊號誌", arrSec = 51_060, depSec = 51_060, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "大武", arrSec = 51_300, depSec = 51_300, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
            ),
        ),
        EastSouthTimetableScenario(
            id = "S04",
            title = "知本–太麻里單線對向區間重疊",
            runs = listOf(
                EastSouthRun(
                    train = "區間車往枋寮",
                    consist = "localx5",
                    stops = listOf(
                        EastSouthStop(node = "知本", arrSec = 40_000, depSec = 40_000, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "太麻里", arrSec = 40_720, depSec = 40_720, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
                EastSouthRun(
                    train = "莒光往臺東",
                    consist = "chukuangx9",
                    stops = listOf(
                        EastSouthStop(node = "太麻里", arrSec = 40_500, depSec = 40_500, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "知本", arrSec = 41_148, depSec = 41_148, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
            ),
        ),
        EastSouthTimetableScenario(
            id = "S05",
            title = "光復–瑞穗同向追尾閉塞違規",
            runs = listOf(
                EastSouthRun(
                    train = "區間車南下",
                    consist = "localx5",
                    stops = listOf(
                        EastSouthStop(node = "光復", arrSec = 32_400, depSec = 32_400, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "瑞穗", arrSec = 33_720, depSec = 33_720, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
                EastSouthRun(
                    train = "太魯閣南下",
                    consist = "temu1000x8",
                    stops = listOf(
                        EastSouthStop(node = "光復", arrSec = 32_520, depSec = 32_520, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "瑞穗", arrSec = 33_576, depSec = 33_576, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
            ),
        ),
        EastSouthTimetableScenario(
            id = "S09",
            title = "臺東終到停班車佔進站股道",
            runs = listOf(
                EastSouthRun(
                    train = "區間車終到臺東",
                    consist = "localx5",
                    stops = listOf(
                        EastSouthStop(node = "鹿野", arrSec = 60_000, depSec = 60_000, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "臺東", arrSec = 61_080, depSec = 61_380, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = true,
                    clearedToStabling = false,
                ),
                EastSouthRun(
                    train = "自強往枋寮",
                    consist = "emu3000x12",
                    stops = listOf(
                        EastSouthStop(node = "鹿野", arrSec = 61_500, depSec = 61_500, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "臺東", arrSec = 62_364, depSec = 62_424, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "康樂", arrSec = 62_712, depSec = 62_712, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
            ),
        ),
        EastSouthTimetableScenario(
            id = "S10",
            title = "花蓮–吉安雙線對向放行",
            runs = listOf(
                EastSouthRun(
                    train = "太魯閣南下",
                    consist = "temu1000x8",
                    stops = listOf(
                        EastSouthStop(node = "花蓮", arrSec = 20_000, depSec = 20_000, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "吉安", arrSec = 20_240, depSec = 20_240, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
                EastSouthRun(
                    train = "區間車北上",
                    consist = "localx5",
                    stops = listOf(
                        EastSouthStop(node = "吉安", arrSec = 20_100, depSec = 20_100, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "花蓮", arrSec = 20_400, depSec = 20_400, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
            ),
        ),
        EastSouthTimetableScenario(
            id = "S11",
            title = "富里股道全滿溢位",
            runs = listOf(
                EastSouthRun(
                    train = "區間車南下",
                    consist = "localx5",
                    stops = listOf(
                        EastSouthStop(node = "東竹", arrSec = 45_000, depSec = 45_000, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "富里", arrSec = 45_540, depSec = 46_420, track = EastSouthTrackUse.SIDING),
                        EastSouthStop(node = "池上", arrSec = 47_140, depSec = 47_140, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
                EastSouthRun(
                    train = "普悠瑪北上",
                    consist = "temu2000x8",
                    stops = listOf(
                        EastSouthStop(node = "池上", arrSec = 45_300, depSec = 45_300, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "富里", arrSec = 45_876, depSec = 46_380, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "東竹", arrSec = 46_812, depSec = 46_812, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
                EastSouthRun(
                    train = "莒光北上",
                    consist = "chukuangx9",
                    stops = listOf(
                        EastSouthStop(node = "池上", arrSec = 45_700, depSec = 45_700, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "富里", arrSec = 46_348, depSec = 46_600, track = EastSouthTrackUse.MAIN),
                        EastSouthStop(node = "東竹", arrSec = 47_086, depSec = 47_086, track = EastSouthTrackUse.MAIN),
                    ),
                    isServiceEnded = false,
                    clearedToStabling = false,
                ),
            ),
        ),
    )

    val meetShiftScenarios: List<EastSouthMeetShiftScenario> = listOf(
        EastSouthMeetShiftScenario(
            id = "S07",
            title = "普悠瑪延誤 480 秒交會由關山移至池上",
            originalMeet = "關山",
            towardFangliao = EastSouthMeetTrain(train = "普悠瑪南下", consist = "temu2000x8", plannedArrivalSec = 36_000, plannedDepartureSec = 36_030),
            towardHualien = EastSouthMeetTrain(train = "區間車北上", consist = "localx5", plannedArrivalSec = 35_100, plannedDepartureSec = 36_060),
            delayedTrain = EastSouthDirection.TOWARD_FANGLIAO,
            delaySec = 480,
        ),
        EastSouthMeetShiftScenario(
            id = "S08",
            title = "普悠瑪小延誤 60 秒維持關山交會",
            originalMeet = "關山",
            towardFangliao = EastSouthMeetTrain(train = "普悠瑪南下", consist = "temu2000x8", plannedArrivalSec = 36_000, plannedDepartureSec = 36_030),
            towardHualien = EastSouthMeetTrain(train = "區間車北上", consist = "localx5", plannedArrivalSec = 35_100, plannedDepartureSec = 36_060),
            delayedTrain = EastSouthDirection.TOWARD_FANGLIAO,
            delaySec = 60,
        ),
        EastSouthMeetShiftScenario(
            id = "S12",
            title = "金崙一帶 PP 自強無可容交會股道",
            originalMeet = "金崙",
            towardFangliao = EastSouthMeetTrain(train = "EMU3000往枋寮", consist = "emu3000x12", plannedArrivalSec = 70_000, plannedDepartureSec = 70_030),
            towardHualien = EastSouthMeetTrain(train = "PP自強往臺東", consist = "pushPullx14", plannedArrivalSec = 69_800, plannedDepartureSec = 70_090),
            delayedTrain = EastSouthDirection.TOWARD_FANGLIAO,
            delaySec = 300,
        ),
    )

    val overtakeScenarios: List<EastSouthOvertakeScenario> = listOf(
        EastSouthOvertakeScenario(
            id = "S06",
            title = "太魯閣於瑞穗超越區間車",
            path = listOf("光復", "瑞穗", "玉里"),
            leader = EastSouthOvertakeTrain(train = "區間車南下", consist = "localx5", departureSec = 32_400),
            follower = EastSouthOvertakeTrain(train = "太魯閣南下", consist = "temu1000x8", departureSec = 32_880),
        ),
    )

    /** The sixteen standard cases and their exact outputs. */
    val standardCases: List<EastSouthStandardCase> = listOf(
        EastSouthStandardCase(id = "C01", scenario = "S01", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "OK"),
        EastSouthStandardCase(id = "C02", scenario = "S02", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "sidingLengthExceeded(東竹,EMU3000北上,need=250000,have=220000)"),
        EastSouthStandardCase(id = "C03", scenario = "S03", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "OK"),
        EastSouthStandardCase(id = "C04", scenario = "S04", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "singleTrackOpposingOverlap(知本-太麻里,區間車往枋寮,莒光往臺東,overlap=280)"),
        EastSouthStandardCase(id = "C05", scenario = "S05", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "sameDirectionHeadwayViolation(光復-瑞穗,區間車南下,太魯閣南下,gap=-144)"),
        EastSouthStandardCase(id = "C06", scenario = "S06", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "overtakeAt station=瑞穗 hold=396"),
        EastSouthStandardCase(id = "C07", scenario = "S07", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "shiftMeetNorth meet=池上 score=2160 keep=2400 north=2160 south=5358"),
        EastSouthStandardCase(id = "C08", scenario = "S08", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "keepOriginalMeet meet=關山 score=300 keep=300 north=1320 south=3258"),
        EastSouthStandardCase(id = "C09", scenario = "S09", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "terminalThroatOccupiedByIdleTrain(臺東,idle=區間車終到臺東,blocked=自強往枋寮,clearTo=depotSection@臺東)"),
        EastSouthStandardCase(id = "C10", scenario = "S10", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "OK"),
        EastSouthStandardCase(id = "C11", scenario = "S11", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "stationCapacityExceeded(富里,at=46348,trains=3,tracks=2)"),
        EastSouthStandardCase(id = "C12", scenario = "S12", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "blockedNoPassingSiding meet=none score=none keep=blocked north=blocked south=blocked"),
        EastSouthStandardCase(id = "C13", scenario = "S07", delaySecOverride = 264, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "keepOriginalMeet meet=關山 score=1320 keep=1320 north=1320 south=4278"),
        EastSouthStandardCase(id = "C14", scenario = "S07", delaySecOverride = 265, timeShiftLastRunSec = 0, clearIdleTrains = false, expected = "shiftMeetNorth meet=池上 score=1320 keep=1325 north=1320 south=4283"),
        EastSouthStandardCase(id = "C15", scenario = "S04", delaySecOverride = null, timeShiftLastRunSec = 280, clearIdleTrains = false, expected = "OK"),
        EastSouthStandardCase(id = "C16", scenario = "S09", delaySecOverride = null, timeShiftLastRunSec = 0, clearIdleTrains = true, expected = "OK"),
    )
}
