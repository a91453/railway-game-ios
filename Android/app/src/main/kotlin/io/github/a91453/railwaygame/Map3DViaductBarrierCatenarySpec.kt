package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.VBCValueSource.CONTRACT_RULE
import io.github.a91453.railwaygame.VBCValueSource.EXACT_MATH
import io.github.a91453.railwaygame.VBCValueSource.GAME_DEFAULT

/*
 * Decision 2062: the Android copy of iOS's decision 1530
 * (Sources/GamePresentation/Map3DViaductBarrierCatenarySpec.swift): which noise
 * barrier each side of a viaduct carries, how long a tunnel portal's
 * micro-pressure wave hood is and where it must stop short of a turnout throat
 * or a platform end, and how far apart the overhead catenary masts stand on a
 * straight and on a curve.
 *
 * Rules and data only, in whole numbers: metres (`M`), centimetres (`Cm`) and
 * km/h, all Long because Swift's Int has 64 bits. Nothing here draws, and nothing
 * on Android reads it yet; decision 2062 says how that is to come. The rules are
 * in Map3DViaductBarrierCatenaryEngine. Change iOS first:
 * Map3DViaductBarrierCatenaryEngineTest reads the Swift files and holds these to
 * them.
 */

/** Where a value comes from. */
internal enum class VBCValueSource(val rawValue: String) {
    /** A unit or a value of geometry. */
    EXACT_MATH("exactMath"),

    /** A hard rule of the contract. */
    CONTRACT_RULE("contractRule"),

    /** A representative value still to be tuned. */
    GAME_DEFAULT("gameDefault"),
}

/** A named whole-number constant of the rules. */
internal data class VBCConstant(val name: String, val value: Long, val unit: String, val source: VBCValueSource)

/** The kind of elevated line, which sets the barrier matrix's row, the straight-track mast span and the deck clearance. */
internal enum class VBCLineClass(val rawValue: String) {
    /** An urban conventional line. */
    URBAN_CONVENTIONAL("urbanConventional"),

    /** A conventional trunk line on a viaduct. */
    ELEVATED_TRUNK("elevatedTrunk"),

    /** A high-speed line. */
    HIGH_SPEED("highSpeed"),
}

/** How a line draws its power. */
internal enum class VBCTraction(val rawValue: String) {
    /** Overhead catenary and a pantograph. */
    OVERHEAD_CATENARY("overheadCatenary"),

    /** A third rail beside the track: no catenary mast may ever stand. */
    THIRD_RAIL("thirdRail"),
}

/** How sensitive the buildings beside one side of the viaduct are. */
internal enum class VBCSensitivity(val rawValue: String) {
    /** Industry, fields, open ground. */
    INDUSTRIAL_OPEN("industrialOpen"),

    /** Ordinary housing. */
    GENERAL_RESIDENTIAL("generalResidential"),

    /** Hospitals, schools. */
    HOSPITAL_SCHOOL_DENSE("hospitalSchoolDense"),
}

/** What the deck is built as. */
internal enum class VBCDeckStructure(val rawValue: String) {
    /** A concrete viaduct or box girder. */
    CONCRETE_VIADUCT("concreteViaduct"),

    /** A steel truss over a river: nothing may hang outward from its sides. */
    STEEL_TRUSS_BRIDGE("steelTrussBridge"),
}

/** The five noise barriers, lowest first. */
internal enum class VBCBarrierType(val rawValue: String) {
    NONE("none"),
    LOW_PARAPET110CM("lowParapet110cm"),
    ABSORPTIVE_WALL240CM("absorptiveWall240cm"),
    SEMI_ENCLOSED_HOOD360CM("semiEnclosedHood360cm"),
    FULL_ACOUSTIC_TUBE("fullAcousticTube"),
}

/** A barrier's height, rank and the extra deck width its outward hood takes. */
internal data class VBCBarrierRule(
    val type: VBCBarrierType,
    /** 0 (none) to 4 (full tube): stepping down means a lower rank. */
    val rank: Long,
    /** Top of the barrier over the rail. */
    val heightCm: Long,
    /** Width added to the deck clearance on its side. */
    val extraClearanceCm: Long,
    /** Whether it hangs outward over the deck edge (forbidden on a truss). */
    val outwardHood: Boolean,
    val source: VBCValueSource,
)

/** One cell of the line class x sensitivity matrix. */
internal data class VBCBarrierMatrixRow(
    val lineClass: VBCLineClass,
    val sensitivity: VBCSensitivity,
    val barrier: VBCBarrierType,
    val source: VBCValueSource,
)

/** A line class's straight-track mast span and deck clearance. */
internal data class VBCLineClassRule(
    val lineClass: VBCLineClass,
    /** Longest mast span on straight track. */
    val baseSpanM: Long,
    /** Track centre to the inner face of a barrier. */
    val deckClearanceCm: Long,
    val source: VBCValueSource,
)

/**
 * One row of the micro-pressure wave hood table: the first row whose speed and
 * tunnel length are both reached gives the hood.
 */
internal data class VBCHoodRow(val minSpeedKmh: Long, val minTunnelM: Long, val hoodM: Long, val source: VBCValueSource)

/** The track bed inside the tunnel. */
internal enum class VBCTrackBed(val rawValue: String) {
    /** The wave front steepens: the full hood is needed. */
    SLAB("slab"),

    /** The ballast damps the wave: one step shorter. */
    BALLAST("ballast"),
}

/** The viaduct a scenario runs on. */
internal data class VBCViaductInput(
    val structure: VBCDeckStructure,
    val left: VBCSensitivity,
    val right: VBCSensitivity,
    /** An airport approach's height limit over the rail; null when none. */
    val airportHeightCapCm: Long?,
)

/** The tunnel portal a scenario enters. */
internal data class VBCTunnelInput(
    val tunnelLengthM: Long,
    val trackBed: VBCTrackBed,
    /** From the portal outward to the first turnout's throat; null when none is near. */
    val turnoutThroatDistanceM: Long?,
    /** From the portal outward to the nearest platform end; null when none is near. */
    val platformEndDistanceM: Long?,
)

/** A neutral section, from the start of the laid section. */
internal data class VBCNeutralSection(val startM: Long, val endM: Long)

/** A placement scenario: one stretch of line with what stands on it. */
internal data class VBCScenario(
    val id: String,
    val title: String,
    val lineClass: VBCLineClass,
    val traction: VBCTraction,
    val tracks: Long,
    val designSpeedKmh: Long,
    val viaduct: VBCViaductInput?,
    val tunnel: VBCTunnelInput?,
    /** 0 on straight track. */
    val curveRadiusM: Long,
    /** The length the masts are laid over. */
    val sectionLengthM: Long,
    val neutralSection: VBCNeutralSection?,
)

/** A standard case: a scenario, optionally with one input changed, and its expected output word for word. */
internal data class VBCStandardCase(
    val id: String,
    val scenario: String,
    val speedOverrideKmh: Long? = null,
    val radiusOverrideM: Long? = null,
    val turnoutOverrideM: Long? = null,
    val heightCapOverrideCm: Long? = null,
    val expected: String,
)

/** Decision 1530's tables. */
internal object Map3DViaductBarrierCatenaryRegistry {
    const val DECISION = 1530L
    const val CONTRACT_NAME = "MAP3D-VIADUCT-BARRIER-CATENARY-SPEC"

    val constants = listOf(
        VBCConstant(name = "maxStaggerDevCm", value = 30, unit = "cm", source = CONTRACT_RULE),
        VBCConstant(name = "cmPerMetre", value = 100, unit = "cm", source = EXACT_MATH),
        VBCConstant(name = "sagittaDivisor", value = 8, unit = "ratio", source = EXACT_MATH),
        VBCConstant(name = "portalMinTracks", value = 2, unit = "tracks", source = CONTRACT_RULE),
        VBCConstant(name = "maxTracks", value = 4, unit = "tracks", source = CONTRACT_RULE),
        VBCConstant(name = "conventionalMaxKmh", value = 130, unit = "kmh", source = GAME_DEFAULT),
        VBCConstant(name = "fullTubeMinSpeedKmh", value = 300, unit = "kmh", source = GAME_DEFAULT),
        VBCConstant(name = "hoodTurnoutClearM", value = 20, unit = "m", source = GAME_DEFAULT),
        VBCConstant(name = "hoodPlatformClearM", value = 10, unit = "m", source = GAME_DEFAULT),
    )

    val lineClassRules = listOf(
        VBCLineClassRule(lineClass = VBCLineClass.URBAN_CONVENTIONAL, baseSpanM = 50, deckClearanceCm = 250, source = GAME_DEFAULT),
        VBCLineClassRule(lineClass = VBCLineClass.ELEVATED_TRUNK, baseSpanM = 50, deckClearanceCm = 280, source = GAME_DEFAULT),
        VBCLineClassRule(lineClass = VBCLineClass.HIGH_SPEED, baseSpanM = 55, deckClearanceCm = 330, source = GAME_DEFAULT),
    )

    val barrierRules = listOf(
        VBCBarrierRule(type = VBCBarrierType.NONE, rank = 0, heightCm = 0, extraClearanceCm = 0, outwardHood = false, source = EXACT_MATH),
        VBCBarrierRule(type = VBCBarrierType.LOW_PARAPET110CM, rank = 1, heightCm = 110, extraClearanceCm = 0, outwardHood = false, source = GAME_DEFAULT),
        VBCBarrierRule(type = VBCBarrierType.ABSORPTIVE_WALL240CM, rank = 2, heightCm = 240, extraClearanceCm = 0, outwardHood = false, source = GAME_DEFAULT),
        VBCBarrierRule(type = VBCBarrierType.SEMI_ENCLOSED_HOOD360CM, rank = 3, heightCm = 360, extraClearanceCm = 120, outwardHood = true, source = GAME_DEFAULT),
        VBCBarrierRule(type = VBCBarrierType.FULL_ACOUSTIC_TUBE, rank = 4, heightCm = 820, extraClearanceCm = 200, outwardHood = true, source = GAME_DEFAULT),
    )

    val barrierMatrix = listOf(
        VBCBarrierMatrixRow(VBCLineClass.URBAN_CONVENTIONAL, VBCSensitivity.INDUSTRIAL_OPEN, VBCBarrierType.LOW_PARAPET110CM, GAME_DEFAULT),
        VBCBarrierMatrixRow(VBCLineClass.URBAN_CONVENTIONAL, VBCSensitivity.GENERAL_RESIDENTIAL, VBCBarrierType.ABSORPTIVE_WALL240CM, GAME_DEFAULT),
        VBCBarrierMatrixRow(VBCLineClass.URBAN_CONVENTIONAL, VBCSensitivity.HOSPITAL_SCHOOL_DENSE, VBCBarrierType.ABSORPTIVE_WALL240CM, GAME_DEFAULT),
        VBCBarrierMatrixRow(VBCLineClass.ELEVATED_TRUNK, VBCSensitivity.INDUSTRIAL_OPEN, VBCBarrierType.LOW_PARAPET110CM, GAME_DEFAULT),
        VBCBarrierMatrixRow(VBCLineClass.ELEVATED_TRUNK, VBCSensitivity.GENERAL_RESIDENTIAL, VBCBarrierType.ABSORPTIVE_WALL240CM, GAME_DEFAULT),
        VBCBarrierMatrixRow(VBCLineClass.ELEVATED_TRUNK, VBCSensitivity.HOSPITAL_SCHOOL_DENSE, VBCBarrierType.SEMI_ENCLOSED_HOOD360CM, GAME_DEFAULT),
        VBCBarrierMatrixRow(VBCLineClass.HIGH_SPEED, VBCSensitivity.INDUSTRIAL_OPEN, VBCBarrierType.ABSORPTIVE_WALL240CM, GAME_DEFAULT),
        VBCBarrierMatrixRow(VBCLineClass.HIGH_SPEED, VBCSensitivity.GENERAL_RESIDENTIAL, VBCBarrierType.ABSORPTIVE_WALL240CM, GAME_DEFAULT),
        VBCBarrierMatrixRow(VBCLineClass.HIGH_SPEED, VBCSensitivity.HOSPITAL_SCHOOL_DENSE, VBCBarrierType.SEMI_ENCLOSED_HOOD360CM, GAME_DEFAULT),
    )

    /** Longest hood first; the first row both reached gives the hood. */
    val hoodRows = listOf(
        VBCHoodRow(minSpeedKmh = 260, minTunnelM = 5_000, hoodM = 34, source = GAME_DEFAULT),
        VBCHoodRow(minSpeedKmh = 260, minTunnelM = 1_000, hoodM = 22, source = GAME_DEFAULT),
        VBCHoodRow(minSpeedKmh = 260, minTunnelM = 300, hoodM = 12, source = GAME_DEFAULT),
        VBCHoodRow(minSpeedKmh = 200, minTunnelM = 5_000, hoodM = 22, source = GAME_DEFAULT),
        VBCHoodRow(minSpeedKmh = 200, minTunnelM = 1_000, hoodM = 12, source = GAME_DEFAULT),
    )

    /** The hood lengths a portal can have, longest first; a hood that does not fit steps down this ladder. */
    val hoodLadderM = listOf<Long>(34, 22, 12, 0)

    /**
     * The mast spans a line can use, longest first; a line uses those no longer
     * than its base span, and a curve the longest whose sagitta stays within
     * `maxStaggerDevCm`.
     */
    val spanLadderM = listOf<Long>(55, 50, 40, 35, 30, 25)

    val scenarios = listOf(
        VBCScenario(
            id = "S01", title = "東海道新幹線市區高架緊鄰學校", lineClass = VBCLineClass.HIGH_SPEED, traction = VBCTraction.OVERHEAD_CATENARY,
            tracks = 2, designSpeedKmh = 285,
            viaduct = VBCViaductInput(
                structure = VBCDeckStructure.CONCRETE_VIADUCT,
                left = VBCSensitivity.HOSPITAL_SCHOOL_DENSE, right = VBCSensitivity.GENERAL_RESIDENTIAL, airportHeightCapCm = null,
            ),
            tunnel = null, curveRadiusM = 0, sectionLengthM = 1_100, neutralSection = null,
        ),
        VBCScenario(
            id = "S02", title = "高鐵 300 km/h 進長隧道", lineClass = VBCLineClass.HIGH_SPEED, traction = VBCTraction.OVERHEAD_CATENARY,
            tracks = 2, designSpeedKmh = 300,
            viaduct = VBCViaductInput(
                structure = VBCDeckStructure.CONCRETE_VIADUCT,
                left = VBCSensitivity.INDUSTRIAL_OPEN, right = VBCSensitivity.INDUSTRIAL_OPEN, airportHeightCapCm = null,
            ),
            tunnel = VBCTunnelInput(tunnelLengthM = 7_360, trackBed = VBCTrackBed.SLAB, turnoutThroatDistanceM = null, platformEndDistanceM = null),
            curveRadiusM = 0, sectionLengthM = 550, neutralSection = null,
        ),
        VBCScenario(
            id = "S03", title = "東京地下鐵銀座線第三軌", lineClass = VBCLineClass.URBAN_CONVENTIONAL, traction = VBCTraction.THIRD_RAIL,
            tracks = 2, designSpeedKmh = 65, viaduct = null,
            tunnel = VBCTunnelInput(tunnelLengthM = 2_000, trackBed = VBCTrackBed.SLAB, turnoutThroatDistanceM = null, platformEndDistanceM = null),
            curveRadiusM = 0, sectionLengthM = 800, neutralSection = VBCNeutralSection(startM = 390, endM = 410),
        ),
        VBCScenario(
            id = "S04", title = "台灣東部在來線半徑 300 m 單線急彎", lineClass = VBCLineClass.ELEVATED_TRUNK, traction = VBCTraction.OVERHEAD_CATENARY,
            tracks = 1, designSpeedKmh = 110, viaduct = null,
            tunnel = VBCTunnelInput(tunnelLengthM = 1_200, trackBed = VBCTrackBed.BALLAST, turnoutThroatDistanceM = null, platformEndDistanceM = null),
            curveRadiusM = 300, sectionLengthM = 300, neutralSection = null,
        ),
        VBCScenario(
            id = "S05", title = "高架跨河鋼桁橋降為低胸牆", lineClass = VBCLineClass.ELEVATED_TRUNK, traction = VBCTraction.OVERHEAD_CATENARY,
            tracks = 2, designSpeedKmh = 130,
            viaduct = VBCViaductInput(
                structure = VBCDeckStructure.STEEL_TRUSS_BRIDGE,
                left = VBCSensitivity.HOSPITAL_SCHOOL_DENSE, right = VBCSensitivity.GENERAL_RESIDENTIAL, airportHeightCapCm = null,
            ),
            tunnel = null, curveRadiusM = 0, sectionLengthM = 400, neutralSection = null,
        ),
        VBCScenario(
            id = "S06", title = "道岔咽喉緊貼隧道口", lineClass = VBCLineClass.HIGH_SPEED, traction = VBCTraction.OVERHEAD_CATENARY,
            tracks = 2, designSpeedKmh = 300, viaduct = null,
            tunnel = VBCTunnelInput(tunnelLengthM = 3_000, trackBed = VBCTrackBed.SLAB, turnoutThroatDistanceM = 30, platformEndDistanceM = null),
            curveRadiusM = 0, sectionLengthM = 330, neutralSection = null,
        ),
        VBCScenario(
            id = "S07", title = "機場進近限高區高架", lineClass = VBCLineClass.ELEVATED_TRUNK, traction = VBCTraction.OVERHEAD_CATENARY,
            tracks = 2, designSpeedKmh = 130,
            viaduct = VBCViaductInput(
                structure = VBCDeckStructure.CONCRETE_VIADUCT,
                left = VBCSensitivity.HOSPITAL_SCHOOL_DENSE, right = VBCSensitivity.GENERAL_RESIDENTIAL, airportHeightCapCm = 300,
            ),
            tunnel = null, curveRadiusM = 0, sectionLengthM = 500, neutralSection = null,
        ),
        VBCScenario(
            id = "S08", title = "在來線中和區間錨定終端門柱", lineClass = VBCLineClass.ELEVATED_TRUNK, traction = VBCTraction.OVERHEAD_CATENARY,
            tracks = 2, designSpeedKmh = 130, viaduct = null, tunnel = null,
            curveRadiusM = 0, sectionLengthM = 1_000, neutralSection = VBCNeutralSection(startM = 480, endM = 520),
        ),
        VBCScenario(
            id = "S09", title = "高鐵醫院學校夾道彎道全罩", lineClass = VBCLineClass.HIGH_SPEED, traction = VBCTraction.OVERHEAD_CATENARY,
            tracks = 2, designSpeedKmh = 300,
            viaduct = VBCViaductInput(
                structure = VBCDeckStructure.CONCRETE_VIADUCT,
                left = VBCSensitivity.HOSPITAL_SCHOOL_DENSE, right = VBCSensitivity.HOSPITAL_SCHOOL_DENSE, airportHeightCapCm = null,
            ),
            tunnel = null, curveRadiusM = 1_200, sectionLengthM = 600, neutralSection = null,
        ),
        VBCScenario(
            id = "S10", title = "都市在來線四股高架彎道", lineClass = VBCLineClass.URBAN_CONVENTIONAL, traction = VBCTraction.OVERHEAD_CATENARY,
            tracks = 4, designSpeedKmh = 100,
            viaduct = VBCViaductInput(
                structure = VBCDeckStructure.CONCRETE_VIADUCT,
                left = VBCSensitivity.GENERAL_RESIDENTIAL, right = VBCSensitivity.GENERAL_RESIDENTIAL, airportHeightCapCm = null,
            ),
            tunnel = null, curveRadiusM = 600, sectionLengthM = 700, neutralSection = null,
        ),
        VBCScenario(
            id = "S11", title = "單線懸臂極小半徑彎道", lineClass = VBCLineClass.ELEVATED_TRUNK, traction = VBCTraction.OVERHEAD_CATENARY,
            tracks = 1, designSpeedKmh = 85, viaduct = null, tunnel = null,
            curveRadiusM = 250, sectionLengthM = 200, neutralSection = null,
        ),
        VBCScenario(
            id = "S12", title = "高速線道碴隧道緊鄰月台端", lineClass = VBCLineClass.HIGH_SPEED, traction = VBCTraction.OVERHEAD_CATENARY,
            tracks = 2, designSpeedKmh = 260, viaduct = null,
            tunnel = VBCTunnelInput(tunnelLengthM = 6_000, trackBed = VBCTrackBed.BALLAST, turnoutThroatDistanceM = null, platformEndDistanceM = 30),
            curveRadiusM = 0, sectionLengthM = 220, neutralSection = null,
        ),
    )

    val standardCases = listOf(
        VBCStandardCase(
            id = "C01", scenario = "S01",
            expected = "barrier(L=semiEnclosedHood360cm@360cm/clr450/matrix,R=absorptiveWall240cm@240cm/clr330/matrix) ; hood(n/a) ; catenary(portalGantry,span=55m,sag=0cm,masts=21,posts=42,anchors=none)",
        ),
        VBCStandardCase(
            id = "C02", scenario = "S02",
            expected = "barrier(L=absorptiveWall240cm@240cm/clr330/matrix,R=absorptiveWall240cm@240cm/clr330/matrix) ; hood(len=34m,table=34m,want=34m,why=fit) ; catenary(portalGantry,span=55m,sag=0cm,masts=11,posts=22,anchors=none)",
        ),
        VBCStandardCase(
            id = "C03", scenario = "S03",
            expected = "barrier(n/a) ; hood(len=0m,table=0m,want=0m,why=notRequired) ; catenary(thirdRail,masts=0,posts=0,anchors=none)",
        ),
        VBCStandardCase(
            id = "C04", scenario = "S04",
            expected = "barrier(n/a) ; hood(len=0m,table=0m,want=0m,why=notRequired) ; catenary(cantileverSingle,span=25m,sag=27cm,masts=13,posts=13,anchors=none)",
        ),
        VBCStandardCase(
            id = "C05", scenario = "S05",
            expected = "barrier(L=lowParapet110cm@110cm/clr280/matrix+steelTruss,R=lowParapet110cm@110cm/clr280/matrix+steelTruss) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=0cm,masts=9,posts=18,anchors=none)",
        ),
        VBCStandardCase(
            id = "C06", scenario = "S06",
            expected = "barrier(n/a) ; hood(len=0m,table=22m,want=22m,why=turnoutThroat) ; catenary(portalGantry,span=55m,sag=0cm,masts=7,posts=14,anchors=none)",
        ),
        VBCStandardCase(
            id = "C07", scenario = "S06", turnoutOverrideM = 32,
            expected = "barrier(n/a) ; hood(len=12m,table=22m,want=22m,why=turnoutThroat) ; catenary(portalGantry,span=55m,sag=0cm,masts=7,posts=14,anchors=none)",
        ),
        VBCStandardCase(
            id = "C08", scenario = "S07",
            expected = "barrier(L=absorptiveWall240cm@240cm/clr280/matrix+airportCap,R=absorptiveWall240cm@240cm/clr280/matrix) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=0cm,masts=11,posts=22,anchors=none)",
        ),
        VBCStandardCase(
            id = "C09", scenario = "S07", heightCapOverrideCm = 100,
            expected = "barrier(L=none@0cm/clr280/matrix+airportCap,R=none@0cm/clr280/matrix+airportCap) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=0cm,masts=11,posts=22,anchors=none)",
        ),
        VBCStandardCase(
            id = "C10", scenario = "S08",
            expected = "barrier(n/a) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=0cm,masts=22,posts=44,anchors=480m/520m)",
        ),
        VBCStandardCase(
            id = "C11", scenario = "S09",
            expected = "barrier(L=fullAcousticTube@820cm/clr530/fullTube,R=fullAcousticTube@820cm/clr530/fullTube) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=27cm,masts=13,posts=26,anchors=none)",
        ),
        VBCStandardCase(
            id = "C12", scenario = "S10",
            expected = "barrier(L=absorptiveWall240cm@240cm/clr250/matrix,R=absorptiveWall240cm@240cm/clr250/matrix) ; hood(n/a) ; catenary(portalGantry,span=35m,sag=26cm,masts=21,posts=42,anchors=none)",
        ),
        VBCStandardCase(
            id = "C13", scenario = "S11",
            expected = "barrier(n/a) ; hood(n/a) ; catenary(radiusTooTight,R=250m,sag25=32cm,masts=0)",
        ),
        VBCStandardCase(
            id = "C14", scenario = "S11", radiusOverrideM = 261,
            expected = "barrier(n/a) ; hood(n/a) ; catenary(cantileverSingle,span=25m,sag=30cm,masts=9,posts=9,anchors=none)",
        ),
        VBCStandardCase(
            id = "C15", scenario = "S02", speedOverrideKmh = 250,
            expected = "barrier(L=absorptiveWall240cm@240cm/clr330/matrix,R=absorptiveWall240cm@240cm/clr330/matrix) ; hood(len=22m,table=22m,want=22m,why=fit) ; catenary(portalGantry,span=55m,sag=0cm,masts=11,posts=22,anchors=none)",
        ),
        VBCStandardCase(
            id = "C16", scenario = "S12",
            expected = "barrier(n/a) ; hood(len=12m,table=34m,want=22m,why=platformEnd) ; catenary(portalGantry,span=55m,sag=0cm,masts=5,posts=10,anchors=none)",
        ),
    )

    /** A constant by name; 0 when it is missing. */
    fun constant(name: String): Long = constants.firstOrNull { it.name == name }?.value ?: 0

    fun lineClassRule(lineClass: VBCLineClass): VBCLineClassRule? = lineClassRules.firstOrNull { it.lineClass == lineClass }

    fun barrierRule(type: VBCBarrierType): VBCBarrierRule? = barrierRules.firstOrNull { it.type == type }

    fun matrixBarrier(lineClass: VBCLineClass, sensitivity: VBCSensitivity): VBCBarrierType =
        barrierMatrix.firstOrNull { it.lineClass == lineClass && it.sensitivity == sensitivity }?.barrier ?: VBCBarrierType.NONE

    fun scenario(id: String): VBCScenario? = scenarios.firstOrNull { it.id == id }
}
