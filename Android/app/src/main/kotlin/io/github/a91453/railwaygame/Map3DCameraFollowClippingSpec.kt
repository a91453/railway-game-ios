package io.github.a91453.railwaygame

/*
 * Decision 2046: the Android copy of iOS's decision 1514
 * (Sources/GamePresentation/Map3DCameraFollowClippingSpec.swift), value by
 * value the same: the constants of the 3D map camera's clearance envelope over
 * terrain, water and viaducts, its tunnel-portal transition, its boom pullback
 * among buildings and its damping with a yaw rate limit, then the twelve
 * situations and the sixteen worked cases with their exact output lines. The
 * arithmetic is in Map3DCameraFollowClippingEngine.kt.
 *
 * Lengths and heights are in millimetres (`Mm`), angles in tenths of a degree
 * (`Decideg`; a heading in 0 until 3600, a pitch the angle below the horizon in
 * 0..900), times in milliseconds (`Ms`), ratios in thousandths (`Permille`).
 * Swift's `Int` has 64 bits, so every number is a `Long`.
 *
 * No renderer reads any of it, on iOS or here.
 * Map3DCameraFollowClippingEngineTest reads the Swift file and holds every
 * constant and table to it, so change the two together.
 */

/** The three ways the 3D camera can be held. */
internal enum class Map3DCameraFollowMode(val rawValue: String) {
    /** Free zoom and turn around a point on the map. */
    FREE_ORBIT("freeOrbit"),

    /** Behind and above a train, turning with it. */
    TRAIN_FOLLOW("trainFollow"),

    /** High over the cab, looking ahead down the line. */
    CAB_OVERLOOK("cabOverlook"),
}

/** Where a number comes from. */
internal enum class Map3DCameraClipProvenance(val rawValue: String) {
    /** Follows from the other numbers or from geometry; not to be tuned. */
    EXACT_MATH("exactMath"),

    /** The project's own starting value, to be tuned on a device. */
    GAME_DEFAULT("gameDefault"),
}

/** The unit a constant is counted in. */
internal enum class Map3DCameraClipUnit(val rawValue: String) {
    MM("mm"),
    DECIDEG("decideg"),
    DECIDEG_PER_SECOND("decidegPerSecond"),
    MS("ms"),
    PERMILLE("permille"),
}

/** One named constant of the contract; [name] is iOS's. */
internal data class Map3DCameraClipConstant(
    val name: String,
    val value: Long,
    val unit: Map3DCameraClipUnit,
    val provenance: Map3DCameraClipProvenance,
)

/** What a situation exercises. */
internal enum class Map3DCameraClipFocus(val rawValue: String) {
    GROUND_CLEARANCE("groundClearance"),
    TUNNEL_PORTAL("tunnelPortal"),
    BOOM_PULLBACK("boomPullback"),
    DAMPING("damping"),
}

/** The region a situation is set in. */
internal enum class Map3DCameraClipRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    JAPAN("japan"),
    HONG_KONG("hongKong"),
}

/** One real-world camera situation and the worked cases that pin it. */
internal data class Map3DCameraClipScenario(
    val id: String,
    val region: Map3DCameraClipRegion,
    val titleZh: String,
    val titleEn: String,
    val mode: Map3DCameraFollowMode,
    val focus: Map3DCameraClipFocus,
    val caseIDs: List<String>,
)

/** A worked case's input: which rule it runs, with what. */
internal sealed interface Map3DCameraClipCaseInput {
    val focus: Map3DCameraClipFocus
        get() = when (this) {
            is Map3DCameraGroundInput -> Map3DCameraClipFocus.GROUND_CLEARANCE
            is Map3DCameraTunnelInput -> Map3DCameraClipFocus.TUNNEL_PORTAL
            is Map3DCameraBoomInput -> Map3DCameraClipFocus.BOOM_PULLBACK
            is Map3DCameraDampingInput -> Map3DCameraClipFocus.DAMPING
        }
}

/** Rule 1's input: the eye's wanted height and the surfaces around it. */
internal data class Map3DCameraGroundInput(
    val mode: Map3DCameraFollowMode,
    /** The height the eye would take before the envelope. */
    val desiredAltitudeMm: Long,
    /** The ground under the eye. */
    val terrainHeightMm: Long,
    /** The water surface under the eye; `null` on land. */
    val waterSurfaceMm: Long?,
    /** The top of a viaduct deck under the eye; `null` when there is none. */
    val viaductDeckMm: Long?,
    /** The underside of a deck over the eye; `null` when the sky is open. */
    val overheadDeckBottomMm: Long?,
    /** The top of that deck; `null` takes the underside (a thin deck). */
    val overheadDeckTopMm: Long?,
) : Map3DCameraClipCaseInput

/** Rule 2's input: the train's nose against the nearest tunnel portal. */
internal data class Map3DCameraTunnelInput(
    /** From the nose to the portal: positive outside (before it or past it), negative how deep inside. */
    val distanceToPortalMm: Long,
    val isInsideTunnel: Boolean,
    /**
     * Whether the portal is ahead of the nose (an entrance) rather than behind
     * it (the exit just left). A positive distance alone cannot tell the two apart.
     */
    val portalAhead: Boolean,
    val trackHeightMm: Long,
    /** The highest ground over the tunnel near the nose; `null` with no data. */
    val ridgeHeightMm: Long?,
    /** The follow view's own pitch, below the horizon. */
    val basePitchDecideg: Long,
) : Map3DCameraClipCaseInput

/** Rule 3's input: the boom from the target to the eye and what blocks it. */
internal data class Map3DCameraBoomInput(
    val desiredBoomMm: Long,
    /** The nearest building along the line of sight from the target; `null` when nothing blocks it. */
    val nearestObstacleMm: Long?,
    val basePitchDecideg: Long,
) : Map3DCameraClipCaseInput

/** Rule 4's input: one frame of the smoothed look-at point and heading. */
internal data class Map3DCameraDampingInput(
    val mode: Map3DCameraFollowMode,
    /** The frame's step; held to `MIN_DT_MS..MAX_DT_MS`. */
    val dtMs: Long,
    val focusXMm: Long,
    val focusYMm: Long,
    val focusZMm: Long,
    val yawDecideg: Long,
    val targetXMm: Long,
    val targetYMm: Long,
    val targetZMm: Long,
    val targetYawDecideg: Long,
) : Map3DCameraClipCaseInput

/** One worked case and its exact output line. */
internal data class Map3DCameraClipCase(
    val id: String,
    val scenarioID: String,
    val input: Map3DCameraClipCaseInput,
    val expectedLine: String,
)

/** Decision 1514's registry: the constants, the twelve situations and the sixteen worked cases. */
internal object Map3DCameraFollowClippingRegistry {
    // Rule 1, the clearance envelope

    /** The eye's least height over the highest surface under it. */
    const val MIN_GROUND_CLEARANCE_MM = 2_500L

    /** The near-plane guard sphere around the eye. */
    const val NEAR_CLIP_GUARD_RADIUS_MM = 800L

    /** [MIN_GROUND_CLEARANCE_MM] + [NEAR_CLIP_GUARD_RADIUS_MM]. */
    const val SURFACE_FLOOR_OFFSET_MM = 3_300L

    /** The least room between the eye's guard sphere and a deck overhead. */
    const val OVERHEAD_CLEARANCE_MM = 1_800L

    /**
     * [SURFACE_FLOOR_OFFSET_MM] + [OVERHEAD_CLEARANCE_MM]: a gap under a deck
     * lower than this cannot hold the eye, which then leaves over the deck.
     */
    const val MIN_SANDWICH_GAP_MM = 5_100L

    // Rule 2, the tunnel portal

    /** Before an entrance the boom shortens and the view tips down over this run. */
    const val APPROACH_WINDOW_MM = 45_000L

    /** After the exit the boom lengthens back over this run. */
    const val EXIT_WINDOW_MM = 35_000L

    /** Inside, the eye stays this far over the ridge (or the track). */
    const val TUNNEL_OVERLOOK_CLEARANCE_MM = 12_000L

    /** The boom at the portal and inside, as a share of the follow boom. */
    const val TUNNEL_BOOM_FLOOR_PERMILLE = 450L

    /** The most the pitch tips down at the portal, over the follow pitch. */
    const val TUNNEL_PITCH_BOOST_DECIDEG = 200L

    /** Inside, the view looks down at least this steeply. */
    const val TUNNEL_OVERLOOK_PITCH_DECIDEG = 750L

    // Rule 3, the boom pullback

    const val BUILDING_MARGIN_MM = 1_500L
    const val MIN_SAFE_BOOM_MM = 6_000L

    /** A street canyon too narrow for [MIN_SAFE_BOOM_MM] looks down at least this steeply, over the roofs. */
    const val CANYON_OVERRIDE_PITCH_DECIDEG = 420L

    /** The follow booms the situations use: from this until [MAX_FOLLOW_BOOM_MM]. */
    const val MIN_FOLLOW_BOOM_MM = 18_000L
    const val MAX_FOLLOW_BOOM_MM = 120_000L

    // Rule 4, damping and the yaw rate limit

    const val MIN_DT_MS = 1L
    const val MAX_DT_MS = 100L
    const val FREE_ORBIT_DAMPING_GAIN_PERMILLE = 6_000L
    const val TRAIN_FOLLOW_DAMPING_GAIN_PERMILLE = 4_000L
    const val CAB_OVERLOOK_DAMPING_GAIN_PERMILLE = 8_000L

    /** The gain of a glide to a train some way off. */
    const val GLIDE_DAMPING_GAIN_PERMILLE = 2_500L
    const val MAX_YAW_RATE_DECIDEG_PER_SEC = 900L

    /** A jump of the target past this glides rather than damps. */
    const val SNAP_TELEPORT_THRESHOLD_MM = 500_000L

    /** A jump past this cuts through black rather than glides. */
    const val CUT_WITH_FADE_THRESHOLD_MM = 5_000_000L
    const val CUT_FADE_DURATION_MS = 400L

    // Units

    const val PERMILLE_SCALE = 1_000L
    const val MS_PER_SECOND = 1_000L
    const val FULL_CIRCLE_DECIDEG = 3_600L
    const val HALF_CIRCLE_DECIDEG = 1_800L
    const val STRAIGHT_DOWN_PITCH_DECIDEG = 900L

    /** The damping gain of each mode. */
    fun dampingGainPermille(mode: Map3DCameraFollowMode): Long = when (mode) {
        Map3DCameraFollowMode.FREE_ORBIT -> FREE_ORBIT_DAMPING_GAIN_PERMILLE
        Map3DCameraFollowMode.TRAIN_FOLLOW -> TRAIN_FOLLOW_DAMPING_GAIN_PERMILLE
        Map3DCameraFollowMode.CAB_OVERLOOK -> CAB_OVERLOOK_DAMPING_GAIN_PERMILLE
    }

    private fun exact(name: String, value: Long, unit: Map3DCameraClipUnit) =
        Map3DCameraClipConstant(name, value, unit, Map3DCameraClipProvenance.EXACT_MATH)

    private fun tuned(name: String, value: Long, unit: Map3DCameraClipUnit) =
        Map3DCameraClipConstant(name, value, unit, Map3DCameraClipProvenance.GAME_DEFAULT)

    /** Every constant, its unit and where it comes from. */
    val CONSTANTS: List<Map3DCameraClipConstant> = listOf(
        tuned("minGroundClearanceMm", MIN_GROUND_CLEARANCE_MM, Map3DCameraClipUnit.MM),
        tuned("nearClipGuardRadiusMm", NEAR_CLIP_GUARD_RADIUS_MM, Map3DCameraClipUnit.MM),
        exact("surfaceFloorOffsetMm", SURFACE_FLOOR_OFFSET_MM, Map3DCameraClipUnit.MM),
        tuned("overheadClearanceMm", OVERHEAD_CLEARANCE_MM, Map3DCameraClipUnit.MM),
        exact("minSandwichGapMm", MIN_SANDWICH_GAP_MM, Map3DCameraClipUnit.MM),
        tuned("approachWindowMm", APPROACH_WINDOW_MM, Map3DCameraClipUnit.MM),
        tuned("exitWindowMm", EXIT_WINDOW_MM, Map3DCameraClipUnit.MM),
        tuned("tunnelOverlookClearanceMm", TUNNEL_OVERLOOK_CLEARANCE_MM, Map3DCameraClipUnit.MM),
        tuned("tunnelBoomFloorPermille", TUNNEL_BOOM_FLOOR_PERMILLE, Map3DCameraClipUnit.PERMILLE),
        tuned("tunnelPitchBoostDecideg", TUNNEL_PITCH_BOOST_DECIDEG, Map3DCameraClipUnit.DECIDEG),
        tuned("tunnelOverlookPitchDecideg", TUNNEL_OVERLOOK_PITCH_DECIDEG, Map3DCameraClipUnit.DECIDEG),
        tuned("buildingMarginMm", BUILDING_MARGIN_MM, Map3DCameraClipUnit.MM),
        tuned("minSafeBoomMm", MIN_SAFE_BOOM_MM, Map3DCameraClipUnit.MM),
        tuned("canyonOverridePitchDecideg", CANYON_OVERRIDE_PITCH_DECIDEG, Map3DCameraClipUnit.DECIDEG),
        tuned("minFollowBoomMm", MIN_FOLLOW_BOOM_MM, Map3DCameraClipUnit.MM),
        tuned("maxFollowBoomMm", MAX_FOLLOW_BOOM_MM, Map3DCameraClipUnit.MM),
        exact("minDtMs", MIN_DT_MS, Map3DCameraClipUnit.MS),
        tuned("maxDtMs", MAX_DT_MS, Map3DCameraClipUnit.MS),
        tuned("freeOrbitDampingGainPermille", FREE_ORBIT_DAMPING_GAIN_PERMILLE, Map3DCameraClipUnit.PERMILLE),
        tuned("trainFollowDampingGainPermille", TRAIN_FOLLOW_DAMPING_GAIN_PERMILLE, Map3DCameraClipUnit.PERMILLE),
        tuned("cabOverlookDampingGainPermille", CAB_OVERLOOK_DAMPING_GAIN_PERMILLE, Map3DCameraClipUnit.PERMILLE),
        tuned("glideDampingGainPermille", GLIDE_DAMPING_GAIN_PERMILLE, Map3DCameraClipUnit.PERMILLE),
        tuned("maxYawRateDecidegPerSec", MAX_YAW_RATE_DECIDEG_PER_SEC, Map3DCameraClipUnit.DECIDEG_PER_SECOND),
        tuned("snapTeleportThresholdMm", SNAP_TELEPORT_THRESHOLD_MM, Map3DCameraClipUnit.MM),
        tuned("cutWithFadeThresholdMm", CUT_WITH_FADE_THRESHOLD_MM, Map3DCameraClipUnit.MM),
        tuned("cutFadeDurationMs", CUT_FADE_DURATION_MS, Map3DCameraClipUnit.MS),
        exact("permilleScale", PERMILLE_SCALE, Map3DCameraClipUnit.PERMILLE),
        exact("msPerSecond", MS_PER_SECOND, Map3DCameraClipUnit.MS),
        exact("fullCircleDecideg", FULL_CIRCLE_DECIDEG, Map3DCameraClipUnit.DECIDEG),
        exact("halfCircleDecideg", HALF_CIRCLE_DECIDEG, Map3DCameraClipUnit.DECIDEG),
        exact("straightDownPitchDecideg", STRAIGHT_DOWN_PITCH_DECIDEG, Map3DCameraClipUnit.DECIDEG),
    )

    /** The constants still to be tuned by hand on a device. */
    val pendingConstants: List<Map3DCameraClipConstant>
        get() = CONSTANTS.filter { it.provenance == Map3DCameraClipProvenance.GAME_DEFAULT }

    // The twelve situations

    val SCENARIOS: List<Map3DCameraClipScenario> = listOf(
        Map3DCameraClipScenario(
            id = "S01", region = Map3DCameraClipRegion.TAIWAN, titleZh = "淡水河高架下夾層逃逸",
            titleEn = "Escaping the gap under a Tamsui River viaduct",
            mode = Map3DCameraFollowMode.TRAIN_FOLLOW, focus = Map3DCameraClipFocus.GROUND_CLEARANCE, caseIDs = listOf("V01", "V02"),
        ),
        Map3DCameraClipScenario(
            id = "S02", region = Map3DCameraClipRegion.TAIWAN, titleZh = "北迴線山岳隧道進洞前縮臂",
            titleEn = "Shortening the boom before a North-Link mountain tunnel",
            mode = Map3DCameraFollowMode.TRAIN_FOLLOW, focus = Map3DCameraClipFocus.TUNNEL_PORTAL, caseIDs = listOf("V06", "V07"),
        ),
        Map3DCameraClipScenario(
            id = "S03", region = Map3DCameraClipRegion.TAIWAN, titleZh = "花東線隧道洞內山脊俯視",
            titleEn = "Looking down from over the ridge inside a Hualien–Taitung line tunnel",
            mode = Map3DCameraFollowMode.TRAIN_FOLLOW, focus = Map3DCameraClipFocus.TUNNEL_PORTAL, caseIDs = listOf("V08"),
        ),
        Map3DCameraClipScenario(
            id = "S04", region = Map3DCameraClipRegion.TAIWAN, titleZh = "北迴線出洞平滑釋放",
            titleEn = "Letting the boom out after a North-Link tunnel exit",
            mode = Map3DCameraFollowMode.TRAIN_FOLLOW, focus = Map3DCameraClipFocus.TUNNEL_PORTAL, caseIDs = listOf("V09"),
        ),
        Map3DCameraClipScenario(
            id = "S05", region = Map3DCameraClipRegion.JAPAN, titleZh = "東京丸之內超高密大樓峽谷縮臂",
            titleEn = "Boom pullback in the Marunouchi tower canyon, Tokyo",
            mode = Map3DCameraFollowMode.TRAIN_FOLLOW, focus = Map3DCameraClipFocus.BOOM_PULLBACK, caseIDs = listOf("V12"),
        ),
        Map3DCameraClipScenario(
            id = "S06", region = Map3DCameraClipRegion.JAPAN, titleZh = "新宿急彎道岔限速防甩尾",
            titleEn = "Yaw rate limit through the Shinjuku sharp-curve turnouts",
            mode = Map3DCameraFollowMode.TRAIN_FOLLOW, focus = Map3DCameraClipFocus.DAMPING, caseIDs = listOf("V13"),
        ),
        Map3DCameraClipScenario(
            id = "S07", region = Map3DCameraClipRegion.JAPAN, titleZh = "關西新幹線高架高速跟車",
            titleEn = "Following on the Kansai Shinkansen viaduct",
            mode = Map3DCameraFollowMode.TRAIN_FOLLOW, focus = Map3DCameraClipFocus.GROUND_CLEARANCE, caseIDs = listOf("V03", "V05"),
        ),
        Map3DCameraClipScenario(
            id = "S08", region = Map3DCameraClipRegion.HONG_KONG, titleZh = "香港維港海岸水面淨空",
            titleEn = "Water clearance on the Victoria Harbour shore",
            mode = Map3DCameraFollowMode.FREE_ORBIT, focus = Map3DCameraClipFocus.GROUND_CLEARANCE, caseIDs = listOf("V04"),
        ),
        Map3DCameraClipScenario(
            id = "S09", region = Map3DCameraClipRegion.JAPAN, titleZh = "折返終點 180° 換端防暈眩",
            titleEn = "A 180° reversal at a terminus without a whip",
            mode = Map3DCameraFollowMode.CAB_OVERLOOK, focus = Map3DCameraClipFocus.DAMPING, caseIDs = listOf("V14"),
        ),
        Map3DCameraClipScenario(
            id = "S10", region = Map3DCameraClipRegion.TAIWAN, titleZh = "同城滑行換車與跨城遠距切車",
            titleEn = "Gliding to a train nearby, cutting to one in another city",
            mode = Map3DCameraFollowMode.TRAIN_FOLLOW, focus = Map3DCameraClipFocus.DAMPING, caseIDs = listOf("V15", "V16"),
        ),
        Map3DCameraClipScenario(
            id = "S11", region = Map3DCameraClipRegion.JAPAN, titleZh = "大阪梅田高樓街區一般縮臂",
            titleEn = "An ordinary boom pullback among the Umeda towers, Osaka",
            mode = Map3DCameraFollowMode.TRAIN_FOLLOW, focus = Map3DCameraClipFocus.BOOM_PULLBACK, caseIDs = listOf("V11"),
        ),
        Map3DCameraClipScenario(
            id = "S12", region = Map3DCameraClipRegion.TAIWAN, titleZh = "南迴線中央隧道無山脊資料保底",
            titleEn = "The South-Link Central Tunnel with no ridge data",
            mode = Map3DCameraFollowMode.TRAIN_FOLLOW, focus = Map3DCameraClipFocus.TUNNEL_PORTAL, caseIDs = listOf("V10"),
        ),
    )

    // The sixteen worked cases

    val CASES: List<Map3DCameraClipCase> = listOf(
        Map3DCameraClipCase(
            id = "V01", scenarioID = "S01",
            input = Map3DCameraGroundInput(
                mode = Map3DCameraFollowMode.TRAIN_FOLLOW, desiredAltitudeMm = 5_000L, terrainHeightMm = 3_000L,
                waterSurfaceMm = null, viaductDeckMm = null, overheadDeckBottomMm = 7_500L, overheadDeckTopMm = 9_500L,
            ),
            expectedLine = "V01 ground mode=trainFollow surface=3000 floor=6300 gap=4500 outcome=escapeAboveViaduct altitude=12800 lift=7800",
        ),
        Map3DCameraClipCase(
            id = "V02", scenarioID = "S01",
            input = Map3DCameraGroundInput(
                mode = Map3DCameraFollowMode.TRAIN_FOLLOW, desiredAltitudeMm = 4_000L, terrainHeightMm = 2_000L,
                waterSurfaceMm = 1_200L, viaductDeckMm = null, overheadDeckBottomMm = 7_100L, overheadDeckTopMm = 9_100L,
            ),
            expectedLine = "V02 ground mode=trainFollow surface=2000 floor=5300 gap=5100 outcome=clampedAboveSurface altitude=5300 lift=1300",
        ),
        Map3DCameraClipCase(
            id = "V03", scenarioID = "S07",
            input = Map3DCameraGroundInput(
                mode = Map3DCameraFollowMode.FREE_ORBIT, desiredAltitudeMm = 11_000L, terrainHeightMm = 0L, waterSurfaceMm = null,
                viaductDeckMm = null, overheadDeckBottomMm = 12_000L, overheadDeckTopMm = 14_000L,
            ),
            expectedLine = "V03 ground mode=freeOrbit surface=0 floor=3300 gap=12000 outcome=clampedBelowDeck altitude=10200 lift=-800",
        ),
        Map3DCameraClipCase(
            id = "V04", scenarioID = "S08",
            input = Map3DCameraGroundInput(
                mode = Map3DCameraFollowMode.FREE_ORBIT, desiredAltitudeMm = 1_200L, terrainHeightMm = -5_000L, waterSurfaceMm = 0L,
                viaductDeckMm = null, overheadDeckBottomMm = null, overheadDeckTopMm = null,
            ),
            expectedLine = "V04 ground mode=freeOrbit surface=0 floor=3300 gap=- outcome=clampedAboveSurface altitude=3300 lift=2100",
        ),
        Map3DCameraClipCase(
            id = "V05", scenarioID = "S07",
            input = Map3DCameraGroundInput(
                mode = Map3DCameraFollowMode.TRAIN_FOLLOW, desiredAltitudeMm = 15_000L, terrainHeightMm = 1_000L,
                waterSurfaceMm = null, viaductDeckMm = 13_000L, overheadDeckBottomMm = null, overheadDeckTopMm = null,
            ),
            expectedLine = "V05 ground mode=trainFollow surface=13000 floor=16300 gap=- outcome=clampedAboveSurface altitude=16300 lift=1300",
        ),
        Map3DCameraClipCase(
            id = "V06", scenarioID = "S02",
            input = Map3DCameraTunnelInput(
                distanceToPortalMm = 22_500L, isInsideTunnel = false, portalAhead = true, trackHeightMm = 40_000L,
                ridgeHeightMm = 160_000L, basePitchDecideg = 300L,
            ),
            expectedLine = "V06 tunnel phase=approachingPortal progress=500 boom=725 pitch=400 minAltitude=- base=-",
        ),
        Map3DCameraClipCase(
            id = "V07", scenarioID = "S02",
            input = Map3DCameraTunnelInput(
                distanceToPortalMm = 0L, isInsideTunnel = false, portalAhead = true, trackHeightMm = 40_000L,
                ridgeHeightMm = 160_000L, basePitchDecideg = 300L,
            ),
            expectedLine = "V07 tunnel phase=approachingPortal progress=1000 boom=450 pitch=500 minAltitude=- base=-",
        ),
        Map3DCameraClipCase(
            id = "V08", scenarioID = "S03",
            input = Map3DCameraTunnelInput(
                distanceToPortalMm = -600_000L, isInsideTunnel = true, portalAhead = true, trackHeightMm = 120_000L,
                ridgeHeightMm = 310_000L, basePitchDecideg = 300L,
            ),
            expectedLine = "V08 tunnel phase=insideTunnelOverlook progress=1000 boom=450 pitch=750 minAltitude=322000 base=ridge",
        ),
        Map3DCameraClipCase(
            id = "V09", scenarioID = "S04",
            input = Map3DCameraTunnelInput(
                distanceToPortalMm = 7_000L, isInsideTunnel = false, portalAhead = false, trackHeightMm = 40_000L,
                ridgeHeightMm = 150_000L, basePitchDecideg = 300L,
            ),
            expectedLine = "V09 tunnel phase=exitingPortal progress=800 boom=560 pitch=460 minAltitude=- base=-",
        ),
        Map3DCameraClipCase(
            id = "V10", scenarioID = "S12",
            input = Map3DCameraTunnelInput(
                distanceToPortalMm = -2_000_000L, isInsideTunnel = true, portalAhead = true, trackHeightMm = 85_000L,
                ridgeHeightMm = null, basePitchDecideg = 300L,
            ),
            expectedLine = "V10 tunnel phase=insideTunnelOverlook progress=1000 boom=450 pitch=750 minAltitude=97000 base=track",
        ),
        Map3DCameraClipCase(
            id = "V11", scenarioID = "S11",
            input = Map3DCameraBoomInput(
                desiredBoomMm = 60_000L, nearestObstacleMm = 30_000L, basePitchDecideg = 350L,
            ),
            expectedLine = "V11 boom boom=28500 pullback=true delta=31500 override=false pitch=350",
        ),
        Map3DCameraClipCase(
            id = "V12", scenarioID = "S05",
            input = Map3DCameraBoomInput(
                desiredBoomMm = 40_000L, nearestObstacleMm = 5_000L, basePitchDecideg = 300L,
            ),
            expectedLine = "V12 boom boom=6000 pullback=true delta=34000 override=true pitch=420",
        ),
        Map3DCameraClipCase(
            id = "V13", scenarioID = "S06",
            input = Map3DCameraDampingInput(
                mode = Map3DCameraFollowMode.TRAIN_FOLLOW, dtMs = 16L, focusXMm = 1_000_000L, focusYMm = 2_000_000L,
                focusZMm = 15_000L, yawDecideg = 3_550L, targetXMm = 1_000_400L, targetYMm = 2_001_200L, targetZMm = 15_000L,
                targetYawDecideg = 300L,
            ),
            expectedLine = "V13 damping mode=trainFollow dt=16 transition=continuousDamp alpha=64 focus=1000025,2000076,15000 yawDelta=350 yawStep=14 yawClamped=true yaw=3564 fade=0",
        ),
        Map3DCameraClipCase(
            id = "V14", scenarioID = "S09",
            input = Map3DCameraDampingInput(
                mode = Map3DCameraFollowMode.CAB_OVERLOOK, dtMs = 8L, focusXMm = 0L, focusYMm = 0L, focusZMm = 20_000L,
                yawDecideg = 0L, targetXMm = 3L, targetYMm = -2L, targetZMm = 20_000L, targetYawDecideg = 1_800L,
            ),
            expectedLine = "V14 damping mode=cabOverlook dt=8 transition=continuousDamp alpha=64 focus=1,-1,20000 yawDelta=1800 yawStep=7 yawClamped=true yaw=7 fade=0",
        ),
        Map3DCameraClipCase(
            id = "V15", scenarioID = "S10",
            input = Map3DCameraDampingInput(
                mode = Map3DCameraFollowMode.TRAIN_FOLLOW, dtMs = 33L, focusXMm = 0L, focusYMm = 0L, focusZMm = 10_000L,
                yawDecideg = 900L, targetXMm = 800_000L, targetYMm = -300_000L, targetZMm = 12_000L, targetYawDecideg = 2_700L,
            ),
            expectedLine = "V15 damping mode=trainFollow dt=33 transition=glideTransition alpha=82 focus=65600,-24600,10164 yawDelta=1800 yawStep=29 yawClamped=true yaw=929 fade=0",
        ),
        Map3DCameraClipCase(
            id = "V16", scenarioID = "S10",
            input = Map3DCameraDampingInput(
                mode = Map3DCameraFollowMode.TRAIN_FOLLOW, dtMs = 16L, focusXMm = 0L, focusYMm = 0L, focusZMm = 10_000L,
                yawDecideg = 900L, targetXMm = 30_000_000L, targetYMm = 12_000_000L, targetZMm = 25_000L, targetYawDecideg = 2_250L,
            ),
            expectedLine = "V16 damping mode=trainFollow dt=16 transition=cutWithFade alpha=1000 focus=30000000,12000000,25000 yawDelta=1350 yawStep=1350 yawClamped=false yaw=2250 fade=400",
        ),
    )

    /**
     * What is wrong with the registry; empty when it holds together. The tables
     * are arguments only so that a test can hand over broken ones.
     */
    fun problems(
        constants: List<Map3DCameraClipConstant> = CONSTANTS,
        scenarios: List<Map3DCameraClipScenario> = SCENARIOS,
        cases: List<Map3DCameraClipCase> = CASES,
    ): List<String> {
        val found = mutableListOf<String>()
        if (SURFACE_FLOOR_OFFSET_MM != MIN_GROUND_CLEARANCE_MM + NEAR_CLIP_GUARD_RADIUS_MM) {
            found += "surfaceFloorOffsetMm is not minGroundClearanceMm + nearClipGuardRadiusMm"
        }
        if (MIN_SANDWICH_GAP_MM != SURFACE_FLOOR_OFFSET_MM + OVERHEAD_CLEARANCE_MM) {
            found += "minSandwichGapMm is not surfaceFloorOffsetMm + overheadClearanceMm"
        }
        if (HALF_CIRCLE_DECIDEG * 2 != FULL_CIRCLE_DECIDEG || STRAIGHT_DOWN_PITCH_DECIDEG * 4 != FULL_CIRCLE_DECIDEG) {
            found += "the circle constants do not agree"
        }
        if (!(MIN_DT_MS == 1L && MIN_DT_MS < MAX_DT_MS)) found += "dt bounds are not 1 ... maxDtMs"
        if (!(TUNNEL_BOOM_FLOOR_PERMILLE > 0 && TUNNEL_BOOM_FLOOR_PERMILLE < PERMILLE_SCALE)) {
            found += "tunnelBoomFloorPermille is outside 1 ..< 1000"
        }
        if (!(SNAP_TELEPORT_THRESHOLD_MM < CUT_WITH_FADE_THRESHOLD_MM)) found += "the glide threshold is not under the cut threshold"
        if (!(MIN_SAFE_BOOM_MM < MIN_FOLLOW_BOOM_MM && MIN_FOLLOW_BOOM_MM < MAX_FOLLOW_BOOM_MM)) found += "boom bounds out of order"
        for (mode in Map3DCameraFollowMode.entries) {
            if (dampingGainPermille(mode) < PERMILLE_SCALE) found += "${mode.rawValue} damping gain is under $PERMILLE_SCALE"
        }
        val names = mutableSetOf<String>()
        for (constant in constants) {
            if (!names.add(constant.name)) found += "constant ${constant.name} listed twice"
        }
        if (scenarios.size != 12) found += "${scenarios.size} scenarios, not 12"
        if (cases.size != 16) found += "${cases.size} cases, not 16"
        if (scenarios.map { it.id }.toSet().size != scenarios.size) found += "duplicate scenario id"
        if (cases.map { it.id }.toSet().size != cases.size) found += "duplicate case id"
        if (scenarios.map { it.region }.toSet() != Map3DCameraClipRegion.entries.toSet()) found += "a region has no scenario"
        if (scenarios.map { it.focus }.toSet() != Map3DCameraClipFocus.entries.toSet()) found += "a rule has no scenario"
        for ((index, item) in cases.withIndex()) {
            val id = "V" + "${index + 1}".padStart(2, '0')
            if (item.id != id) found += "case ${index + 1} is ${item.id}, not $id"
            if (!item.expectedLine.startsWith(item.id + " ")) found += "${item.id} line does not start with its id"
            val scenario = scenarios.firstOrNull { it.id == item.scenarioID }
            if (scenario == null) {
                found += "${item.id} names unknown scenario ${item.scenarioID}"
                continue
            }
            if (item.id !in scenario.caseIDs) found += "${scenario.id} does not list ${item.id}"
            val input = item.input
            if (scenario.focus != input.focus) found += "${item.id} runs another rule than ${scenario.id}"
            if (input is Map3DCameraBoomInput && input.desiredBoomMm !in MIN_FOLLOW_BOOM_MM until MAX_FOLLOW_BOOM_MM) {
                found += "${item.id} boom outside $MIN_FOLLOW_BOOM_MM ..< $MAX_FOLLOW_BOOM_MM"
            }
            if (input is Map3DCameraGroundInput && (input.overheadDeckBottomMm == null) != (input.overheadDeckTopMm == null)) {
                found += "${item.id} gives only one side of the overhead deck"
            }
        }
        for (scenario in scenarios) {
            if (scenario.caseIDs.isEmpty()) found += "${scenario.id} has no case"
            for (caseID in scenario.caseIDs) {
                if (cases.none { it.id == caseID && it.scenarioID == scenario.id }) {
                    found += "${scenario.id} lists $caseID, which is not its case"
                }
            }
        }
        return found
    }
}
