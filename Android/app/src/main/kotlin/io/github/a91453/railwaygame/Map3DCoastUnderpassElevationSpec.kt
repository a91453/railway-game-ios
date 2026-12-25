package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DCoastUnderpassBasis.EXACT_MATH
import io.github.a91453.railwaygame.Map3DCoastUnderpassBasis.GAME_DEFAULT
import io.github.a91453.railwaygame.Map3DCoastUnderpassBasis.INHERITED_DECISION
import io.github.a91453.railwaygame.Map3DCoastUnderpassCaseInput.CoastDatum
import io.github.a91453.railwaygame.Map3DCoastUnderpassCaseInput.PierAvoidance
import io.github.a91453.railwaygame.Map3DCoastUnderpassCaseInput.PierMerge
import io.github.a91453.railwaygame.Map3DCoastUnderpassCaseInput.TerminalIndex
import io.github.a91453.railwaygame.Map3DCoastUnderpassCaseInput.Underpass
import io.github.a91453.railwaygame.Map3DCoastUnderpassRegion.HONG_KONG
import io.github.a91453.railwaygame.Map3DCoastUnderpassRegion.JAPAN
import io.github.a91453.railwaygame.Map3DCoastUnderpassRegion.TAIWAN
import io.github.a91453.railwaygame.Map3DCoastUnderpassUnit.COUNT
import io.github.a91453.railwaygame.Map3DCoastUnderpassUnit.MILLIMETRE
import io.github.a91453.railwaygame.Map3DCoastUnderpassUnit.PERMILLE
import io.github.a91453.railwaygame.Map3DCoastWaterKind.CLOSED_LAKE
import io.github.a91453.railwaygame.Map3DCoastWaterKind.OPEN_SEA
import io.github.a91453.railwaygame.Map3DCoastWaterKind.RIVER
import io.github.a91453.railwaygame.Map3DPierOwner.RAILWAY
import io.github.a91453.railwaygame.Map3DPierOwner.ROAD
import io.github.a91453.railwaygame.Map3DTerminalEntryDirection.DOWNBOUND
import io.github.a91453.railwaygame.Map3DTerminalEntryDirection.UPBOUND
import io.github.a91453.railwaygame.Map3DTerminalTrackKind.DEAD_END_TERMINUS
import io.github.a91453.railwaygame.Map3DTerminalTrackKind.THROUGH_TERMINAL
import io.github.a91453.railwaygame.Map3DUnderpassRoadClass.ARTERIAL
import io.github.a91453.railwaygame.Map3DUnderpassRoadClass.LIGHT
import io.github.a91453.railwaygame.Map3DUnderpassRoadClass.URBAN
import java.text.Normalizer
import io.github.a91453.railwaygame.Map3DCoastUnderpassCase as Case
import io.github.a91453.railwaygame.Map3DCoastUnderpassConstant as Constant
import io.github.a91453.railwaygame.Map3DCoastUnderpassScenario as Scenario
import io.github.a91453.railwaygame.Map3DCoastWaterSample as Water
import io.github.a91453.railwaygame.Map3DTerminalHandoffEntry as Entry
import io.github.a91453.railwaygame.Map3DTerminalHandoffKey as Key
import io.github.a91453.railwaygame.Map3DUnderpassRamp as Ramp

/*
 * Decision 2051: iOS's contract of the 3D map's coast water, road underpasses,
 * piers over a road and bidirectional terminal tracks (decision 1509,
 * `Map3DCoastUnderpassElevationSpec.swift`), every name and number kept:
 *
 * 1. water and underpasses are measured on one datum, the sea at 0 mm;
 * 2. a road pier keeps off a carriageway in a fixed order of ways, and a
 *    railway's pier and a road's are never one pier;
 * 3. a terminal track is found by (station, direction, track edge) in one lookup.
 *
 * The rules are in [Map3DCoastUnderpassEngine]. Nothing reads either yet, and
 * nothing is saved. Change them on iOS first:
 * `Map3DCoastUnderpassElevationEngineTest` reads the Swift source.
 *
 * Lengths and heights are whole millimetres (`MM`), grades whole permille. They
 * and the ids are Long, because iOS's Int has 64 bits; only counts of things in
 * a list are Int.
 */

/** Where a constant's value comes from. */
internal enum class Map3DCoastUnderpassBasis(val rawValue: String) {
    /** Taken unchanged from an existing decision's code (named in `source`). */
    INHERITED_DECISION("inheritedDecision"),

    /** Follows from other constants by exact integer arithmetic. */
    EXACT_MATH("exactMath"),

    /** The game's own planning value, not measured on a real structure yet (decision 1509, section 10). */
    GAME_DEFAULT("gameDefault"),
}

/** The unit of a constant. */
internal enum class Map3DCoastUnderpassUnit(val rawValue: String) {
    MILLIMETRE("millimetre"),
    PERMILLE("permille"),
    COUNT("count"),
}

/** One named constant of the contract, by iOS's name, with its unit, basis and source. */
internal data class Map3DCoastUnderpassConstant(
    val key: String,
    val value: Long,
    val unit: Map3DCoastUnderpassUnit,
    val basis: Map3DCoastUnderpassBasis,
    val source: String,
)

/** What kind of water a sample is (decision 1057's open and closed water). */
internal enum class Map3DCoastWaterKind(val rawValue: String) {
    OPEN_SEA("openSea"),
    TIDAL_ESTUARY("tidalEstuary"),
    RIVER("river"),
    CLOSED_LAKE("closedLake"),
}

/**
 * One body of water to put on the datum. Open water gives [rawLevelMM] (the lowest
 * corner within reach); a closed lake gives [shoreCornersMM], the land corners it shares.
 */
internal data class Map3DCoastWaterSample(val kind: Map3DCoastWaterKind, val rawLevelMM: Long, val shoreCornersMM: List<Long>)

/** The road class an underpass carries, which sets its vertical clearance. */
internal enum class Map3DUnderpassRoadClass(val rawValue: String) {
    /** 幹道快車道. */
    ARTERIAL("arterial"),

    /** 一般市區車道. */
    URBAN("urban"),

    /** 機車／人行地下道. */
    LIGHT("light"),
}

/** One approach ramp, falling [dropMM] over a horizontal [runMM]. */
internal data class Map3DUnderpassRamp(val runMM: Long, val dropMM: Long)

/** One road underpass, its heights on the sea datum. */
internal data class Map3DUnderpassInput(
    val roadClass: Map3DUnderpassRoadClass,
    /** The lowest point of the floor slab's top (底版最低點). */
    val floorMM: Long,
    /** The top of what crosses over it (rail top or the road above). */
    val overheadTopMM: Long,
    val ramps: List<Ramp>,
    /** The local water level, null when no sea, river or lake is near enough to flood it. */
    val localWaterLevelMM: Long?,
    val hasFloodGateAndPump: Boolean,
    /** The crest of its flood gate or entrance hump. */
    val floodGateCrestMM: Long,
)

/** Who a pier holds up. A railway's and a road's piers are never one pier. */
internal enum class Map3DPierOwner(val rawValue: String) {
    RAILWAY("railway"),
    ROAD("road"),
}

/**
 * One pier over a road, measured across its own line (the line's middle at 0,
 * positive to the right): the carriageway lies between [roadLeftMM] and
 * [roadRightMM], the pier's foot [footHalfAcrossMM] either side.
 */
internal data class Map3DPierAvoidanceInput(
    val footHalfAcrossMM: Long,
    val roadLeftMM: Long,
    val roadRightMM: Long,
    val spanMM: Long,
    /** How far along the line the pier must move to clear the road; null when the road runs along the line and no slide clears it. */
    val alongClearSlideMM: Long?,
)

/** Two piers that might stand as one: whose they are, how far apart across they stand and how parallel their decks run (cosine, permille). */
internal data class Map3DPierMergeInput(
    val firstOwner: Map3DPierOwner,
    val secondOwner: Map3DPierOwner,
    val lateralSpacingMM: Long,
    val parallelPermille: Long,
)

/** Which way a train comes into the station on the track; upbound sorts first. */
internal enum class Map3DTerminalEntryDirection(val rawValue: String) {
    UPBOUND("upbound"),
    DOWNBOUND("downbound"),
}

/** Whether the track ends at a buffer stop or runs on through. */
internal enum class Map3DTerminalTrackKind(val rawValue: String) {
    DEAD_END_TERMINUS("deadEndTerminus"),
    THROUGH_TERMINAL("throughTerminal"),
}

/**
 * The composite key of the handoff index.
 *
 * Station ids are the same, and sort, as Swift has it: by their characters, not by
 * how those are encoded. An "é" typed as one code point or as two is one station,
 * and a character past U+FFFF sorts after all others, where a Kotlin String would
 * not agree.
 */
internal data class Map3DTerminalHandoffKey(
    val stationID: String,
    val entryDirection: Map3DTerminalEntryDirection,
    val trackEdgeID: Long,
) : Comparable<Key> {
    private val canonicalStationID: String = Normalizer.normalize(stationID, Normalizer.Form.NFC)

    /** `station/direction/edge`, the key as the checker writes it. */
    val label: String get() = "$stationID/${entryDirection.rawValue}/$trackEdgeID"

    override fun equals(other: Any?): Boolean = other is Key &&
        trackEdgeID == other.trackEdgeID && entryDirection == other.entryDirection && canonicalStationID == other.canonicalStationID

    override fun hashCode(): Int = 31 * (31 * canonicalStationID.hashCode() + entryDirection.ordinal) + trackEdgeID.hashCode()

    override fun compareTo(other: Key): Int {
        val station = compareCodePoints(canonicalStationID, other.canonicalStationID)
        if (station != 0) return station
        if (entryDirection != other.entryDirection) return entryDirection.compareTo(other.entryDirection)
        return trackEdgeID.compareTo(other.trackEdgeID)
    }

    private companion object {
        fun compareCodePoints(a: String, b: String): Int {
            for (i in 0 until minOf(a.length, b.length)) if (a[i] != b[i]) return rank(a[i]).compareTo(rank(b[i]))
            return a.length.compareTo(b.length)
        }

        /** Half of a character past U+FFFF goes after every whole one. */
        fun rank(unit: Char): Int = if (unit.isSurrogate()) unit.code + 0x10000 else unit.code
    }
}

/** One row of the handoff index. */
internal data class Map3DTerminalHandoffEntry(
    val key: Key,
    val trackKind: Map3DTerminalTrackKind,
    /** Whether the track is signalled both ways. */
    val isBidirectionalTrack: Boolean,
    val supportsBidirectionalTurnback: Boolean,
    val throatLockGroupID: Long,
    val effectiveLengthMM: Long,
    val overrunMarginMM: Long,
    /** The longest consist planned onto the track. */
    val plannedConsistLengthMM: Long,
)

/** A terminal case: the rows to index and one lookup. */
internal data class Map3DTerminalIndexInput(
    val entries: List<Entry>,
    val lookupKey: Key,
    val lookupTrainLengthMM: Long,
)

/** The region a scenario stands in. */
internal enum class Map3DCoastUnderpassRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    JAPAN("japan"),
    HONG_KONG("hongKong"),
}

/** One of the twelve representative situations. Their inputs are planning values that show the rules, not surveys of the real places. */
internal data class Map3DCoastUnderpassScenario(
    val id: String,
    val region: Map3DCoastUnderpassRegion,
    val city: String,
    val title: String,
    val caseIDs: List<String>,
)

/** What a standard case feeds the engine. */
internal sealed interface Map3DCoastUnderpassCaseInput {
    data class CoastDatum(val sample: Water) : Map3DCoastUnderpassCaseInput
    data class Underpass(val input: Map3DUnderpassInput) : Map3DCoastUnderpassCaseInput
    data class PierAvoidance(val input: Map3DPierAvoidanceInput) : Map3DCoastUnderpassCaseInput
    data class PierMerge(val input: Map3DPierMergeInput) : Map3DCoastUnderpassCaseInput
    data class TerminalIndex(val input: Map3DTerminalIndexInput) : Map3DCoastUnderpassCaseInput
}

/** One standard case: its input and the digest line iOS, the Python checker and this engine must all write for it. */
internal data class Map3DCoastUnderpassCase(
    val id: String,
    val scenarioID: String,
    val input: Map3DCoastUnderpassCaseInput,
    val expected: String,
)

/** Decision 1509's constants, scenarios and standard cases. */
internal object Map3DCoastUnderpassRegistry {
    // Coast datum (decision 1057).
    const val SEA_DATUM_MM = 0L
    const val TIDE_BAND_MM = 1_000L
    const val COASTAL_FREEBOARD_MM = 1_200L
    const val SHORE_FAULT_THRESHOLD_MM = 30_000L
    const val CLOSED_WATER_MAX_CELLS = 4_096L

    // Underpass vertical clearance and grades.
    const val ARTERIAL_CLEARANCE_MM = 4_700L
    const val URBAN_CLEARANCE_MM = 4_500L
    const val LIGHT_CLEARANCE_MM = 3_000L
    const val DECK_SLAB_MM = 800L
    const val PAVEMENT_MM = 200L
    const val MAX_MOTOR_RAMP_PERMILLE = 80L
    const val MAX_LIGHT_RAMP_PERMILLE = 120L

    // Piers off the carriageway (decision 1052) and shared piers (1417).
    const val CARRIAGEWAY_CLEARANCE_MM = 100L
    const val MAX_SLIDE_PERMILLE = 300L
    const val SLIDE_STEP_MM = 1_000L
    const val HAMMERHEAD_REACH_MM = 3_000L
    const val PORTAL_HALF_REACH_MM = 16_000L
    const val PORTAL_LEG_HALF_MM = 800L
    const val MERGE_WINDOW_MIN_MM = 1_500L
    const val MERGE_WINDOW_MAX_MM = 8_600L
    const val MERGE_PARALLEL_PERMILLE = 900L

    // Terminal handoff.
    const val DEAD_END_OVERRUN_MARGIN_MM = 10_000L
    const val THROUGH_OVERRUN_MARGIN_MM = 5_000L

    // Exact sums of the above.
    const val ARTERIAL_STACK_MM = 5_700L
    const val URBAN_STACK_MM = 5_500L
    const val LIGHT_STACK_MM = 4_000L
    const val PORTAL_MAX_SPAN_MM = 32_000L
    const val FLOOD_SAFETY_LINE_ABOVE_WATER_MM = 2_200L

    /** Every constant with its provenance, by iOS's names; decision 1509's table holds the same rows. */
    val constants: List<Constant> = listOf(
        Constant("seaDatumMM", 0, MILLIMETRE, INHERITED_DECISION, "決策 1057：海面 0 m"),
        Constant("tideBandMM", 1_000, MILLIMETRE, INHERITED_DECISION, "決策 1057：Map3DWaterLevels.tide 1 m"),
        Constant("coastalFreeboardMM", 1_200, MILLIMETRE, GAME_DEFAULT, "本決策：護岸與防洪閘最小乾舷"),
        Constant("shoreFaultThresholdMM", 30_000, MILLIMETRE, INHERITED_DECISION, "決策 1057：Map3DWaterLevels.fault 30 m"),
        Constant("closedWaterMaxCells", 4_096, COUNT, INHERITED_DECISION, "決策 1057：Map3DWaterLevels.most"),
        Constant("arterialClearanceMM", 4_700, MILLIMETRE, GAME_DEFAULT, "本決策：幹道快車道淨空"),
        Constant("urbanClearanceMM", 4_500, MILLIMETRE, GAME_DEFAULT, "本決策：一般市區車道淨空"),
        Constant("lightClearanceMM", 3_000, MILLIMETRE, GAME_DEFAULT, "本決策：機車／人行地下道淨空"),
        Constant("deckSlabMM", 800, MILLIMETRE, GAME_DEFAULT, "本決策：頂版結構厚度"),
        Constant("pavementMM", 200, MILLIMETRE, GAME_DEFAULT, "本決策：路面鋪裝"),
        Constant("maxMotorRampPermille", 80, PERMILLE, GAME_DEFAULT, "本決策：機動車道引道最大坡度"),
        Constant("maxLightRampPermille", 120, PERMILLE, GAME_DEFAULT, "本決策：機車／人行引道最大坡度"),
        Constant("carriagewayClearanceMM", 100, MILLIMETRE, INHERITED_DECISION, "決策 1052：Map3DPierRoads.clear 0.1 m"),
        Constant("maxSlidePermille", 300, PERMILLE, INHERITED_DECISION, "決策 1052：Map3DPierRoads.slide 0.3 跨"),
        Constant("slideStepMM", 1_000, MILLIMETRE, INHERITED_DECISION, "決策 1052：Map3DPierRoads.slideStep 1 m"),
        Constant("hammerheadReachMM", 3_000, MILLIMETRE, INHERITED_DECISION, "決策 1052：離線中心 3 m 內靠邊加寬帽梁"),
        Constant("portalHalfReachMM", 16_000, MILLIMETRE, INHERITED_DECISION, "決策 1052：Map3DPierRoads.portalReach 16 m"),
        Constant("portalLegHalfMM", 800, MILLIMETRE, INHERITED_DECISION, "決策 1052：Map3DPierRoads.leg 0.8 m"),
        Constant("mergeWindowMinMM", 1_500, MILLIMETRE, INHERITED_DECISION, "決策 1417：Map3DRoadBridgePiers.nearest 1.5 m"),
        Constant("mergeWindowMaxMM", 8_600, MILLIMETRE, GAME_DEFAULT, "本決策：共墩上限（決策 1417 的四股牆半寬 8.6 m；公路共墩現行 7 m）"),
        Constant("mergeParallelPermille", 900, PERMILLE, INHERITED_DECISION, "決策 1417：Map3DRoadBridgePiers.parallel 0.9"),
        Constant("deadEndOverrunMarginMM", 10_000, MILLIMETRE, GAME_DEFAULT, "本決策：死胡同末站止衝擋緩衝"),
        Constant("throughOverrunMarginMM", 5_000, MILLIMETRE, GAME_DEFAULT, "本決策：直通股道進路切換安全距離"),
        Constant("arterialStackMM", 5_700, MILLIMETRE, EXACT_MATH, "pavementMM + arterialClearanceMM + deckSlabMM"),
        Constant("urbanStackMM", 5_500, MILLIMETRE, EXACT_MATH, "pavementMM + urbanClearanceMM + deckSlabMM"),
        Constant("lightStackMM", 4_000, MILLIMETRE, EXACT_MATH, "pavementMM + lightClearanceMM + deckSlabMM"),
        Constant("portalMaxSpanMM", 32_000, MILLIMETRE, EXACT_MATH, "2 × portalHalfReachMM"),
        Constant("floodSafetyLineAboveWaterMM", 2_200, MILLIMETRE, EXACT_MATH, "tideBandMM + coastalFreeboardMM"),
    )

    val scenarios: List<Scenario> = listOf(
        Scenario("tw-taipei-underpass-metro-pier", TAIWAN, "台北", "台北地下道與高架捷運共構橋墩避讓", listOf("CU04", "CU09")),
        Scenario("tw-kaohsiung-harbour-underpass-floodgate", TAIWAN, "高雄", "高雄港濱海地下道防洪門檻", listOf("CU05", "CU06")),
        Scenario("tw-tainan-coast-viaduct-datum", TAIWAN, "台南", "台南海岸高架與水域基準", listOf("CU01")),
        Scenario("tw-taitung-coast-viaduct-datum", TAIWAN, "台東", "台東海岸高架與河口水域基準", listOf("CU02")),
        Scenario("tw-nantou-closed-lake-datum", TAIWAN, "南投", "內陸封閉湖泊岸線最低高程與異常深坑門檻", listOf("CU03")),
        Scenario("tw-taichung-portal-frame-limit", TAIWAN, "台中", "門型橫樑跨距 32 m 限界", listOf("CU11", "CU12")),
        Scenario("tw-new-taipei-rail-road-merge-forbidden", TAIWAN, "新北", "鐵道與道路橋墩非法共墩攔截", listOf("CU14")),
        Scenario("jp-osaka-umeda-underpass", JAPAN, "大阪", "大阪梅田地下道淨空與引道坡度", listOf("CU07")),
        Scenario("jp-osaka-hanshin-shared-pier", JAPAN, "大阪", "阪神高速雙幅共墩與靠邊帽梁", listOf("CU10", "CU13")),
        Scenario("jp-osaka-namba-terminal-index", JAPAN, "大阪", "雙向末站索引重複鍵與編組過長攔截", listOf("CU16")),
        Scenario("hk-hung-hom-waterfront-underpass", HONG_KONG, "香港", "紅磡海濱地下道防洪乾舷", listOf("CU08")),
        Scenario("hk-central-terminal-turnback", HONG_KONG, "香港", "中環海濱雙向末站折返", listOf("CU15")),
    )

    val cases: List<Case> = listOf(
        Case(
            "CU01", "tw-tainan-coast-viaduct-datum",
            CoastDatum(Water(kind = OPEN_SEA, rawLevelMM = 800, shoreCornersMM = emptyList())),
            "CU01|coastDatum|levelMM=0|faultCornersDropped=0|clampedToSea=false|tideSnapped=true|issues=none",
        ),
        Case(
            "CU02", "tw-taitung-coast-viaduct-datum",
            CoastDatum(Water(kind = RIVER, rawLevelMM = 1_001, shoreCornersMM = emptyList())),
            "CU02|coastDatum|levelMM=1001|faultCornersDropped=0|clampedToSea=false|tideSnapped=false|issues=none",
        ),
        Case(
            "CU03", "tw-nantou-closed-lake-datum",
            CoastDatum(Water(kind = CLOSED_LAKE, rawLevelMM = 0, shoreCornersMM = listOf(748_000, 747_000, 749_000, 750_000, 751_000, 717_000, 716_999, 0))),
            "CU03|coastDatum|levelMM=717000|faultCornersDropped=2|clampedToSea=false|tideSnapped=false|issues=none",
        ),
        Case(
            "CU04", "tw-taipei-underpass-metro-pier",
            Underpass(Map3DUnderpassInput(
                roadClass = URBAN, floorMM = -6_000, overheadTopMM = -500,
                ramps = listOf(Ramp(runMM = 60_000, dropMM = 4_800), Ramp(runMM = 50_000, dropMM = 3_000)),
                localWaterLevelMM = null, hasFloodGateAndPump = false, floodGateCrestMM = 0,
            )),
            "CU04|underpass|headroomMM=4500|requiredStackMM=5500|floodLineMM=none|steepestRampPermille=80|issues=none",
        ),
        Case(
            "CU05", "tw-kaohsiung-harbour-underpass-floodgate",
            Underpass(Map3DUnderpassInput(
                roadClass = ARTERIAL, floorMM = -4_500, overheadTopMM = 1_200,
                ramps = listOf(Ramp(runMM = 70_000, dropMM = 5_600)),
                localWaterLevelMM = 0, hasFloodGateAndPump = true, floodGateCrestMM = 2_200,
            )),
            "CU05|underpass|headroomMM=4700|requiredStackMM=5700|floodLineMM=1000|steepestRampPermille=80|issues=none",
        ),
        Case(
            "CU06", "tw-kaohsiung-harbour-underpass-floodgate",
            Underpass(Map3DUnderpassInput(
                roadClass = ARTERIAL, floorMM = -3_000, overheadTopMM = 2_700,
                ramps = listOf(Ramp(runMM = 60_000, dropMM = 4_200)),
                localWaterLevelMM = 0, hasFloodGateAndPump = false, floodGateCrestMM = 0,
            )),
            "CU06|underpass|headroomMM=4700|requiredStackMM=5700|floodLineMM=1000|steepestRampPermille=70|issues=floodRiskUnprotected",
        ),
        Case(
            "CU07", "jp-osaka-umeda-underpass",
            Underpass(Map3DUnderpassInput(
                roadClass = ARTERIAL, floorMM = -8_000, overheadTopMM = -2_301,
                ramps = listOf(Ramp(runMM = 60_000, dropMM = 4_860)),
                localWaterLevelMM = null, hasFloodGateAndPump = false, floodGateCrestMM = 0,
            )),
            "CU07|underpass|headroomMM=4699|requiredStackMM=5700|floodLineMM=none|steepestRampPermille=81|issues=clearanceConflict+rampTooSteep",
        ),
        Case(
            "CU08", "hk-hung-hom-waterfront-underpass",
            Underpass(Map3DUnderpassInput(
                roadClass = LIGHT, floorMM = -3_500, overheadTopMM = 500,
                ramps = listOf(Ramp(runMM = 30_000, dropMM = 3_600)),
                localWaterLevelMM = 0, hasFloodGateAndPump = true, floodGateCrestMM = 2_199,
            )),
            "CU08|underpass|headroomMM=3000|requiredStackMM=4000|floodLineMM=1000|steepestRampPermille=120|issues=freeboardViolation",
        ),
        Case(
            "CU09", "tw-taipei-underpass-metro-pier",
            PierAvoidance(Map3DPierAvoidanceInput(
                footHalfAcrossMM = 1_000, roadLeftMM = -50_000, roadRightMM = 50_000, spanMM = 30_000, alongClearSlideMM = 5_400,
            )),
            "CU09|pierAvoidance|intrusionMM=2200|strategy=slideAlongSpan|slideMM=6000|offsetMM=0|portalSpanMM=0",
        ),
        Case(
            "CU10", "jp-osaka-hanshin-shared-pier",
            PierAvoidance(Map3DPierAvoidanceInput(
                footHalfAcrossMM = 1_000, roadLeftMM = -1_800, roadRightMM = 5_000, spanMM = 30_000, alongClearSlideMM = null,
            )),
            "CU10|pierAvoidance|intrusionMM=2200|strategy=hammerheadAside|slideMM=0|offsetMM=2900|portalSpanMM=0",
        ),
        Case(
            "CU11", "tw-taichung-portal-frame-limit",
            PierAvoidance(Map3DPierAvoidanceInput(
                footHalfAcrossMM = 1_000, roadLeftMM = -15_100, roadRightMM = 15_100, spanMM = 30_000, alongClearSlideMM = null,
            )),
            "CU11|pierAvoidance|intrusionMM=2200|strategy=portalFrame|slideMM=0|offsetMM=0|portalSpanMM=32000",
        ),
        Case(
            "CU12", "tw-taichung-portal-frame-limit",
            PierAvoidance(Map3DPierAvoidanceInput(
                footHalfAcrossMM = 1_000, roadLeftMM = -15_101, roadRightMM = 15_100, spanMM = 30_000, alongClearSlideMM = null,
            )),
            "CU12|pierAvoidance|intrusionMM=2200|strategy=collisionBlocked|slideMM=0|offsetMM=0|portalSpanMM=0",
        ),
        Case(
            "CU13", "jp-osaka-hanshin-shared-pier",
            PierMerge(Map3DPierMergeInput(
                firstOwner = ROAD, secondOwner = ROAD, lateralSpacingMM = 8_600, parallelPermille = 950,
            )),
            "CU13|pierMerge|verdict=merge|spacingMM=8600|parallelPermille=950",
        ),
        Case(
            "CU14", "tw-new-taipei-rail-road-merge-forbidden",
            PierMerge(Map3DPierMergeInput(
                firstOwner = RAILWAY, secondOwner = ROAD, lateralSpacingMM = 3_000, parallelPermille = 1_000,
            )),
            "CU14|pierMerge|verdict=railwayAndRoadMergeForbidden|spacingMM=3000|parallelPermille=1000",
        ),
        Case(
            "CU15", "hk-central-terminal-turnback",
            TerminalIndex(Map3DTerminalIndexInput(
                entries = listOf(
                    Entry(
                        Key("hk-central", DOWNBOUND, 1), trackKind = DEAD_END_TERMINUS, isBidirectionalTrack = true, supportsBidirectionalTurnback = true,
                        throatLockGroupID = 1, effectiveLengthMM = 190_000, overrunMarginMM = 12_000, plannedConsistLengthMM = 182_000,
                    ),
                    Entry(
                        Key("hk-central", DOWNBOUND, 2), trackKind = DEAD_END_TERMINUS, isBidirectionalTrack = true, supportsBidirectionalTurnback = true,
                        throatLockGroupID = 1, effectiveLengthMM = 190_000, overrunMarginMM = 10_000, plannedConsistLengthMM = 182_000,
                    ),
                    Entry(
                        Key("hk-central", UPBOUND, 1), trackKind = THROUGH_TERMINAL, isBidirectionalTrack = true, supportsBidirectionalTurnback = true,
                        throatLockGroupID = 2, effectiveLengthMM = 190_000, overrunMarginMM = 5_000, plannedConsistLengthMM = 182_000,
                    ),
                ),
                lookupKey = Key("hk-central", DOWNBOUND, 2), lookupTrainLengthMM = 182_000,
            )),
            "CU15|terminalIndex|entries=3|issues=none|lookup=deadEndTerminus/turnback=true/lock=1/effectiveMM=190000/overrunMM=10000",
        ),
        Case(
            "CU16", "jp-osaka-namba-terminal-index",
            TerminalIndex(Map3DTerminalIndexInput(
                entries = listOf(
                    Entry(
                        Key("jp-namba", DOWNBOUND, 1), trackKind = DEAD_END_TERMINUS, isBidirectionalTrack = true, supportsBidirectionalTurnback = true,
                        throatLockGroupID = 1, effectiveLengthMM = 160_000, overrunMarginMM = 10_000, plannedConsistLengthMM = 160_000,
                    ),
                    Entry(
                        Key("jp-namba", DOWNBOUND, 1), trackKind = DEAD_END_TERMINUS, isBidirectionalTrack = true, supportsBidirectionalTurnback = true,
                        throatLockGroupID = 1, effectiveLengthMM = 160_000, overrunMarginMM = 10_000, plannedConsistLengthMM = 120_000,
                    ),
                    Entry(
                        Key("jp-namba", DOWNBOUND, 2), trackKind = DEAD_END_TERMINUS, isBidirectionalTrack = false, supportsBidirectionalTurnback = true,
                        throatLockGroupID = 1, effectiveLengthMM = 160_000, overrunMarginMM = 9_999, plannedConsistLengthMM = 120_000,
                    ),
                    Entry(
                        Key("jp-namba", DOWNBOUND, 3), trackKind = DEAD_END_TERMINUS, isBidirectionalTrack = true, supportsBidirectionalTurnback = true,
                        throatLockGroupID = 2, effectiveLengthMM = 140_000, overrunMarginMM = 10_000, plannedConsistLengthMM = 160_000,
                    ),
                ),
                lookupKey = Key("jp-namba", DOWNBOUND, 3), lookupTrainLengthMM = 160_000,
            )),
            "CU16|terminalIndex|entries=3|issues=duplicateHandoffKey@jp-namba/downbound/1+turnbackOnUnidirectionalTrack@jp-namba/downbound/2+insufficientOverrunMargin@jp-namba/downbound/2+trainTooLongForPlatform@jp-namba/downbound/3|lookup=rejected/trainTooLongForPlatform",
        ),
    )

    /** The constant iOS calls [key], or null. */
    fun constant(key: String): Constant? = constants.firstOrNull { it.key == key }
}
