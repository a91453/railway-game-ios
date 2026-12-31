package io.github.a91453.railwaygame

/*
 * Decision 2071: Android 1:1 deterministic counterpart of
 * Sources/GamePresentation/Map3DStationWalkSpec.swift.
 *
 * Pure values only: constants, camera and input modes, walkable polygons,
 * pillar obstacles, vertical connectors, the five-storey Minquan West
 * station layout aligned with StationCutaway.Plan.MINQUAN_WEST, trilingual
 * accessibility strings, and sixteen cross-platform worked cases pinned by
 * an FNV-1a 64-bit digest.
 *
 * Every quantity is a 64-bit whole integer (`Long`): lengths and
 * coordinates in millimetres (`Mm`), angles in tenths of a degree
 * (`Decideg`), times in milliseconds (`Ms`), and ratios in thousandths
 * (`Permille`). Zero floating-point numbers or Android platform types
 * appear in this file. Nothing here touches GameCore, saves, or Filament.
 */

/** How the station-walk camera frames the player. */
internal enum class Map3DStationWalkCameraMode(val rawValue: String) {
    /** Default miniature third-person over-shoulder view with three boom presets. */
    OVER_SHOULDER_MINIATURE("overShoulderMiniature"),

    /** Optional first-person eye-level view at 1,600 mm above the floor. */
    FIRST_PERSON_1600_MM("firstPerson1600Mm"),
}

/** How the player moves through the station. */
internal enum class Map3DStationWalkInputMode(val rawValue: String) {
    /** Default one-handed tap-on-floor movement with drag look. */
    TAP_TO_MOVE("tapToMove"),

    /** Left movement stick (120 permille deadzone, sprint over 1,350 permille) + right look. */
    DUAL_STICK("dualStick"),

    /** Guided auto-walk along a station route (or stop-by-stop jump under Reduce Motion). */
    GUIDED_ROUTE("guidedRoute"),
}

/** Which shoulder the miniature over-shoulder camera sits behind. */
internal enum class Map3DStationWalkShoulderSide(val rawValue: String) {
    RIGHT("right"),
    LEFT("left"),
}

/** Three supported player languages for VoiceOver / TalkBack guidance. */
internal enum class Map3DStationWalkLanguage(val rawValue: String) {
    EN("en"),
    ZH_HANT("zhHant"),
    JA("ja"),
}

/** Where a contract constant comes from. */
internal enum class Map3DStationWalkProvenance(val rawValue: String) {
    EXACT_MATH("exactMath"),
    GAME_DEFAULT("gameDefault"),
}

/** Unit of a contract constant. */
internal enum class Map3DStationWalkUnit(val rawValue: String) {
    MM("mm"),
    MM_PER_SECOND("mmPerSecond"),
    DECIDEG("decideg"),
    DECIDEG_PER_SECOND("decidegPerSecond"),
    MS("ms"),
    PERMILLE("permille"),
    SCALE("scale"),
    MULTIPLIER("multiplier"),
}

/** One named constant of the contract. */
internal data class Map3DStationWalkConstant(
    val name: String,
    val value: Long,
    val unit: Map3DStationWalkUnit,
    val provenance: Map3DStationWalkProvenance,
)

/** A horizontal floor position in millimetres (x east, z south). */
internal data class Map3DWalkPointXZMm(
    val xMm: Long,
    val zMm: Long,
)

/** A 3D position in millimetres (x east, y up from street, z south). */
internal data class Map3DWalkPoint3DMm(
    val xMm: Long,
    val yMm: Long,
    val zMm: Long,
)

/** A 2D axis-aligned obstacle box (pillar, gate bank, shaft) excluded from walking. */
internal data class Map3DWalkBoxXZMm(
    val id: String,
    val minXMm: Long,
    val maxXMm: Long,
    val minZMm: Long,
    val maxZMm: Long,
)

/** A 3D architectural blocker (wall, pillar, bulkhead) checked by the 5-ray camera. */
internal data class Map3DWalkBox3DMm(
    val id: String,
    val minXMm: Long,
    val maxXMm: Long,
    val minYMm: Long,
    val maxYMm: Long,
    val minZMm: Long,
    val maxZMm: Long,
)

/** One walkable storey zone: simple polygon pre-deducted for yellow lines and walls. */
internal data class Map3DWalkableZone(
    val id: String,
    val storeyCode: String,
    val floorYMm: Long,
    val ceilingYMm: Long,
    val polygonMm: List<Map3DWalkPointXZMm>,
    val obstaclesMm: List<Map3DWalkBoxXZMm>,
    val isPlatform: Boolean,
    val yellowLineSetbackMm: Long,
)

/** Kind of vertical connection between two storeys. */
internal enum class Map3DVerticalConnectorKind(val rawValue: String) {
    STAIRS("stairs"),
    ESCALATOR("escalator"),
    LIFT("lift"),
}

/** A bidirectional vertical link connecting two storeys. */
internal data class Map3DVerticalConnector(
    val id: String,
    val kind: Map3DVerticalConnectorKind,
    val fromStorey: String,
    val fromXZMm: Map3DWalkPointXZMm,
    val fromYMm: Long,
    val toStorey: String,
    val toXZMm: Map3DWalkPointXZMm,
    val toYMm: Long,
) {
    val isStepFree: Boolean get() = kind == Map3DVerticalConnectorKind.LIFT
}

/** Semantic kind of a guided-route waypoint. */
internal enum class Map3DWalkRouteWaypointKind(val rawValue: String) {
    EXIT("exit"),
    GATE("gate"),
    CONCOURSE("concourse"),
    STAIRS("stairs"),
    ESCALATOR("escalator"),
    LIFT("lift"),
    PLATFORM("platform");

    /** Whether Reduce Motion key-stop jumping pauses at this waypoint. */
    val isKeyStop: Boolean get() = this != CONCOURSE
}

/** One waypoint along a guided station walk route. */
internal data class Map3DWalkRouteWaypoint(
    val kind: Map3DWalkRouteWaypointKind,
    val storeyCode: String,
    val xMm: Long,
    val yMm: Long,
    val zMm: Long,
    val labelKey: String,
)

/** A named multi-storey guided route through a station. */
internal data class Map3DWalkGuidedRoute(
    val id: String,
    val exitNumber: Long?,
    val titleEn: String,
    val titleZhHant: String,
    val titleJa: String,
    val waypoints: List<Map3DWalkRouteWaypoint>,
) {
    val isStepFree: Boolean
        get() = waypoints.none {
            it.kind == Map3DWalkRouteWaypointKind.STAIRS || it.kind == Map3DWalkRouteWaypointKind.ESCALATOR
        }
}

/** Complete walkable layout of a single-storey outdoor platform or multi-storey station. */
internal data class Map3DStationWalkLayout(
    val stationID: String,
    val zones: List<Map3DWalkableZone>,
    val connectors: List<Map3DVerticalConnector>,
    val cameraBlockers: List<Map3DWalkBox3DMm>,
    val guidedRoutes: List<Map3DWalkGuidedRoute>,
) {
    fun zoneForStorey(storeyCode: String): Map3DWalkableZone? = zones.firstOrNull { it.storeyCode == storeyCode }

    fun route(id: String): Map3DWalkGuidedRoute? = guidedRoutes.firstOrNull { it.id == id }
}

/** Dimensions used to auto-generate a rectangular outdoor platform walkable zone. */
internal data class Map3DOutdoorPlatformSpec(
    val zoneID: String,
    val centerXMm: Long,
    val centerZMm: Long,
    val floorYMm: Long,
    val clearanceHeightMm: Long,
    val lengthMm: Long,
    val widthMm: Long,
    val headingDecideg: Long,
    val isIslandPlatform: Boolean,
)

/** Transient presentation-layer state of a station walk session (never saved). */
internal data class Map3DStationWalkState(
    val storeyCode: String,
    val xMm: Long,
    val yMm: Long,
    val zMm: Long,
    val headingDecideg: Long,
    val pitchDecideg: Long,
    val cameraMode: Map3DStationWalkCameraMode,
    val shoulderSide: Map3DStationWalkShoulderSide,
    val boomPresetIndex: Long,
    val currentBoomMm: Long,
    val avatarOpacityPermille: Long,
    val savedGameSpeedBeforeEntry: Long?,
    val activeInputMode: Map3DStationWalkInputMode,
    val tapDestination: Map3DWalkPointXZMm?,
    val activeRouteID: String?,
    val activeRouteWaypointIndex: Long,
    val isFastWalking: Boolean,
    val reduceMotion: Boolean,
)

/** One frame of input into the station walk engine. */
internal data class Map3DStationWalkCommand(
    val dtMs: Long = 16L,
    val inputMode: Map3DStationWalkInputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
    val tapTargetXZMm: Map3DWalkPointXZMm? = null,
    val tapFastWalk: Boolean = false,
    val moveStickXPermille: Long = 0L,
    val moveStickYPermille: Long = 0L,
    val lookYawDeltaDecideg: Long = 0L,
    val lookPitchDeltaDecideg: Long = 0L,
    val requestedConnectorID: String? = null,
    val guidedRouteID: String? = null,
    val advanceKeyStop: Boolean = false,
    val reduceMotion: Boolean = false,
    val outdoorGroundHeightMm: Long? = null,
    val outdoorOverheadDeckBottomMm: Long? = null,
    val outdoorOverheadDeckTopMm: Long? = null,
)

/** Kind of VoiceOver / TalkBack event emitted by a station walk step. */
internal enum class Map3DStationWalkAnnouncementKind(val rawValue: String) {
    ENTERED_STATION("enteredStation"),
    MOVED_ON_STOREY("movedOnStorey"),
    CLAMPED_AT_BOUNDARY("clampedAtBoundary"),
    CHANGED_STOREY("changedStorey"),
    GUIDED_STEP("guidedStep"),
    ARRIVED_DESTINATION("arrivedDestination"),
    CAMERA_MODE_CHANGED("cameraModeChanged"),
}

/** Structured accessibility announcement produced by the engine. */
internal data class Map3DStationWalkAnnouncement(
    val kind: Map3DStationWalkAnnouncementKind,
    val storeyCode: String,
    val targetLabelKey: String,
    val distanceM: Long,
    val isPlatform: Boolean,
    val isStepFree: Boolean,
)

/** Which built-in station layout a worked case runs against. */
internal enum class Map3DStationWalkCaseStation(val rawValue: String) {
    MINQUAN_WEST("minquanWest"),
    OUTDOOR_ISLAND_120X9("outdoorIsland120x9"),
    OUTDOOR_ELEVATED_120X9("outdoorElevated120x9"),
}

/** Input of one cross-platform worked case. */
internal sealed interface Map3DStationWalkCaseInput {
    data class OutdoorPlatform(
        val spec: Map3DOutdoorPlatformSpec,
        val tapXZMm: Map3DWalkPointXZMm,
    ) : Map3DStationWalkCaseInput

    data class WalkStep(
        val station: Map3DStationWalkCaseStation,
        val initialState: Map3DStationWalkState,
        val command: Map3DStationWalkCommand,
    ) : Map3DStationWalkCaseInput

    data class CameraPullbackAndRelease(
        val initialBoomMm: Long,
        val blocker: Map3DWalkBox3DMm,
        val releaseDtMs: Long,
    ) : Map3DStationWalkCaseInput

    data class SessionLifecycleAndRoutes(
        val priorGameSpeed: Long,
        val language: Map3DStationWalkLanguage,
    ) : Map3DStationWalkCaseInput
}

/** One of the 16 cross-platform worked cases and its exact expected output line. */
internal data class Map3DStationWalkCase(
    val id: String,
    val summary: String,
    val input: Map3DStationWalkCaseInput,
    val expectedLine: String,
)

/** Decision 2071's registry: constants, integer sine lookup table, Minquan West 5-storey layout, and 16 worked cases. */
internal object Map3DStationWalkRegistry {
    // Walking speeds

    const val WALK_SPEED_MM_PER_SEC = 1_600L
    const val FAST_WALK_SPEED_MM_PER_SEC = 3_000L
    const val STAIRS_SPEED_MM_PER_SEC = 1_000L
    const val ESCALATOR_SPEED_MM_PER_SEC = 800L
    const val LIFT_SPEED_MM_PER_SEC = 1_200L

    // Dual-stick input

    const val STICK_DEADZONE_PERMILLE = 120L
    const val STICK_FAST_WALK_THRESHOLD_PERMILLE = 1_350L
    const val STICK_MAX_MAGNITUDE_PERMILLE = 1_500L
    const val STICK_YAW_RATE_DECIDEG_PER_SEC = 900L
    const val STICK_PITCH_RATE_DECIDEG_PER_SEC = 600L

    // Containment & platform safety

    /** Aligns with [Map3DStationCrowdFlowRegistry.YELLOW_LINE_SETBACK_MM] (decision 1518). */
    const val YELLOW_LINE_SETBACK_MM = 800L
    const val WALL_PADDING_MM = 300L
    const val AVATAR_RADIUS_MM = 300L
    const val MIN_OUTDOOR_WALK_WIDTH_MM = 600L
    const val TAP_ARRIVAL_TOLERANCE_MM = 120L
    const val CONNECTOR_TRIGGER_RADIUS_MM = 1_500L

    // Camera presets & geometry

    const val OVER_SHOULDER_BOOM_SHORT_MM = 2_700L
    const val OVER_SHOULDER_BOOM_MEDIUM_MM = 4_100L
    const val OVER_SHOULDER_BOOM_LONG_MM = 6_000L
    const val FIRST_PERSON_EYE_HEIGHT_MM = 1_600L
    const val SHOULDER_HEIGHT_MM = 1_450L
    const val SHOULDER_LATERAL_OFFSET_MM = 380L
    const val PITCH_MIN_DECIDEG = -300L
    const val PITCH_MAX_DECIDEG = 600L
    const val DEFAULT_OVER_SHOULDER_PITCH_DECIDEG = 140L
    const val DEFAULT_FIRST_PERSON_PITCH_DECIDEG = 40L
    const val CAMERA_LENS_DECIDEG = 580L

    // 5-ray anti-clipping & asymmetric damping

    const val RAY_SIDE_OFFSET_MM = 250L
    const val RAY_UP_OFFSET_MM = 200L
    const val RAY_DOWN_OFFSET_MM = 150L
    const val CAMERA_WALL_MARGIN_MM = 250L
    const val MIN_CAMERA_BOOM_MM = 600L
    const val BOOM_PULL_IN_ALPHA_PERMILLE = 1_000L

    /** Aligns with [Map3DCameraFollowClippingRegistry.GLIDE_DAMPING_GAIN_PERMILLE] (decision 1514). */
    const val BOOM_RELEASE_GAIN_PERMILLE = 2_500L

    // Near-camera avatar opacity fade

    const val AVATAR_FADE_START_MM = 900L
    const val AVATAR_FADE_ZERO_MM = 550L

    // Time step, game speed & units

    const val MIN_DT_MS = 1L
    const val MAX_DT_MS = 100L
    const val FORCED_WALK_GAME_SPEED_MULTIPLIER = 1L
    const val PERMILLE_SCALE = 1_000L
    const val MS_PER_SECOND = 1_000L
    const val FULL_CIRCLE_DECIDEG = 3_600L
    const val HALF_CIRCLE_DECIDEG = 1_800L
    const val TRIG_SCALE = 10_000L
    const val ROUTE_LENGTH_TOLERANCE_PERMILLE = 20L

    /** The three over-shoulder boom presets in ascending order. */
    val OVER_SHOULDER_BOOM_PRESETS_MM: List<Long> = listOf(
        OVER_SHOULDER_BOOM_SHORT_MM,
        OVER_SHOULDER_BOOM_MEDIUM_MM,
        OVER_SHOULDER_BOOM_LONG_MM,
    )

    /** Exact integer sine table for 0..90 degrees scaled by [TRIG_SCALE] (10,000). */
    val SIN_QUARTER_TABLE: List<Long> = listOf(
        0L, 175L, 349L, 523L, 698L, 872L, 1_045L, 1_219L, 1_392L, 1_564L,
        1_736L, 1_908L, 2_079L, 2_250L, 2_419L, 2_588L, 2_756L, 2_924L, 3_090L, 3_256L,
        3_420L, 3_584L, 3_746L, 3_907L, 4_067L, 4_226L, 4_384L, 4_540L, 4_695L, 4_848L,
        5_000L, 5_150L, 5_299L, 5_446L, 5_592L, 5_736L, 5_878L, 6_018L, 6_157L, 6_293L,
        6_428L, 6_561L, 6_691L, 6_820L, 6_947L, 7_071L, 7_193L, 7_314L, 7_431L, 7_547L,
        7_660L, 7_771L, 7_880L, 7_986L, 8_090L, 8_192L, 8_290L, 8_387L, 8_480L, 8_572L,
        8_660L, 8_746L, 8_829L, 8_910L, 8_988L, 9_063L, 9_135L, 9_205L, 9_272L, 9_336L,
        9_397L, 9_455L, 9_511L, 9_563L, 9_613L, 9_659L, 9_703L, 9_744L, 9_781L, 9_816L,
        9_848L, 9_877L, 9_903L, 9_925L, 9_945L, 9_962L, 9_976L, 9_986L, 9_994L, 9_998L,
        10_000L,
    )

    private fun exact(name: String, value: Long, unit: Map3DStationWalkUnit) =
        Map3DStationWalkConstant(name, value, unit, Map3DStationWalkProvenance.EXACT_MATH)

    private fun tuned(name: String, value: Long, unit: Map3DStationWalkUnit) =
        Map3DStationWalkConstant(name, value, unit, Map3DStationWalkProvenance.GAME_DEFAULT)

    /** Every integer constant with its unit and provenance. */
    val CONSTANTS: List<Map3DStationWalkConstant> = listOf(
        tuned("walkSpeedMmPerSec", WALK_SPEED_MM_PER_SEC, Map3DStationWalkUnit.MM_PER_SECOND),
        tuned("fastWalkSpeedMmPerSec", FAST_WALK_SPEED_MM_PER_SEC, Map3DStationWalkUnit.MM_PER_SECOND),
        tuned("stairsSpeedMmPerSec", STAIRS_SPEED_MM_PER_SEC, Map3DStationWalkUnit.MM_PER_SECOND),
        tuned("escalatorSpeedMmPerSec", ESCALATOR_SPEED_MM_PER_SEC, Map3DStationWalkUnit.MM_PER_SECOND),
        tuned("liftSpeedMmPerSec", LIFT_SPEED_MM_PER_SEC, Map3DStationWalkUnit.MM_PER_SECOND),
        tuned("stickDeadzonePermille", STICK_DEADZONE_PERMILLE, Map3DStationWalkUnit.PERMILLE),
        tuned("stickFastWalkThresholdPermille", STICK_FAST_WALK_THRESHOLD_PERMILLE, Map3DStationWalkUnit.PERMILLE),
        tuned("stickMaxMagnitudePermille", STICK_MAX_MAGNITUDE_PERMILLE, Map3DStationWalkUnit.PERMILLE),
        tuned("stickYawRateDecidegPerSec", STICK_YAW_RATE_DECIDEG_PER_SEC, Map3DStationWalkUnit.DECIDEG_PER_SECOND),
        tuned("stickPitchRateDecidegPerSec", STICK_PITCH_RATE_DECIDEG_PER_SEC, Map3DStationWalkUnit.DECIDEG_PER_SECOND),
        tuned("yellowLineSetbackMm", YELLOW_LINE_SETBACK_MM, Map3DStationWalkUnit.MM),
        tuned("wallPaddingMm", WALL_PADDING_MM, Map3DStationWalkUnit.MM),
        tuned("avatarRadiusMm", AVATAR_RADIUS_MM, Map3DStationWalkUnit.MM),
        tuned("minOutdoorWalkWidthMm", MIN_OUTDOOR_WALK_WIDTH_MM, Map3DStationWalkUnit.MM),
        tuned("tapArrivalToleranceMm", TAP_ARRIVAL_TOLERANCE_MM, Map3DStationWalkUnit.MM),
        tuned("connectorTriggerRadiusMm", CONNECTOR_TRIGGER_RADIUS_MM, Map3DStationWalkUnit.MM),
        tuned("overShoulderBoomShortMm", OVER_SHOULDER_BOOM_SHORT_MM, Map3DStationWalkUnit.MM),
        tuned("overShoulderBoomMediumMm", OVER_SHOULDER_BOOM_MEDIUM_MM, Map3DStationWalkUnit.MM),
        tuned("overShoulderBoomLongMm", OVER_SHOULDER_BOOM_LONG_MM, Map3DStationWalkUnit.MM),
        tuned("firstPersonEyeHeightMm", FIRST_PERSON_EYE_HEIGHT_MM, Map3DStationWalkUnit.MM),
        tuned("shoulderHeightMm", SHOULDER_HEIGHT_MM, Map3DStationWalkUnit.MM),
        tuned("shoulderLateralOffsetMm", SHOULDER_LATERAL_OFFSET_MM, Map3DStationWalkUnit.MM),
        tuned("pitchMinDecideg", PITCH_MIN_DECIDEG, Map3DStationWalkUnit.DECIDEG),
        tuned("pitchMaxDecideg", PITCH_MAX_DECIDEG, Map3DStationWalkUnit.DECIDEG),
        tuned("defaultOverShoulderPitchDecideg", DEFAULT_OVER_SHOULDER_PITCH_DECIDEG, Map3DStationWalkUnit.DECIDEG),
        tuned("defaultFirstPersonPitchDecideg", DEFAULT_FIRST_PERSON_PITCH_DECIDEG, Map3DStationWalkUnit.DECIDEG),
        tuned("cameraLensDecideg", CAMERA_LENS_DECIDEG, Map3DStationWalkUnit.DECIDEG),
        tuned("raySideOffsetMm", RAY_SIDE_OFFSET_MM, Map3DStationWalkUnit.MM),
        tuned("rayUpOffsetMm", RAY_UP_OFFSET_MM, Map3DStationWalkUnit.MM),
        tuned("rayDownOffsetMm", RAY_DOWN_OFFSET_MM, Map3DStationWalkUnit.MM),
        tuned("cameraWallMarginMm", CAMERA_WALL_MARGIN_MM, Map3DStationWalkUnit.MM),
        tuned("minCameraBoomMm", MIN_CAMERA_BOOM_MM, Map3DStationWalkUnit.MM),
        exact("boomPullInAlphaPermille", BOOM_PULL_IN_ALPHA_PERMILLE, Map3DStationWalkUnit.PERMILLE),
        tuned("boomReleaseGainPermille", BOOM_RELEASE_GAIN_PERMILLE, Map3DStationWalkUnit.PERMILLE),
        tuned("avatarFadeStartMm", AVATAR_FADE_START_MM, Map3DStationWalkUnit.MM),
        tuned("avatarFadeZeroMm", AVATAR_FADE_ZERO_MM, Map3DStationWalkUnit.MM),
        exact("minDtMs", MIN_DT_MS, Map3DStationWalkUnit.MS),
        tuned("maxDtMs", MAX_DT_MS, Map3DStationWalkUnit.MS),
        exact("forcedWalkGameSpeedMultiplier", FORCED_WALK_GAME_SPEED_MULTIPLIER, Map3DStationWalkUnit.MULTIPLIER),
        exact("permilleScale", PERMILLE_SCALE, Map3DStationWalkUnit.PERMILLE),
        exact("msPerSecond", MS_PER_SECOND, Map3DStationWalkUnit.MS),
        exact("fullCircleDecideg", FULL_CIRCLE_DECIDEG, Map3DStationWalkUnit.DECIDEG),
        exact("halfCircleDecideg", HALF_CIRCLE_DECIDEG, Map3DStationWalkUnit.DECIDEG),
        exact("trigScale", TRIG_SCALE, Map3DStationWalkUnit.SCALE),
        exact("routeLengthTolerancePermille", ROUTE_LENGTH_TOLERANCE_PERMILLE, Map3DStationWalkUnit.PERMILLE),
    )

    /** The constants still to be validated on a device. */
    val pendingConstants: List<Map3DStationWalkConstant>
        get() = CONSTANTS.filter { it.provenance == Map3DStationWalkProvenance.GAME_DEFAULT }

    // Built-in five-storey Minquan West station layout

    val MINQUAN_WEST_LAYOUT: Map3DStationWalkLayout = Map3DStationWalkLayout(
        stationID = "tw-minquan-west",
        zones = listOf(
            Map3DWalkableZone(
                id = "mw-gl",
                storeyCode = "GL",
                floorYMm = 0L,
                ceilingYMm = 3_800L,
                polygonMm = listOf(
                    Map3DWalkPointXZMm(-113_840L, -50_350L),
                    Map3DWalkPointXZMm(117_240L, -50_350L),
                    Map3DWalkPointXZMm(117_240L, 16_340L),
                    Map3DWalkPointXZMm(-113_840L, 16_340L),
                ),
                obstaclesMm = listOf(
                    Map3DWalkBoxXZMm("gl-shelter-west", -40_000L, -37_000L, -16_000L, -13_000L),
                    Map3DWalkBoxXZMm("gl-shelter-east", 40_000L, 43_000L, -16_000L, -13_000L),
                ),
                isPlatform = false,
                yellowLineSetbackMm = 0L,
            ),
            Map3DWalkableZone(
                id = "mw-1f",
                storeyCode = "1F",
                floorYMm = 900L,
                ceilingYMm = 10_060L,
                polygonMm = listOf(
                    Map3DWalkPointXZMm(-40_539L, 14_699L),
                    Map3DWalkPointXZMm(-7_210L, 101_522L),
                    Map3DWalkPointXZMm(20_797L, 90_771L),
                    Map3DWalkPointXZMm(-12_531L, 3_948L),
                ),
                obstaclesMm = listOf(
                    Map3DWalkBoxXZMm("1f-pillar-west", -22_000L, -20_000L, 52_000L, 54_000L),
                    Map3DWalkBoxXZMm("1f-pillar-east", 2_000L, 4_000L, 48_000L, 50_000L),
                ),
                isPlatform = false,
                yellowLineSetbackMm = 0L,
            ),
            Map3DWalkableZone(
                id = "mw-b1",
                storeyCode = "B1",
                floorYMm = -6_000L,
                ceilingYMm = -1_500L,
                polygonMm = listOf(
                    Map3DWalkPointXZMm(-32_440L, -6_619L),
                    Map3DWalkPointXZMm(5_188L, 91_407L),
                    Map3DWalkPointXZMm(14_151L, 87_966L),
                    Map3DWalkPointXZMm(-23_478L, -10_060L),
                ),
                obstaclesMm = listOf(
                    Map3DWalkBoxXZMm("b1-col-north", -18_917L, -17_517L, 24_711L, 26_111L),
                    Map3DWalkBoxXZMm("b1-col-south", -6_374L, -4_974L, 57_386L, 58_786L),
                ),
                isPlatform = true,
                yellowLineSetbackMm = YELLOW_LINE_SETBACK_MM,
            ),
            Map3DWalkableZone(
                id = "mw-b2",
                storeyCode = "B2",
                floorYMm = -12_000L,
                ceilingYMm = -8_000L,
                polygonMm = listOf(
                    Map3DWalkPointXZMm(-35_000L, -29_000L),
                    Map3DWalkPointXZMm(90_000L, -29_000L),
                    Map3DWalkPointXZMm(90_000L, 12_000L),
                    Map3DWalkPointXZMm(4_000L, 12_000L),
                    Map3DWalkPointXZMm(4_000L, 70_000L),
                    Map3DWalkPointXZMm(-35_000L, 70_000L),
                ),
                obstaclesMm = listOf(
                    Map3DWalkBoxXZMm("b2-col-east", 28_000L, 31_000L, -22_000L, -19_000L),
                    Map3DWalkBoxXZMm("b2-col-south", -8_000L, -5_000L, 44_000L, 47_000L),
                ),
                isPlatform = false,
                yellowLineSetbackMm = 0L,
            ),
            Map3DWalkableZone(
                id = "mw-b3",
                storeyCode = "B3",
                floorYMm = -18_300L,
                ceilingYMm = -14_200L,
                polygonMm = listOf(
                    Map3DWalkPointXZMm(-109_700L, -9_200L),
                    Map3DWalkPointXZMm(124_700L, -9_200L),
                    Map3DWalkPointXZMm(124_700L, 5_200L),
                    Map3DWalkPointXZMm(-109_700L, 5_200L),
                ),
                obstaclesMm = listOf(
                    Map3DWalkBoxXZMm("b3-col-west", -40_000L, -38_400L, -2_800L, -1_200L),
                    Map3DWalkBoxXZMm("b3-col-east", 45_000L, 46_600L, -2_800L, -1_200L),
                ),
                isPlatform = true,
                yellowLineSetbackMm = YELLOW_LINE_SETBACK_MM,
            ),
        ),
        connectors = listOf(
            Map3DVerticalConnector(
                id = "conn-b1-b2-stairs",
                kind = Map3DVerticalConnectorKind.STAIRS,
                fromStorey = "B1",
                fromXZMm = Map3DWalkPointXZMm(-8_897L, 41_320L),
                fromYMm = -6_000L,
                toStorey = "B2",
                toXZMm = Map3DWalkPointXZMm(-12_621L, 31_618L),
                toYMm = -12_000L,
            ),
            Map3DVerticalConnector(
                id = "conn-1f-b2-escalator",
                kind = Map3DVerticalConnectorKind.ESCALATOR,
                fromStorey = "1F",
                fromXZMm = Map3DWalkPointXZMm(-11_805L, 80_624L),
                fromYMm = 900L,
                toStorey = "B2",
                toXZMm = Map3DWalkPointXZMm(-19_812L, 59_764L),
                toYMm = -12_000L,
            ),
            Map3DVerticalConnector(
                id = "conn-b2-b3-stairs",
                kind = Map3DVerticalConnectorKind.STAIRS,
                fromStorey = "B2",
                fromXZMm = Map3DWalkPointXZMm(-1_456L, -2_000L),
                fromYMm = -12_000L,
                toStorey = "B3",
                toXZMm = Map3DWalkPointXZMm(9_456L, -2_000L),
                toYMm = -18_300L,
            ),
            Map3DVerticalConnector(
                id = "conn-gl-b2-lift",
                kind = Map3DVerticalConnectorKind.LIFT,
                fromStorey = "GL",
                fromXZMm = Map3DWalkPointXZMm(77_000L, -26_000L),
                fromYMm = 0L,
                toStorey = "B2",
                toXZMm = Map3DWalkPointXZMm(77_000L, -26_000L),
                toYMm = -12_000L,
            ),
            Map3DVerticalConnector(
                id = "conn-b2-b1-lift",
                kind = Map3DVerticalConnectorKind.LIFT,
                fromStorey = "B2",
                fromXZMm = Map3DWalkPointXZMm(-23_659L, 2_863L),
                fromYMm = -12_000L,
                toStorey = "B1",
                toXZMm = Map3DWalkPointXZMm(-23_659L, 2_863L),
                toYMm = -6_000L,
            ),
        ),
        cameraBlockers = listOf(
            Map3DWalkBox3DMm("wall-b2-north", -35_500L, 90_500L, -12_000L, -8_000L, -29_600L, -29_100L),
            Map3DWalkBox3DMm("wall-b2-east", 90_100L, 90_600L, -12_000L, -8_000L, -29_500L, 12_500L),
            Map3DWalkBox3DMm("col-b2-east", 28_000L, 31_000L, -12_000L, -8_000L, -22_000L, -19_000L),
            Map3DWalkBox3DMm("col-b2-south", -8_000L, -5_000L, -12_000L, -8_000L, 44_000L, 47_000L),
            Map3DWalkBox3DMm("col-b3-west", -40_000L, -38_400L, -18_300L, -14_200L, -2_800L, -1_200L),
            Map3DWalkBox3DMm("col-b3-east", 45_000L, 46_600L, -18_300L, -14_200L, -2_800L, -1_200L),
        ),
        guidedRoutes = listOf(
            Map3DWalkGuidedRoute(
                id = "red-to-orange",
                exitNumber = null,
                titleEn = "Red Line Platform to Orange Line Platform",
                titleZhHant = "紅線月台轉乘橘線月台",
                titleJa = "レッドラインホームからオレンジラインホームへ乗り換え",
                waypoints = listOf(
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.PLATFORM, "B1", 6_300L, -6_000L, 71_699L, "platform-red"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.PLATFORM, "B1", -3_018L, -6_000L, 47_426L, "platform-red"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.PLATFORM, "B1", -8_249L, -6_000L, 43_007L, "platform-red"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.STAIRS, "B1", -8_897L, -6_000L, 41_320L, "stairs-b1-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.STAIRS, "B2", -12_621L, -12_000L, 31_618L, "stairs-b1-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "B2", -12_149L, -12_000L, 23_082L, "concourse-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "B2", -9_000L, -12_000L, -2_000L, "concourse-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.STAIRS, "B2", -1_456L, -12_000L, -2_000L, "stairs-b2-b3"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.STAIRS, "B3", 9_456L, -18_300L, -2_000L, "stairs-b2-b3"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.PLATFORM, "B3", 14_000L, -18_300L, -2_000L, "platform-orange"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.PLATFORM, "B3", 22_000L, -18_300L, -7_200L, "platform-orange"),
                ),
            ),
            Map3DWalkGuidedRoute(
                id = "exit1-to-orange",
                exitNumber = 1L,
                titleEn = "Exit 1 to Orange Line Platform",
                titleZhHant = "1 號出口往橘線月台",
                titleJa = "1番出口からオレンジラインホームへ",
                waypoints = listOf(
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.EXIT, "1F", -20_075L, 0L, 12_199L, "exit-1"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "1F", -19_434L, 900L, 19_451L, "concourse-1f"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.GATE, "1F", -13_417L, 900L, 40_707L, "gate-1f"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "1F", -9_050L, 900L, 60_453L, "concourse-1f"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "1F", -5_259L, 900L, 81_492L, "concourse-1f"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "1F", -10_673L, 900L, 83_570L, "concourse-1f"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.ESCALATOR, "1F", -11_805L, 900L, 80_624L, "escalator-1f-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.ESCALATOR, "B2", -19_812L, -12_000L, 59_764L, "escalator-1f-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "B2", -19_886L, -12_000L, 51_759L, "concourse-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "B2", -21_000L, -12_000L, 4_000L, "concourse-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "B2", -9_000L, -12_000L, -2_000L, "concourse-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.STAIRS, "B2", -1_456L, -12_000L, -2_000L, "stairs-b2-b3"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.STAIRS, "B3", 9_456L, -18_300L, -2_000L, "stairs-b2-b3"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.PLATFORM, "B3", 14_000L, -18_300L, -2_000L, "platform-orange"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.PLATFORM, "B3", 20_000L, -18_300L, 3_200L, "platform-orange"),
                ),
            ),
            Map3DWalkGuidedRoute(
                id = "exit10-to-red",
                exitNumber = 10L,
                titleEn = "Exit 10 to Red Line Platform (Step-Free)",
                titleZhHant = "10 號出口無障礙動線往紅線月台",
                titleJa = "10番出口バリアフリー経路（レッドラインホーム行き）",
                waypoints = listOf(
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.EXIT, "GL", 77_000L, 0L, -30_000L, "exit-10"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.LIFT, "GL", 77_000L, 0L, -26_000L, "lift-gl-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.LIFT, "B2", 77_000L, -12_000L, -26_000L, "lift-gl-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "B2", 72_000L, -12_000L, -20_000L, "concourse-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.GATE, "B2", 66_000L, -12_000L, -10_000L, "gate-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "B2", 56_000L, -12_000L, -9_500L, "concourse-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "B2", 14_000L, -12_000L, -6_000L, "concourse-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.CONCOURSE, "B2", -18_000L, -12_000L, -5_000L, "concourse-b2"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.LIFT, "B2", -23_659L, -12_000L, 2_863L, "lift-b2-b1"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.LIFT, "B1", -23_659L, -6_000L, 2_863L, "lift-b2-b1"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.PLATFORM, "B1", -22_225L, -6_000L, 6_598L, "platform-red"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.PLATFORM, "B1", -15_826L, -6_000L, 13_782L, "platform-red"),
                    Map3DWalkRouteWaypoint(Map3DWalkRouteWaypointKind.PLATFORM, "B1", -10_809L, -6_000L, 26_852L, "platform-red"),
                ),
            ),
        ),
    )

    val OUTDOOR_ISLAND_120X9_SPEC = Map3DOutdoorPlatformSpec(
        zoneID = "outdoor-island-120x9",
        centerXMm = 0L,
        centerZMm = 0L,
        floorYMm = 1_150L,
        clearanceHeightMm = 20_000L,
        lengthMm = 120_000L,
        widthMm = 9_000L,
        headingDecideg = 0L,
        isIslandPlatform = true,
    )

    val OUTDOOR_ELEVATED_120X9_SPEC = Map3DOutdoorPlatformSpec(
        zoneID = "outdoor-elevated-120x9",
        centerXMm = 0L,
        centerZMm = 0L,
        floorYMm = 12_000L,
        clearanceHeightMm = 20_000L,
        lengthMm = 120_000L,
        widthMm = 9_000L,
        headingDecideg = 0L,
        isIslandPlatform = true,
    )

    // 16 cross-platform worked cases & FNV-1a 64-bit digest pin

    const val STANDARD_CASES_DIGEST_FNV1A64: ULong = 0xf10f_d67f_e11a_6304uL

    val CASES: List<Map3DStationWalkCase> = listOf(
        Map3DStationWalkCase(
            id = "W01",
            summary = "Outdoor island platform 120x9m clamps track-edge tap behind 800mm yellow line",
            input = Map3DStationWalkCaseInput.OutdoorPlatform(
                spec = OUTDOOR_ISLAND_120X9_SPEC,
                tapXZMm = Map3DWalkPointXZMm(4_300L, 10_000L),
            ),
            expectedLine = "W01 outdoor id=outdoor-island-120x9 valid=true setback=800 verts=-3700,-59700;3700,-59700;3700,59700;-3700,59700 tap=3700,10000 clamped=true",
        ),
        Map3DStationWalkCase(
            id = "W02",
            summary = "Rotated outdoor side platform 80x4.5m deducts 800mm track and 300mm wall setbacks",
            input = Map3DStationWalkCaseInput.OutdoorPlatform(
                spec = Map3DOutdoorPlatformSpec(
                    zoneID = "outdoor-side-80x45",
                    centerXMm = 10_000L,
                    centerZMm = -5_000L,
                    floorYMm = 1_150L,
                    clearanceHeightMm = 18_000L,
                    lengthMm = 80_000L,
                    widthMm = 4_500L,
                    headingDecideg = 350L,
                    isIslandPlatform = false,
                ),
                tapXZMm = Map3DWalkPointXZMm(16_000L, -5_000L),
            ),
            expectedLine = "W02 outdoor id=outdoor-side-80x45 valid=true setback=800 verts=31174,-38640;33959,-36690;-11584,28353;-14369,26403 tap=13161,-6987 clamped=true",
        ),
        Map3DStationWalkCase(
            id = "W03",
            summary = "Too-narrow outdoor island platform (2.1m) refused to protect 800mm yellow lines",
            input = Map3DStationWalkCaseInput.OutdoorPlatform(
                spec = Map3DOutdoorPlatformSpec(
                    zoneID = "outdoor-narrow-reject",
                    centerXMm = 0L,
                    centerZMm = 0L,
                    floorYMm = 1_150L,
                    clearanceHeightMm = 18_000L,
                    lengthMm = 80_000L,
                    widthMm = 2_100L,
                    headingDecideg = 0L,
                    isIslandPlatform = true,
                ),
                tapXZMm = Map3DWalkPointXZMm(0L, 0L),
            ),
            expectedLine = "W03 outdoor id=outdoor-narrow-reject valid=false",
        ),
        Map3DStationWalkCase(
            id = "W04",
            summary = "Tap-to-move normal walk on B1 Red Line platform clamps behind 800mm yellow line",
            input = Map3DStationWalkCaseInput.WalkStep(
                station = Map3DStationWalkCaseStation.MINQUAN_WEST,
                initialState = Map3DStationWalkState(
                    storeyCode = "B1",
                    xMm = -8_249L,
                    yMm = -6_000L,
                    zMm = 43_007L,
                    headingDecideg = 900L,
                    pitchDecideg = DEFAULT_OVER_SHOULDER_PITCH_DECIDEG,
                    cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
                    shoulderSide = Map3DStationWalkShoulderSide.RIGHT,
                    boomPresetIndex = 1L,
                    currentBoomMm = OVER_SHOULDER_BOOM_MEDIUM_MM,
                    avatarOpacityPermille = PERMILLE_SCALE,
                    savedGameSpeedBeforeEntry = 3L,
                    activeInputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    tapDestination = null,
                    activeRouteID = null,
                    activeRouteWaypointIndex = 0L,
                    isFastWalking = false,
                    reduceMotion = false,
                ),
                command = Map3DStationWalkCommand(
                    dtMs = 100L,
                    inputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    tapTargetXZMm = Map3DWalkPointXZMm(12_000L, 43_007L),
                    tapFastWalk = false,
                ),
            ),
            expectedLine = "W04 step storey=B1 pos=-8119,-6000,43099 hdg=990 pitch=140 moved=159 clamped=true blocked=false conn=- reached=false fast=false hit=- boom=4100 pullIn=false eye=-12107,-3559,42853 opacity=1000 ground=-",
        ),
        Map3DStationWalkCase(
            id = "W05",
            summary = "Tap-to-move fast walk on concave B2 concourse slides cleanly around structural pillar",
            input = Map3DStationWalkCaseInput.WalkStep(
                station = Map3DStationWalkCaseStation.MINQUAN_WEST,
                initialState = Map3DStationWalkState(
                    storeyCode = "B2",
                    xMm = 27_900L,
                    yMm = -12_000L,
                    zMm = -20_500L,
                    headingDecideg = 900L,
                    pitchDecideg = DEFAULT_OVER_SHOULDER_PITCH_DECIDEG,
                    cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
                    shoulderSide = Map3DStationWalkShoulderSide.RIGHT,
                    boomPresetIndex = 0L,
                    currentBoomMm = OVER_SHOULDER_BOOM_SHORT_MM,
                    avatarOpacityPermille = PERMILLE_SCALE,
                    savedGameSpeedBeforeEntry = 2L,
                    activeInputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    tapDestination = null,
                    activeRouteID = null,
                    activeRouteWaypointIndex = 0L,
                    isFastWalking = true,
                    reduceMotion = false,
                ),
                command = Map3DStationWalkCommand(
                    dtMs = 100L,
                    inputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    tapTargetXZMm = Map3DWalkPointXZMm(29_500L, -20_500L),
                    tapFastWalk = true,
                ),
            ),
            expectedLine = "W05 step storey=B2 pos=27999,-12000,-20500 hdg=900 pitch=140 moved=99 clamped=false blocked=true conn=- reached=true fast=true hit=- boom=2700 pullIn=false eye=25380,-9897,-20120 opacity=1000 ground=-",
        ),
        Map3DStationWalkCase(
            id = "W06",
            summary = "Reduce Motion tap-to-move on 1F hall jumps directly without sliding",
            input = Map3DStationWalkCaseInput.WalkStep(
                station = Map3DStationWalkCaseStation.MINQUAN_WEST,
                initialState = Map3DStationWalkState(
                    storeyCode = "1F",
                    xMm = -19_434L,
                    yMm = 900L,
                    zMm = 19_451L,
                    headingDecideg = 0L,
                    pitchDecideg = DEFAULT_OVER_SHOULDER_PITCH_DECIDEG,
                    cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
                    shoulderSide = Map3DStationWalkShoulderSide.RIGHT,
                    boomPresetIndex = 1L,
                    currentBoomMm = OVER_SHOULDER_BOOM_MEDIUM_MM,
                    avatarOpacityPermille = PERMILLE_SCALE,
                    savedGameSpeedBeforeEntry = 1L,
                    activeInputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    tapDestination = null,
                    activeRouteID = null,
                    activeRouteWaypointIndex = 0L,
                    isFastWalking = false,
                    reduceMotion = true,
                ),
                command = Map3DStationWalkCommand(
                    dtMs = 16L,
                    inputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    tapTargetXZMm = Map3DWalkPointXZMm(-13_417L, 40_707L),
                    reduceMotion = true,
                ),
            ),
            expectedLine = "W06 step storey=1F pos=-13417,900,40707 hdg=1642 pitch=140 moved=22091 clamped=false blocked=false conn=- reached=true fast=false hit=- boom=4100 pullIn=false eye=-14864,3341,36983 opacity=1000 ground=-",
        ),
        Map3DStationWalkCase(
            id = "W07",
            summary = "Dual-stick inside 120 permille deadzone produces zero movement",
            input = Map3DStationWalkCaseInput.WalkStep(
                station = Map3DStationWalkCaseStation.MINQUAN_WEST,
                initialState = Map3DStationWalkState(
                    storeyCode = "B3",
                    xMm = 14_000L,
                    yMm = -18_300L,
                    zMm = -2_000L,
                    headingDecideg = 900L,
                    pitchDecideg = DEFAULT_OVER_SHOULDER_PITCH_DECIDEG,
                    cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
                    shoulderSide = Map3DStationWalkShoulderSide.RIGHT,
                    boomPresetIndex = 1L,
                    currentBoomMm = OVER_SHOULDER_BOOM_MEDIUM_MM,
                    avatarOpacityPermille = PERMILLE_SCALE,
                    savedGameSpeedBeforeEntry = 1L,
                    activeInputMode = Map3DStationWalkInputMode.DUAL_STICK,
                    tapDestination = null,
                    activeRouteID = null,
                    activeRouteWaypointIndex = 0L,
                    isFastWalking = false,
                    reduceMotion = false,
                ),
                command = Map3DStationWalkCommand(
                    dtMs = 33L,
                    inputMode = Map3DStationWalkInputMode.DUAL_STICK,
                    moveStickXPermille = 80L,
                    moveStickYPermille = 70L,
                ),
            ),
            expectedLine = "W07 step storey=B3 pos=14000,-18300,-2000 hdg=900 pitch=140 moved=0 clamped=false blocked=false conn=- reached=false fast=false hit=- boom=4100 pullIn=false eye=10022,-15859,-1620 opacity=1000 ground=-",
        ),
        Map3DStationWalkCase(
            id = "W08",
            summary = "Dual-stick sprint past 1350 permille with yaw rate clamped at 90 deg/s",
            input = Map3DStationWalkCaseInput.WalkStep(
                station = Map3DStationWalkCaseStation.MINQUAN_WEST,
                initialState = Map3DStationWalkState(
                    storeyCode = "B3",
                    xMm = 14_000L,
                    yMm = -18_300L,
                    zMm = -2_000L,
                    headingDecideg = 900L,
                    pitchDecideg = DEFAULT_OVER_SHOULDER_PITCH_DECIDEG,
                    cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
                    shoulderSide = Map3DStationWalkShoulderSide.RIGHT,
                    boomPresetIndex = 2L,
                    currentBoomMm = OVER_SHOULDER_BOOM_LONG_MM,
                    avatarOpacityPermille = PERMILLE_SCALE,
                    savedGameSpeedBeforeEntry = 1L,
                    activeInputMode = Map3DStationWalkInputMode.DUAL_STICK,
                    tapDestination = null,
                    activeRouteID = null,
                    activeRouteWaypointIndex = 0L,
                    isFastWalking = false,
                    reduceMotion = false,
                ),
                command = Map3DStationWalkCommand(
                    dtMs = 100L,
                    inputMode = Map3DStationWalkInputMode.DUAL_STICK,
                    moveStickXPermille = 0L,
                    moveStickYPermille = 1_400L,
                    lookYawDeltaDecideg = 250L,
                    lookPitchDeltaDecideg = 100L,
                ),
            ),
            expectedLine = "W08 step storey=B3 pos=14296,-18300,-1954 hdg=990 pitch=200 moved=299 clamped=false blocked=false conn=- reached=false fast=true hit=- boom=6000 pullIn=false eye=8669,-14798,-2460 opacity=1000 ground=-",
        ),
        Map3DStationWalkCase(
            id = "W09",
            summary = "Stairs transition B1 to B2 via conn-b1-b2-stairs",
            input = Map3DStationWalkCaseInput.WalkStep(
                station = Map3DStationWalkCaseStation.MINQUAN_WEST,
                initialState = Map3DStationWalkState(
                    storeyCode = "B1",
                    xMm = -8_897L,
                    yMm = -6_000L,
                    zMm = 41_320L,
                    headingDecideg = 2_000L,
                    pitchDecideg = DEFAULT_OVER_SHOULDER_PITCH_DECIDEG,
                    cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
                    shoulderSide = Map3DStationWalkShoulderSide.RIGHT,
                    boomPresetIndex = 1L,
                    currentBoomMm = OVER_SHOULDER_BOOM_MEDIUM_MM,
                    avatarOpacityPermille = PERMILLE_SCALE,
                    savedGameSpeedBeforeEntry = 1L,
                    activeInputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    tapDestination = null,
                    activeRouteID = null,
                    activeRouteWaypointIndex = 0L,
                    isFastWalking = false,
                    reduceMotion = false,
                ),
                command = Map3DStationWalkCommand(
                    dtMs = 16L,
                    inputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    requestedConnectorID = "conn-b1-b2-stairs",
                ),
            ),
            expectedLine = "W09 step storey=B2 pos=-12621,-12000,31618 hdg=2000 pitch=140 moved=16392 clamped=false blocked=false conn=conn-b1-b2-stairs reached=false fast=false hit=- boom=4100 pullIn=false eye=-11618,-9559,27752 opacity=1000 ground=-",
        ),
        Map3DStationWalkCase(
            id = "W10",
            summary = "Step-free lift transition GL to B2 via conn-gl-b2-lift",
            input = Map3DStationWalkCaseInput.WalkStep(
                station = Map3DStationWalkCaseStation.MINQUAN_WEST,
                initialState = Map3DStationWalkState(
                    storeyCode = "GL",
                    xMm = 77_000L,
                    yMm = 0L,
                    zMm = -26_000L,
                    headingDecideg = 1_800L,
                    pitchDecideg = DEFAULT_OVER_SHOULDER_PITCH_DECIDEG,
                    cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
                    shoulderSide = Map3DStationWalkShoulderSide.LEFT,
                    boomPresetIndex = 0L,
                    currentBoomMm = OVER_SHOULDER_BOOM_SHORT_MM,
                    avatarOpacityPermille = PERMILLE_SCALE,
                    savedGameSpeedBeforeEntry = 1L,
                    activeInputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    tapDestination = null,
                    activeRouteID = null,
                    activeRouteWaypointIndex = 0L,
                    isFastWalking = false,
                    reduceMotion = false,
                ),
                command = Map3DStationWalkCommand(
                    dtMs = 16L,
                    inputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    requestedConnectorID = "conn-gl-b2-lift",
                ),
            ),
            expectedLine = "W10 step storey=B2 pos=77000,-12000,-26000 hdg=1800 pitch=140 moved=12000 clamped=false blocked=false conn=conn-gl-b2-lift reached=false fast=false hit=- boom=2700 pullIn=false eye=77380,-9897,-28619 opacity=1000 ground=-",
        ),
        Map3DStationWalkCase(
            id = "W11",
            summary = "Guided route continuous walk step along red-to-orange on B1",
            input = Map3DStationWalkCaseInput.WalkStep(
                station = Map3DStationWalkCaseStation.MINQUAN_WEST,
                initialState = Map3DStationWalkState(
                    storeyCode = "B1",
                    xMm = 6_300L,
                    yMm = -6_000L,
                    zMm = 71_699L,
                    headingDecideg = 0L,
                    pitchDecideg = DEFAULT_OVER_SHOULDER_PITCH_DECIDEG,
                    cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
                    shoulderSide = Map3DStationWalkShoulderSide.RIGHT,
                    boomPresetIndex = 1L,
                    currentBoomMm = OVER_SHOULDER_BOOM_MEDIUM_MM,
                    avatarOpacityPermille = PERMILLE_SCALE,
                    savedGameSpeedBeforeEntry = 1L,
                    activeInputMode = Map3DStationWalkInputMode.GUIDED_ROUTE,
                    tapDestination = null,
                    activeRouteID = "red-to-orange",
                    activeRouteWaypointIndex = 0L,
                    isFastWalking = false,
                    reduceMotion = false,
                ),
                command = Map3DStationWalkCommand(
                    dtMs = 100L,
                    inputMode = Map3DStationWalkInputMode.GUIDED_ROUTE,
                    guidedRouteID = "red-to-orange",
                ),
            ),
            expectedLine = "W11 step storey=B1 pos=6243,-6000,71550 hdg=3510 pitch=140 moved=159 clamped=false blocked=false conn=- reached=false fast=false hit=- boom=4100 pullIn=false eye=7239,-3559,75420 opacity=1000 ground=-",
        ),
        Map3DStationWalkCase(
            id = "W12",
            summary = "Guided route Reduce Motion key-stop jump along step-free exit10-to-red",
            input = Map3DStationWalkCaseInput.WalkStep(
                station = Map3DStationWalkCaseStation.MINQUAN_WEST,
                initialState = Map3DStationWalkState(
                    storeyCode = "GL",
                    xMm = 77_000L,
                    yMm = 0L,
                    zMm = -30_000L,
                    headingDecideg = 1_800L,
                    pitchDecideg = DEFAULT_OVER_SHOULDER_PITCH_DECIDEG,
                    cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
                    shoulderSide = Map3DStationWalkShoulderSide.RIGHT,
                    boomPresetIndex = 1L,
                    currentBoomMm = OVER_SHOULDER_BOOM_MEDIUM_MM,
                    avatarOpacityPermille = PERMILLE_SCALE,
                    savedGameSpeedBeforeEntry = 1L,
                    activeInputMode = Map3DStationWalkInputMode.GUIDED_ROUTE,
                    tapDestination = null,
                    activeRouteID = "exit10-to-red",
                    activeRouteWaypointIndex = 1L,
                    isFastWalking = false,
                    reduceMotion = true,
                ),
                command = Map3DStationWalkCommand(
                    dtMs = 16L,
                    inputMode = Map3DStationWalkInputMode.GUIDED_ROUTE,
                    guidedRouteID = "exit10-to-red",
                    advanceKeyStop = true,
                    reduceMotion = true,
                ),
            ),
            expectedLine = "W12 step storey=B2 pos=77000,-12000,-26000 hdg=2198 pitch=140 moved=16000 clamped=false blocked=false conn=lift-gl-b2 reached=false fast=false hit=3620 boom=3370 pullIn=true eye=78801,-9735,-28754 opacity=1000 ground=-",
        ),
        Map3DStationWalkCase(
            id = "W13",
            summary = "5-ray camera immediate pull-in near B2 north wall with near-camera avatar fade",
            input = Map3DStationWalkCaseInput.WalkStep(
                station = Map3DStationWalkCaseStation.MINQUAN_WEST,
                initialState = Map3DStationWalkState(
                    storeyCode = "B2",
                    xMm = 0L,
                    yMm = -12_000L,
                    zMm = -28_050L,
                    headingDecideg = 1_800L,
                    pitchDecideg = 0L,
                    cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
                    shoulderSide = Map3DStationWalkShoulderSide.RIGHT,
                    boomPresetIndex = 1L,
                    currentBoomMm = OVER_SHOULDER_BOOM_MEDIUM_MM,
                    avatarOpacityPermille = PERMILLE_SCALE,
                    savedGameSpeedBeforeEntry = 1L,
                    activeInputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    tapDestination = null,
                    activeRouteID = null,
                    activeRouteWaypointIndex = 0L,
                    isFastWalking = false,
                    reduceMotion = false,
                ),
                command = Map3DStationWalkCommand(
                    dtMs = 16L,
                    inputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                ),
            ),
            expectedLine = "W13 step storey=B2 pos=0,-12000,-28050 hdg=1800 pitch=0 moved=0 clamped=false blocked=false conn=- reached=false fast=false hit=1050 boom=800 pullIn=true eye=-380,-10550,-28850 opacity=714 ground=-",
        ),
        Map3DStationWalkCase(
            id = "W14",
            summary = "Asymmetric boom damping: instant 1000 permille pull-in to 600mm floor then smooth 2500 permille release",
            input = Map3DStationWalkCaseInput.CameraPullbackAndRelease(
                initialBoomMm = OVER_SHOULDER_BOOM_LONG_MM,
                blocker = Map3DWalkBox3DMm("test-tight-wall", -3_000L, 3_000L, 0L, 4_000L, 700L, 1_200L),
                releaseDtMs = 33L,
            ),
            expectedLine = "W14 pullback hit=700 target=600 pullBoom=600 pullIn=true pullOpacity=142 releaseBoom=1042 releasePullIn=false releaseOpacity=1000",
        ),
        Map3DStationWalkCase(
            id = "W15",
            summary = "First-person 1600mm eye height on outdoor platform with overhead footbridge ground guard",
            input = Map3DStationWalkCaseInput.WalkStep(
                station = Map3DStationWalkCaseStation.OUTDOOR_ELEVATED_120X9,
                initialState = Map3DStationWalkState(
                    storeyCode = "PLAT",
                    xMm = 0L,
                    yMm = 12_000L,
                    zMm = 0L,
                    headingDecideg = 0L,
                    pitchDecideg = DEFAULT_FIRST_PERSON_PITCH_DECIDEG,
                    cameraMode = Map3DStationWalkCameraMode.FIRST_PERSON_1600_MM,
                    shoulderSide = Map3DStationWalkShoulderSide.RIGHT,
                    boomPresetIndex = 0L,
                    currentBoomMm = 0L,
                    avatarOpacityPermille = 0L,
                    savedGameSpeedBeforeEntry = 4L,
                    activeInputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    tapDestination = null,
                    activeRouteID = null,
                    activeRouteWaypointIndex = 0L,
                    isFastWalking = false,
                    reduceMotion = false,
                ),
                command = Map3DStationWalkCommand(
                    dtMs = 16L,
                    inputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                    outdoorGroundHeightMm = 0L,
                    outdoorOverheadDeckBottomMm = 15_000L,
                    outdoorOverheadDeckTopMm = 17_000L,
                ),
            ),
            expectedLine = "W15 step storey=PLAT pos=0,12000,0 hdg=0 pitch=40 moved=0 clamped=false blocked=false conn=- reached=false fast=false hit=- boom=0 pullIn=false eye=0,13200,0 opacity=0 ground=clampedBelowDeck",
        ),
        Map3DStationWalkCase(
            id = "W16",
            summary = "Session speed lock restore, trilingual accessibility prompt, and Minquan West 3-route lengths",
            input = Map3DStationWalkCaseInput.SessionLifecycleAndRoutes(
                priorGameSpeed = 5L,
                language = Map3DStationWalkLanguage.ZH_HANT,
            ),
            expectedLine = "W16 session forced=1 saved=5 restored=5 routes=red-to-orange:111414/12300/false,exit1-to-orange:202400/20100/false,exit10-to-red:144949/18000/true prompt=已於 B1 層月台黃線內側安全停步。",
        ),
    )

    /** Self-check of the registry's internal consistency; empty when valid. */
    fun problems(
        constants: List<Map3DStationWalkConstant> = CONSTANTS,
        layout: Map3DStationWalkLayout = MINQUAN_WEST_LAYOUT,
        cases: List<Map3DStationWalkCase> = CASES,
    ): List<String> {
        val found = mutableListOf<String>()
        if (YELLOW_LINE_SETBACK_MM != Map3DStationCrowdFlowRegistry.YELLOW_LINE_SETBACK_MM.toLong()) {
            found += "yellowLineSetbackMm disagrees with Map3DStationCrowdFlowRegistry"
        }
        if (BOOM_RELEASE_GAIN_PERMILLE != Map3DCameraFollowClippingRegistry.GLIDE_DAMPING_GAIN_PERMILLE) {
            found += "boomReleaseGainPermille disagrees with Map3DCameraFollowClippingRegistry"
        }
        if (STICK_YAW_RATE_DECIDEG_PER_SEC != Map3DCameraFollowClippingRegistry.MAX_YAW_RATE_DECIDEG_PER_SEC) {
            found += "stickYawRateDecidegPerSec disagrees with Map3DCameraFollowClippingRegistry"
        }
        if (!(WALK_SPEED_MM_PER_SEC > 0L && WALK_SPEED_MM_PER_SEC < FAST_WALK_SPEED_MM_PER_SEC)) {
            found += "walk speeds out of order"
        }
        if (!(STICK_DEADZONE_PERMILLE > 0L && STICK_DEADZONE_PERMILLE < PERMILLE_SCALE &&
                PERMILLE_SCALE < STICK_FAST_WALK_THRESHOLD_PERMILLE &&
                STICK_FAST_WALK_THRESHOLD_PERMILLE <= STICK_MAX_MAGNITUDE_PERMILLE)
        ) {
            found += "dual-stick thresholds out of order"
        }
        if (OVER_SHOULDER_BOOM_PRESETS_MM != listOf(OVER_SHOULDER_BOOM_SHORT_MM, OVER_SHOULDER_BOOM_MEDIUM_MM, OVER_SHOULDER_BOOM_LONG_MM)) {
            found += "overShoulderBoomPresetsMm mismatch"
        }
        if (!(MIN_CAMERA_BOOM_MM < AVATAR_FADE_START_MM && AVATAR_FADE_ZERO_MM < MIN_CAMERA_BOOM_MM && AVATAR_FADE_START_MM < OVER_SHOULDER_BOOM_SHORT_MM)) {
            found += "boom and avatar fade bounds out of order"
        }
        if (!(OVER_SHOULDER_BOOM_SHORT_MM < OVER_SHOULDER_BOOM_MEDIUM_MM && OVER_SHOULDER_BOOM_MEDIUM_MM < OVER_SHOULDER_BOOM_LONG_MM)) {
            found += "boom presets not strictly increasing"
        }
        if (!(PITCH_MIN_DECIDEG < 0L && 0L < PITCH_MAX_DECIDEG && DEFAULT_OVER_SHOULDER_PITCH_DECIDEG <= PITCH_MAX_DECIDEG)) {
            found += "pitch bounds invalid"
        }
        if (!(MIN_DT_MS == 1L && MIN_DT_MS < MAX_DT_MS)) {
            found += "dt bounds invalid"
        }
        if (HALF_CIRCLE_DECIDEG * 2L != FULL_CIRCLE_DECIDEG) {
            found += "circle decideg constants disagree"
        }
        if (SIN_QUARTER_TABLE.size != 91 || SIN_QUARTER_TABLE.first() != 0L || SIN_QUARTER_TABLE.last() != TRIG_SCALE) {
            found += "sinQuarterTable invalid"
        }
        for (i in 1 until SIN_QUARTER_TABLE.size) {
            if (SIN_QUARTER_TABLE[i] < SIN_QUARTER_TABLE[i - 1]) {
                found += "sinQuarterTable not monotonic at $i"
            }
        }
        val names = mutableSetOf<String>()
        for (constant in constants) {
            if (!names.add(constant.name)) found += "duplicate constant ${constant.name}"
        }
        if (layout.zones.size != 5) found += "minquanWestLayout does not have 5 storeys"
        if (layout.zones.map { it.storeyCode } != listOf("GL", "1F", "B1", "B2", "B3")) {
            found += "minquanWestLayout storey codes mismatch"
        }
        if (layout.guidedRoutes.size != 3) found += "minquanWestLayout does not have 3 guided routes"
        for (zone in layout.zones) {
            if (zone.polygonMm.size < 3) found += "zone ${zone.id} has fewer than 3 vertices"
            if (zone.ceilingYMm <= zone.floorYMm) found += "zone ${zone.id} ceiling not above floor"
            if (zone.isPlatform && zone.yellowLineSetbackMm < YELLOW_LINE_SETBACK_MM) {
                found += "platform ${zone.id} yellow line setback below $YELLOW_LINE_SETBACK_MM"
            }
        }
        if (cases.size != 16) found += "${cases.size} cases, not 16"
        if (STANDARD_CASES_DIGEST_FNV1A64 == 0uL) found += "standardCasesDigestFNV1a64 is unset"
        val caseIDs = mutableSetOf<String>()
        for ((index, item) in cases.withIndex()) {
            val expectedID = if (index + 1 < 10) "W0${index + 1}" else "W${index + 1}"
            if (item.id != expectedID) found += "case ${index + 1} is ${item.id}, not $expectedID"
            if (!item.expectedLine.startsWith(item.id + " ")) found += "${item.id} line does not start with its id"
            if (!caseIDs.add(item.id)) found += "duplicate case ${item.id}"
        }
        return found
    }
}
