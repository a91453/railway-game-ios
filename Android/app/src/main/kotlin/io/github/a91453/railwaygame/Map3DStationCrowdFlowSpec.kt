package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DStationCrowdValueStatus.EXACT_MATH
import io.github.a91453.railwaygame.Map3DStationCrowdValueStatus.GAME_DEFAULT

/*
 * Decision 2048: the Android copy of iOS's decision 1518
 * (Sources/GamePresentation/Map3DStationCrowdFlowSpec.swift), the station crowd
 * flow contract of the 3D map, value by value the same: how full a platform
 * looks (five density levels), how many figures stand in for the simulated
 * passengers, how they split over the train's doors behind the yellow line, and
 * how many figures the whole scene may draw on each device tier.
 *
 * Integers throughout: people, millimetres (`Mm`), square metres (`Sqm`), metres
 * (`M`) and per mille (`Permille`). Nothing reads it yet, on iOS or here.
 * Map3DStationCrowdFlowEngineTest reads the Swift file and holds every table and
 * constant to it, so change the two together.
 */

/** How full a platform's waiting area is, from the people per 100 m². */
internal enum class Map3DStationCrowdDensityLevel(val rawValue: String) {
    SPARSE("sparse"),
    COMFORTABLE("comfortable"),
    BUSY("busy"),
    CROWDED("crowded"),
    CRUSH_WARNING("crushWarning"),
}

/** One file of people per door, or two side by side. */
internal enum class Map3DStationCrowdQueueFile(val rawValue: String) {
    NARROW_PLATFORM_SINGLE_FILE("narrowPlatformSingleFile"),
    DOUBLE_FILE("doubleFile"),
}

/** The four device tiers, by memory. */
internal enum class Map3DStationCrowdDeviceTier(val rawValue: String) {
    GB4("gb4"),
    GB6("gb6"),
    GB8("gb8"),
    GB12_PLUS("gb12Plus"),
}

/** How a station's figures are drawn at the camera's distance. */
internal enum class Map3DStationCrowdLOD(val rawValue: String) {
    ANIMATED_FULL("animatedFull"),
    STATIC_BILLBOARD_OR_LOW_POLY("staticBillboardOrLowPoly"),
    CULLED("culled"),
}

/** Where a number in the contract comes from. */
internal enum class Map3DStationCrowdValueStatus(val rawValue: String) {
    /** A formula, exact by construction. */
    EXACT_MATH("exactMath"),

    /** A value the game chose that still waits for an on-device look. */
    GAME_DEFAULT("gameDefault"),
}

internal enum class Map3DStationCrowdRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    JAPAN("japan"),
    HONG_KONG("hongKong"),
    FINLAND("finland"),
}

/** A level begins at [fromPer100Sqm] people per 100 m² and runs to the next level's start. */
internal data class Map3DStationCrowdDensityThreshold(
    val level: Map3DStationCrowdDensityLevel,
    val fromPer100Sqm: Int,
)

internal data class Map3DStationCrowdDeviceBudget(
    val tier: Map3DStationCrowdDeviceTier,
    val maxScenePedestrians: Int,
)

/**
 * One platform face at one moment: the simulation's waiting passengers, the
 * usable waiting area and width, and the stopping train.
 */
internal data class Map3DStationCrowdPlatformInput(
    val waitingPassengers: Int,
    val usableAreaSqm: Int,
    val platformWidthMm: Int,
    val isIslandPlatform: Boolean,
    val carCount: Int,
    val doorsPerCar: Int,
)

/** A real platform's crowd at one hour, in the game's own numbers (illustrative, not counted passengers). */
internal data class Map3DStationCrowdScenario(
    val id: String,
    val nameZh: String,
    val region: Map3DStationCrowdRegion,
    val input: Map3DStationCrowdPlatformInput,
    val status: Map3DStationCrowdValueStatus,
)

/** One station in view: the figures it wants, how far the camera is, and whether the camera looks at it. */
internal data class Map3DStationCrowdSceneStation(
    val stationID: String,
    val desiredActors: Int,
    val cameraDistanceM: Int,
    val isFocusedStation: Boolean,
)

/** What a standard case asks (`Map3DStationCrowdCase.Kind` in Swift). */
internal enum class Map3DStationCrowdCaseKind(val rawValue: String) {
    PLATFORM("platform"),
    SCENE("scene"),
    LOD("lod"),
}

/** One of the 16 standard cases and its expected line, character for character. */
internal data class Map3DStationCrowdCase(
    val id: String,
    val kind: Map3DStationCrowdCaseKind,
    val scenarioID: String?,
    val platform: Map3DStationCrowdPlatformInput?,
    val tier: Map3DStationCrowdDeviceTier?,
    val stations: List<Map3DStationCrowdSceneStation>,
    val distanceM: Int?,
    val expected: String,
)

internal data class Map3DStationCrowdTunable(
    val key: String,
    val value: Int,
    val unit: String,
    val status: Map3DStationCrowdValueStatus,
)

internal data class Map3DStationCrowdFormula(
    val key: String,
    val expression: String,
    val status: Map3DStationCrowdValueStatus,
)

internal object Map3DStationCrowdFlowRegistry {
    // Visual representative scaling.
    const val MAX_PLATFORM_ACTORS = 96
    const val COMPRESSION_PASS_THROUGH = 20
    const val COMPRESSION_DIVISOR = 4

    // Yellow line and queues.
    const val YELLOW_LINE_SETBACK_MM = 800
    const val MIN_SAFE_QUEUE_DEPTH_MM = 1_200
    const val QUEUE_SPACING_MM = 550
    const val BASE_ZONE_WEIGHT_PERMILLE = 1_000
    const val HOT_ZONE_BONUS_PERMILLE = 250
    const val COLD_ZONE_PENALTY_PERMILLE = 200

    // Scene budget and distance.
    const val MIN_FOCUSED_STATION_SHARE_PERMILLE = 400
    const val ANIMATED_FULL_BELOW_M = 140
    const val STATIC_BELOW_M = 380

    // Input bounds (contract validation, not tunables).
    const val MAX_WAITING_PASSENGERS = 1_000_000
    const val MAX_USABLE_AREA_SQM = 1_000_000
    const val MAX_PLATFORM_WIDTH_MM = 50_000
    val CAR_COUNT_RANGE = 1..16
    val DOORS_PER_CAR_RANGE = 2..4
    const val MAX_SCENE_DESIRED_ACTORS = 10_000
    const val MAX_CAMERA_DISTANCE_M = 100_000

    val DENSITY_THRESHOLDS: List<Map3DStationCrowdDensityThreshold> = listOf(
        Map3DStationCrowdDensityThreshold(Map3DStationCrowdDensityLevel.SPARSE, 0),
        Map3DStationCrowdDensityThreshold(Map3DStationCrowdDensityLevel.COMFORTABLE, 25),
        Map3DStationCrowdDensityThreshold(Map3DStationCrowdDensityLevel.BUSY, 80),
        Map3DStationCrowdDensityThreshold(Map3DStationCrowdDensityLevel.CROWDED, 160),
        Map3DStationCrowdDensityThreshold(Map3DStationCrowdDensityLevel.CRUSH_WARNING, 280),
    )

    val DEVICE_BUDGETS: List<Map3DStationCrowdDeviceBudget> = listOf(
        Map3DStationCrowdDeviceBudget(Map3DStationCrowdDeviceTier.GB4, 240),
        Map3DStationCrowdDeviceBudget(Map3DStationCrowdDeviceTier.GB6, 420),
        Map3DStationCrowdDeviceBudget(Map3DStationCrowdDeviceTier.GB8, 720),
        Map3DStationCrowdDeviceBudget(Map3DStationCrowdDeviceTier.GB12_PLUS, 1_200),
    )

    fun maxScenePedestrians(tier: Map3DStationCrowdDeviceTier): Int =
        DEVICE_BUDGETS.firstOrNull { it.tier == tier }?.maxScenePedestrians ?: 0

    val SCENARIOS: List<Map3DStationCrowdScenario> = listOf(
        scenario(
            "shinjuku-chuo-rapid-am-peak", "新宿 中央線快速 早尖峰", Map3DStationCrowdRegion.JAPAN,
            waiting = 1_200, areaSqm = 400, widthMm = 9_000, island = true, cars = 10, doors = 4,
        ),
        scenario(
            "taipei-main-bannan-transfer", "台北車站 板南線轉乘", Map3DStationCrowdRegion.TAIWAN,
            waiting = 300, areaSqm = 300, widthMm = 10_000, island = true, cars = 6, doors = 4,
        ),
        scenario(
            "taipei-main-tra-transfer", "台北車站 台鐵轉乘", Map3DStationCrowdRegion.TAIWAN,
            waiting = 280, areaSqm = 170, widthMm = 8_000, island = true, cars = 10, doors = 3,
        ),
        scenario(
            "admiralty-island-line-peak", "金鐘 島式月台 尖峰", Map3DStationCrowdRegion.HONG_KONG,
            waiting = 840, areaSqm = 300, widthMm = 11_000, island = true, cars = 8, doors = 4,
        ),
        scenario(
            "guanshan-offpeak", "關山 離峰", Map3DStationCrowdRegion.TAIWAN,
            waiting = 6, areaSqm = 420, widthMm = 4_500, island = false, cars = 4, doors = 2,
        ),
        scenario(
            "fuli-offpeak", "富里 離峰", Map3DStationCrowdRegion.TAIWAN,
            waiting = 3, areaSqm = 300, widthMm = 4_000, island = false, cars = 3, doors = 2,
        ),
        scenario(
            "kaohsiung-formosa-boulevard", "高雄 美麗島 轉乘", Map3DStationCrowdRegion.TAIWAN,
            waiting = 150, areaSqm = 400, widthMm = 9_000, island = true, cars = 3, doors = 4,
        ),
        scenario(
            "umeda-midosuji-peak", "梅田 御堂筋線 尖峰", Map3DStationCrowdRegion.JAPAN,
            waiting = 600, areaSqm = 350, widthMm = 8_500, island = false, cars = 10, doors = 4,
        ),
        scenario(
            "legacy-narrow-island", "老式窄島式月台（泛例）", Map3DStationCrowdRegion.JAPAN,
            waiting = 40, areaSqm = 120, widthMm = 2_700, island = true, cars = 4, doors = 3,
        ),
        scenario(
            "helsinki-central-commuter", "赫爾辛基中央車站 通勤月台", Map3DStationCrowdRegion.FINLAND,
            waiting = 120, areaSqm = 700, widthMm = 7_000, island = false, cars = 8, doors = 2,
        ),
        scenario(
            "helsinki-kamppi-metro", "赫爾辛基 坎皮 地鐵", Map3DStationCrowdRegion.FINLAND,
            waiting = 90, areaSqm = 260, widthMm = 9_000, island = true, cars = 4, doors = 3,
        ),
        scenario(
            "mong-kok-cross-platform", "旺角 同月台轉乘", Map3DStationCrowdRegion.HONG_KONG,
            waiting = 700, areaSqm = 320, widthMm = 12_000, island = true, cars = 8, doors = 4,
        ),
    )

    fun scenario(id: String): Map3DStationCrowdScenario? = SCENARIOS.firstOrNull { it.id == id }

    val CASES: List<Map3DStationCrowdCase> = listOf(
        platformCase(
            "C01", scenario = "shinjuku-chuo-rapid-am-peak", waiting = 1_200, areaSqm = 400, widthMm = 9_000, island = true, cars = 10, doors = 4,
            expected = "C01 platform waiting=1200 area=400 density=300 level=crushWarning overcrowded=true actors=96 depth=7400 file=doubleFile lanes=1075,1625 zones=40 doors=2,2,2,2/3,3,3,3/3,3,3,3/2,2,2,2/3,3,3,3/3,3,3,3/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2 sum=96 maxRows=2",
        ),
        platformCase(
            "C02", scenario = "taipei-main-bannan-transfer", waiting = 300, areaSqm = 300, widthMm = 10_000, island = true, cars = 6, doors = 4,
            expected = "C02 platform waiting=300 area=300 density=100 level=busy overcrowded=false actors=90 depth=8400 file=doubleFile lanes=1075,1625 zones=24 doors=3,3,3,3/4,4,4,4/5,5,4,4/4,4,4,4/4,4,4,4/3,3,3,3 sum=90 maxRows=3",
        ),
        platformCase(
            "C03", scenario = "taipei-main-tra-transfer", waiting = 280, areaSqm = 170, widthMm = 8_000, island = true, cars = 10, doors = 3,
            expected = "C03 platform waiting=280 area=170 density=164 level=crowded overcrowded=false actors=85 depth=6400 file=doubleFile lanes=1075,1625 zones=30 doors=2,2,2/3,3,3/3,3,3/3,3,3/4,3,3/3,3,3/3,3,3/3,3,3/3,3,3/2,2,2 sum=85 maxRows=2",
        ),
        platformCase(
            "C04", scenario = "admiralty-island-line-peak", waiting = 840, areaSqm = 300, widthMm = 11_000, island = true, cars = 8, doors = 4,
            expected = "C04 platform waiting=840 area=300 density=280 level=crushWarning overcrowded=true actors=96 depth=9400 file=doubleFile lanes=1075,1625 zones=32 doors=2,2,2,2/3,3,3,3/3,3,3,3/4,4,4,4/4,4,4,4/3,3,3,3/3,3,3,3/2,2,2,2 sum=96 maxRows=2",
        ),
        platformCase(
            "C05", scenario = "guanshan-offpeak", waiting = 6, areaSqm = 420, widthMm = 4_500, island = false, cars = 4, doors = 2,
            expected = "C05 platform waiting=6 area=420 density=1 level=sparse overcrowded=false actors=6 depth=3700 file=doubleFile lanes=1075,1625 zones=8 doors=1,1/1,1/1,1/0,0 sum=6 maxRows=1",
        ),
        platformCase(
            "C06", scenario = "legacy-narrow-island", waiting = 40, areaSqm = 120, widthMm = 2_700, island = true, cars = 4, doors = 3,
            expected = "C06 platform waiting=40 area=120 density=33 level=comfortable overcrowded=false actors=25 depth=1100 file=narrowPlatformSingleFile lanes=1075 zones=12 doors=2,2,2/3,2,2/2,2,2/2,2,2 sum=25 maxRows=3",
        ),
        platformCase(
            "C07", scenario = null, waiting = 24, areaSqm = 100, widthMm = 2_799, island = true, cars = 2, doors = 2,
            expected = "C07 platform waiting=24 area=100 density=24 level=sparse overcrowded=false actors=21 depth=1199 file=narrowPlatformSingleFile lanes=1075 zones=4 doors=6,5/5,5 sum=21 maxRows=6",
        ),
        platformCase(
            "C08", scenario = null, waiting = 25, areaSqm = 100, widthMm = 2_000, island = false, cars = 1, doors = 3,
            expected = "C08 platform waiting=25 area=100 density=25 level=comfortable overcrowded=false actors=21 depth=1200 file=doubleFile lanes=1075,1625 zones=3 doors=7,7,7 sum=21 maxRows=4",
        ),
        platformCase(
            "C09", scenario = null, waiting = 0, areaSqm = 500, widthMm = 9_000, island = true, cars = 16, doors = 4,
            expected = "C09 platform waiting=0 area=500 density=0 level=sparse overcrowded=false actors=0 depth=7400 file=doubleFile lanes=1075,1625 zones=64 doors=0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0 sum=0 maxRows=0",
        ),
        platformCase(
            "C10", scenario = null, waiting = 324, areaSqm = 1_000, widthMm = 3_500, island = false, cars = 12, doors = 4,
            expected = "C10 platform waiting=324 area=1000 density=32 level=comfortable overcrowded=false actors=96 depth=2700 file=doubleFile lanes=1075,1625 zones=48 doors=2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2 sum=96 maxRows=1",
        ),
        sceneCase(
            "C11", tier = Map3DStationCrowdDeviceTier.GB4, stations = listOf(
                station("jp-shinjuku", actors = 96, distanceM = 60, focused = true),
                station("jp-yoyogi", actors = 96, distanceM = 100, focused = false),
                station("jp-shin-okubo", actors = 96, distanceM = 200, focused = false),
                station("jp-minami-shinjuku", actors = 96, distanceM = 300, focused = false),
                station("jp-harajuku", actors = 96, distanceM = 400, focused = false),
            ),
            expected = "C11 scene tier=gb4 cap=240 demand=384 drawn=240 focusFloor=96 focus=96 animated=144 static=96 alloc=jp-shinjuku:96/96:animatedFull,jp-yoyogi:48/96:animatedFull,jp-shin-okubo:48/96:staticBillboardOrLowPoly,jp-minami-shinjuku:48/96:staticBillboardOrLowPoly,jp-harajuku:0/96:culled",
        ),
        sceneCase(
            "C12", tier = Map3DStationCrowdDeviceTier.GB6, stations = listOf(
                station("tw-taipei-main", actors = 96, distanceM = 45, focused = true),
                station("tw-ximen", actors = 96, distanceM = 150, focused = false),
                station("tw-beimen", actors = 80, distanceM = 90, focused = false),
                station("tw-shandao-temple", actors = 96, distanceM = 260, focused = false),
                station("tw-zhongshan", actors = 96, distanceM = 139, focused = false),
            ),
            expected = "C12 scene tier=gb6 cap=420 demand=464 drawn=420 focusFloor=96 focus=96 animated=252 static=168 alloc=tw-taipei-main:96/96:animatedFull,tw-beimen:71/80:animatedFull,tw-zhongshan:85/96:animatedFull,tw-ximen:84/96:staticBillboardOrLowPoly,tw-shandao-temple:84/96:staticBillboardOrLowPoly",
        ),
        lodCase("C13", distanceM = 139, expected = "C13 lod distance=139 level=animatedFull"),
        lodCase("C14", distanceM = 140, expected = "C14 lod distance=140 level=staticBillboardOrLowPoly"),
        lodCase("C15", distanceM = 379, expected = "C15 lod distance=379 level=staticBillboardOrLowPoly"),
        lodCase("C16", distanceM = 380, expected = "C16 lod distance=380 level=culled"),
    )

    val TUNABLES: List<Map3DStationCrowdTunable> = listOf(
        Map3DStationCrowdTunable("maxPlatformActors", 96, unit = "actors", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("compressionPassThrough", 20, unit = "actors", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("compressionDivisor", 4, unit = "passengers per actor", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("densityComfortableFrom", 25, unit = "people per 100 m2", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("densityBusyFrom", 80, unit = "people per 100 m2", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("densityCrowdedFrom", 160, unit = "people per 100 m2", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("densityCrushWarningFrom", 280, unit = "people per 100 m2", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("yellowLineSetbackMm", 800, unit = "mm", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("minSafeQueueDepthMm", 1_200, unit = "mm", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("queueSpacingMm", 550, unit = "mm", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("hotZoneBonusPermille", 250, unit = "permille", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("coldZonePenaltyPermille", 200, unit = "permille", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("gb4MaxScenePedestrians", 240, unit = "actors", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("gb6MaxScenePedestrians", 420, unit = "actors", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("gb8MaxScenePedestrians", 720, unit = "actors", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("gb12PlusMaxScenePedestrians", 1_200, unit = "actors", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("animatedFullBelowM", 140, unit = "m", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("staticBelowM", 380, unit = "m", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("minFocusedStationSharePermille", 400, unit = "permille", status = GAME_DEFAULT),
        Map3DStationCrowdTunable("scenarioInputs", 12, unit = "scenarios", status = GAME_DEFAULT),
    )

    val FORMULAS: List<Map3DStationCrowdFormula> = listOf(
        Map3DStationCrowdFormula("densityPer100Sqm", "(waitingPassengers * 100) / usableAreaSqm", EXACT_MATH),
        Map3DStationCrowdFormula("desiredActors", "min(maxPlatformActors, w == 0 ? 0 : (w <= 20 ? w : 20 + (w - 20) / 4))", EXACT_MATH),
        Map3DStationCrowdFormula("queueDepthMm", "platformWidthMm - (isIslandPlatform ? 2 : 1) * yellowLineSetbackMm", EXACT_MATH),
        Map3DStationCrowdFormula("laneCenterOffsetsMm", "yellowLineSetbackMm + queueSpacingMm / 2 + lane * queueSpacingMm", EXACT_MATH),
        Map3DStationCrowdFormula("doorZoneLargestRemainder", "floor(actors * weight / sum) then +1 by remainder desc, zone index asc", EXACT_MATH),
        Map3DStationCrowdFormula("sceneFocusFloor", "min(focusDemand, maxScenePedestrians * 400 / 1000)", EXACT_MATH),
        Map3DStationCrowdFormula("sceneProportionalRemainder", "floor(room * rest / restSum) then +1 by focus, distance, stationID", EXACT_MATH),
    )

    /** The tunables still waiting for an on-device look. */
    val pending: List<Map3DStationCrowdTunable>
        get() = TUNABLES.filter { it.status == GAME_DEFAULT }

    // Literal helpers

    private fun scenario(
        id: String, nameZh: String, region: Map3DStationCrowdRegion,
        waiting: Int, areaSqm: Int, widthMm: Int, island: Boolean, cars: Int, doors: Int,
    ) = Map3DStationCrowdScenario(
        id, nameZh, region, Map3DStationCrowdPlatformInput(waiting, areaSqm, widthMm, island, cars, doors), GAME_DEFAULT,
    )

    private fun platformCase(
        id: String, scenario: String?, waiting: Int, areaSqm: Int, widthMm: Int, island: Boolean, cars: Int, doors: Int,
        expected: String,
    ) = Map3DStationCrowdCase(
        id, Map3DStationCrowdCaseKind.PLATFORM, scenarioID = scenario,
        platform = Map3DStationCrowdPlatformInput(waiting, areaSqm, widthMm, island, cars, doors),
        tier = null, stations = emptyList(), distanceM = null, expected = expected,
    )

    private fun station(id: String, actors: Int, distanceM: Int, focused: Boolean) =
        Map3DStationCrowdSceneStation(id, actors, distanceM, focused)

    private fun sceneCase(
        id: String, tier: Map3DStationCrowdDeviceTier, stations: List<Map3DStationCrowdSceneStation>, expected: String,
    ) = Map3DStationCrowdCase(
        id, Map3DStationCrowdCaseKind.SCENE, scenarioID = null, platform = null, tier = tier, stations = stations,
        distanceM = null, expected = expected,
    )

    private fun lodCase(id: String, distanceM: Int, expected: String) = Map3DStationCrowdCase(
        id, Map3DStationCrowdCaseKind.LOD, scenarioID = null, platform = null, tier = null, stations = emptyList(),
        distanceM = distanceM, expected = expected,
    )
}
