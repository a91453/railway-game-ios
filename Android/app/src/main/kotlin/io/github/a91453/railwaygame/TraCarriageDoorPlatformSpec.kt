package io.github.a91453.railwaygame

/*
 * Decision 2100: Android 1:1 deterministic counterpart of
 * Sources/GamePresentation/TraCarriageDoorPlatformSpec.swift (decision 1529,
 * TRA-CARRIAGE-DOOR-PLATFORM-MAPPING-SPEC).
 *
 * Where the doors of six representative Taiwan Railway formations stand on a
 * platform, when a train longer than the platform may still stop with some
 * cars' doors kept shut (selective door operation, SDO) and when it must not
 * stop at all, whether the accessible (無障礙／親子) door lands in the
 * platform's ramp zone, where the EMU3000's 騰雲座艙 car stops, and how far a
 * platform car guide (月台車廂電子看板) shortens the slowest door's boarding
 * time.
 *
 * Pure values and whole numbers only: 64-bit `Long` (matching Swift's 64-bit
 * `Int`) for centimetres, metres, passengers, nano-passengers, seconds and
 * permille, and `Int` for 1-based car numbers and 0-based door indices. Zero
 * floating-point numbers, zero Android/Filament dependencies, and nothing here
 * touches GameCore or saves. The engine is in
 * TraCarriageDoorPlatformEngine.kt.
 */

/** Where a value comes from (decision 1529). */
enum class TraDoorValueSource(val rawValue: String) {
    /** A unit or a value derived by arithmetic. */
    EXACT_MATH("exactMath"),

    /** A public fact about the rolling stock. */
    PUBLIC_RAILWAY_FACT("publicRailwayFact"),

    /** A representative value still to be tuned. */
    GAME_DEFAULT("gameDefault"),
}

/** A named whole-number constant of the rules. */
data class TraDoorConstant(
    val name: String,
    val value: Long,
    val unit: String,
    val source: TraDoorValueSource,
)

/** One kind of vehicle: its length and its passenger doors on one side. */
data class TraCarType(
    val id: String,
    val displayName: String,
    /** Body length over couplers, cm. */
    val lengthCm: Long,
    /**
     * Each passenger door's centre, cm from the vehicle's front end (the
     * end toward the formation's car 1), front to back.
     */
    val doorOffsetsCm: List<Long>,
    /** Clear door width, cm; 0 for a vehicle with no passenger door. */
    val doorWidthCm: Long,
    /** A locomotive or power car: no passenger door, no queue mark. */
    val isLocomotive: Boolean,
    val source: TraDoorValueSource,
) {
    val doorsPerSide: Int get() = doorOffsetsCm.size
}

/** The six representative formations. */
enum class TraFormationID(val rawValue: String) {
    /** EMU500 4 輛區間車. */
    EMU500_QUAD("emu500Quad"),

    /** EMU800 8 輛區間快. */
    EMU800_COMMUTER("emu800Commuter"),

    /** EMU900 10 輛通勤區間車. */
    EMU900_COMMUTER("emu900Commuter"),

    /** TEMU2000 普悠瑪 8 輛. */
    PUYUMA_TILTING("puyumaTilting"),

    /** EMU3000 新自強 12 輛. */
    EMU3000_EXPRESS("emu3000Express"),

    /** E1000 推拉式自強號: two power cars and twelve coaches. */
    PP_CHU_KUANG_12("ppChuKuang12"),
}

/** A formation: its vehicles from car 1, and where its special cars are. */
data class TraFormation(
    val id: TraFormationID,
    val displayName: String,
    /** Car type ids from car 1 (the front at the stop) to the last. */
    val cars: List<String>,
    /** The nominal length the decision's table states, m. */
    val declaredLengthM: Long,
    /** The 無障礙／親子推車 car, numbered from 1 among all vehicles. */
    val accessibleCar: Int,
    /** Which of that car's doors is the wheelchair and pram door, from 0. */
    val accessibleDoorIndex: Int,
    /** The 騰雲座艙 business car, 0 when the formation has none. */
    val businessCar: Int,
    /** The source of the cars per set (the doors per side are the car types'). */
    val compositionSource: TraDoorValueSource,
    /** The source of the special cars' positions. */
    val layoutSource: TraDoorValueSource,
)

/** Station classes, by the platform effective length each is laid for. */
enum class TraPlatformGrade(val rawValue: String) {
    /** 特等站. */
    SPECIAL("special"),

    /** 一等站. */
    FIRST("first"),

    /** 二等站. */
    SECOND("second"),

    /** 三等站. */
    THIRD("third"),

    /** 簡易站. */
    SIMPLE("simple"),
}

/** A station class's least platform effective length. */
data class TraPlatformGradeRule(
    val grade: TraPlatformGrade,
    val displayName: String,
    val minimumEffectiveLengthM: Long,
    val source: TraDoorValueSource,
)

/** What brings passengers onto the platform. */
enum class TraAccessKind(val rawValue: String) {
    STAIR("stair"),
    ESCALATOR("escalator"),
    ELEVATOR("elevator"),
}

/** A stair, escalator or elevator landing on the platform. */
data class TraAccessPoint(
    val name: String,
    val kind: TraAccessKind,
    /** cm from the platform's front end (where car 1 stops). */
    val positionCm: Long,
    /** Share of the boarding passengers who come this way, permille. */
    val sharePermille: Long,
)

/**
 * A platform face: its effective length, its ramp zone (where a portable
 * ramp or a level boarding spot serves the wheelchair door) and its
 * access points, all measured from its front end.
 */
data class TraPlatform(
    val id: String,
    val name: String,
    val grade: TraPlatformGrade,
    val effectiveLengthCm: Long,
    val rampStartCm: Long,
    val rampEndCm: Long,
    val accessPoints: List<TraAccessPoint>,
    val source: TraDoorValueSource,
)

/** Where the train's front stops. */
enum class TraStopPolicy(val rawValue: String) {
    /** Centred: front at floor((platform - train) / 2) cm, negative when the train is longer. */
    CENTERED("centered"),

    /** Front at the scenario's `headCm`. */
    HEAD_AT("headAt"),
}

/** What a scenario asks. */
enum class TraDockingKind(val rawValue: String) {
    /** Platform fit, SDO and the special cars' doors. */
    STOP("stop"),

    /** Boarding crowd per door, without and with the car guide. */
    CROWD("crowd"),
}

/** One of the twelve stopping scenarios. */
data class TraDockingScenario(
    val id: String,
    val title: String,
    val kind: TraDockingKind,
    val formation: TraFormationID,
    val platform: String,
    val stopPolicy: TraStopPolicy,
    /** Used by [TraStopPolicy.HEAD_AT] only. */
    val headCm: Long,
    /** Passengers boarding at this stop (crowd scenarios). */
    val boardingPassengers: Long,
    /** Passengers alighting at this stop (crowd scenarios). */
    val alightingPassengers: Long,
)

/** A standard case: a scenario, small overrides and the exact output. */
data class TraDoorStandardCase(
    val id: String,
    val scenario: String,
    /** The platform's effective length used instead of its own, cm. */
    val platformLengthOverrideCm: Long?,
    /** The boarding passengers used instead of the scenario's. */
    val boardingOverride: Long?,
    val expected: String,
)

/**
 * The decision's registry: constants, vehicles, formations, platforms,
 * scenarios and standard cases.
 */
object TraCarriageDoorPlatformRegistry {
    const val DECISION: Int = 1529
    const val SPEC_ID: String = "TRA-CARRIAGE-DOOR-PLATFORM-MAPPING-SPEC"

    val constants: List<TraDoorConstant> = listOf(
        TraDoorConstant(name = "permilleDenominator", value = 1_000L, unit = "permille", source = TraDoorValueSource.EXACT_MATH),
        TraDoorConstant(name = "secondsPerMinute", value = 60L, unit = "s", source = TraDoorValueSource.EXACT_MATH),
        TraDoorConstant(name = "centimetresPerMetre", value = 100L, unit = "cm", source = TraDoorValueSource.EXACT_MATH),
        TraDoorConstant(name = "loadScale", value = 1_000_000_000L, unit = "nanoPassenger", source = TraDoorValueSource.EXACT_MATH),
        TraDoorConstant(name = "maxOverhangVehicles", value = 1L, unit = "vehicles", source = TraDoorValueSource.EXACT_MATH),
        TraDoorConstant(name = "wideDoorFlowPerMinute", value = 40L, unit = "passengers/min", source = TraDoorValueSource.GAME_DEFAULT),
        TraDoorConstant(name = "narrowDoorFlowPerMinute", value = 30L, unit = "passengers/min", source = TraDoorValueSource.GAME_DEFAULT),
        TraDoorConstant(name = "wideDoorMinimumWidthCm", value = 130L, unit = "cm", source = TraDoorValueSource.GAME_DEFAULT),
        TraDoorConstant(name = "nearCarsPerAccess", value = 3L, unit = "cars", source = TraDoorValueSource.GAME_DEFAULT),
        TraDoorConstant(name = "unguidedConcentrationPermille", value = 700L, unit = "permille", source = TraDoorValueSource.GAME_DEFAULT),
        TraDoorConstant(name = "guidedConcentrationPermille", value = 250L, unit = "permille", source = TraDoorValueSource.GAME_DEFAULT),
        TraDoorConstant(name = "businessSharePermille", value = 60L, unit = "permille", source = TraDoorValueSource.GAME_DEFAULT),
        TraDoorConstant(name = "doorCycleSec", value = 8L, unit = "s", source = TraDoorValueSource.GAME_DEFAULT),
        TraDoorConstant(name = "minimumDwellSec", value = 20L, unit = "s", source = TraDoorValueSource.GAME_DEFAULT),
    )

    fun constant(name: String): Long = constants.firstOrNull { it.name == name }?.value ?: 0L

    val permilleDenominator: Long get() = constant("permilleDenominator")
    val secondsPerMinute: Long get() = constant("secondsPerMinute")
    val centimetresPerMetre: Long get() = constant("centimetresPerMetre")
    val loadScale: Long get() = constant("loadScale")
    val maxOverhangVehicles: Long get() = constant("maxOverhangVehicles")
    val wideDoorFlowPerMinute: Long get() = constant("wideDoorFlowPerMinute")
    val narrowDoorFlowPerMinute: Long get() = constant("narrowDoorFlowPerMinute")
    val wideDoorMinimumWidthCm: Long get() = constant("wideDoorMinimumWidthCm")
    val nearCarsPerAccess: Long get() = constant("nearCarsPerAccess")
    val unguidedConcentrationPermille: Long get() = constant("unguidedConcentrationPermille")
    val guidedConcentrationPermille: Long get() = constant("guidedConcentrationPermille")
    val businessSharePermille: Long get() = constant("businessSharePermille")
    val doorCycleSec: Long get() = constant("doorCycleSec")
    val minimumDwellSec: Long get() = constant("minimumDwellSec")

    /**
     * Nine vehicle kinds. Door centres and widths are representative
     * (`gameDefault`); the E1000 power car's lack of a passenger door is
     * a fact of the stock.
     */
    val carTypes: List<TraCarType> = listOf(
        TraCarType(id = "emu500Car", displayName = "EMU500 車廂", lengthCm = 2_000L, doorOffsetsCm = listOf(350L, 1_000L, 1_650L), doorWidthCm = 130L, isLocomotive = false, source = TraDoorValueSource.GAME_DEFAULT),
        TraCarType(id = "emu800Car", displayName = "EMU800 車廂", lengthCm = 2_000L, doorOffsetsCm = listOf(350L, 1_000L, 1_650L), doorWidthCm = 130L, isLocomotive = false, source = TraDoorValueSource.GAME_DEFAULT),
        TraCarType(id = "emu900Car", displayName = "EMU900 車廂", lengthCm = 2_000L, doorOffsetsCm = listOf(350L, 1_000L, 1_650L), doorWidthCm = 130L, isLocomotive = false, source = TraDoorValueSource.GAME_DEFAULT),
        TraCarType(id = "temu2000CabFront", displayName = "TEMU2000 前端駕駛車", lengthCm = 2_100L, doorOffsetsCm = listOf(1_850L), doorWidthCm = 100L, isLocomotive = false, source = TraDoorValueSource.GAME_DEFAULT),
        TraCarType(id = "temu2000Mid", displayName = "TEMU2000 中間車", lengthCm = 2_000L, doorOffsetsCm = listOf(150L, 1_850L), doorWidthCm = 100L, isLocomotive = false, source = TraDoorValueSource.GAME_DEFAULT),
        TraCarType(id = "temu2000CabRear", displayName = "TEMU2000 後端駕駛車", lengthCm = 2_100L, doorOffsetsCm = listOf(250L), doorWidthCm = 100L, isLocomotive = false, source = TraDoorValueSource.GAME_DEFAULT),
        TraCarType(id = "emu3000Car", displayName = "EMU3000 車廂", lengthCm = 2_000L, doorOffsetsCm = listOf(150L, 1_850L), doorWidthCm = 100L, isLocomotive = false, source = TraDoorValueSource.GAME_DEFAULT),
        TraCarType(id = "e1000PowerCar", displayName = "E1000 電力機車", lengthCm = 1_800L, doorOffsetsCm = emptyList(), doorWidthCm = 0L, isLocomotive = true, source = TraDoorValueSource.PUBLIC_RAILWAY_FACT),
        TraCarType(id = "ppCoach", displayName = "PP 推拉式客車", lengthCm = 2_000L, doorOffsetsCm = listOf(150L, 1_850L), doorWidthCm = 100L, isLocomotive = false, source = TraDoorValueSource.GAME_DEFAULT),
    )

    val formations: List<TraFormation> = listOf(
        TraFormation(
            id = TraFormationID.EMU500_QUAD,
            displayName = "EMU500 4 輛區間車",
            cars = listOf("emu500Car", "emu500Car", "emu500Car", "emu500Car"),
            declaredLengthM = 80L,
            accessibleCar = 2,
            accessibleDoorIndex = 2,
            businessCar = 0,
            compositionSource = TraDoorValueSource.PUBLIC_RAILWAY_FACT,
            layoutSource = TraDoorValueSource.GAME_DEFAULT,
        ),
        TraFormation(
            id = TraFormationID.EMU800_COMMUTER,
            displayName = "EMU800 8 輛區間快",
            cars = listOf("emu800Car", "emu800Car", "emu800Car", "emu800Car", "emu800Car", "emu800Car", "emu800Car", "emu800Car"),
            declaredLengthM = 160L,
            accessibleCar = 5,
            accessibleDoorIndex = 0,
            businessCar = 0,
            compositionSource = TraDoorValueSource.PUBLIC_RAILWAY_FACT,
            layoutSource = TraDoorValueSource.GAME_DEFAULT,
        ),
        TraFormation(
            id = TraFormationID.EMU900_COMMUTER,
            displayName = "EMU900 10 輛通勤區間車",
            cars = listOf("emu900Car", "emu900Car", "emu900Car", "emu900Car", "emu900Car", "emu900Car", "emu900Car", "emu900Car", "emu900Car", "emu900Car"),
            declaredLengthM = 200L,
            accessibleCar = 5,
            accessibleDoorIndex = 1,
            businessCar = 0,
            compositionSource = TraDoorValueSource.PUBLIC_RAILWAY_FACT,
            layoutSource = TraDoorValueSource.GAME_DEFAULT,
        ),
        TraFormation(
            id = TraFormationID.PUYUMA_TILTING,
            displayName = "TEMU2000 普悠瑪 8 輛",
            cars = listOf("temu2000CabFront", "temu2000Mid", "temu2000Mid", "temu2000Mid", "temu2000Mid", "temu2000Mid", "temu2000Mid", "temu2000CabRear"),
            declaredLengthM = 162L,
            accessibleCar = 4,
            accessibleDoorIndex = 1,
            businessCar = 0,
            compositionSource = TraDoorValueSource.PUBLIC_RAILWAY_FACT,
            layoutSource = TraDoorValueSource.GAME_DEFAULT,
        ),
        TraFormation(
            id = TraFormationID.EMU3000_EXPRESS,
            displayName = "EMU3000 新自強 12 輛",
            cars = listOf("emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car"),
            declaredLengthM = 240L,
            accessibleCar = 7,
            accessibleDoorIndex = 0,
            businessCar = 6,
            compositionSource = TraDoorValueSource.PUBLIC_RAILWAY_FACT,
            layoutSource = TraDoorValueSource.GAME_DEFAULT,
        ),
        TraFormation(
            id = TraFormationID.PP_CHU_KUANG_12,
            displayName = "E1000 推拉式自強號 2 機 12 客",
            cars = listOf("e1000PowerCar", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "e1000PowerCar"),
            declaredLengthM = 276L,
            accessibleCar = 13,
            accessibleDoorIndex = 0,
            businessCar = 0,
            compositionSource = TraDoorValueSource.PUBLIC_RAILWAY_FACT,
            layoutSource = TraDoorValueSource.GAME_DEFAULT,
        ),
    )

    val grades: List<TraPlatformGradeRule> = listOf(
        TraPlatformGradeRule(grade = TraPlatformGrade.SPECIAL, displayName = "特等站", minimumEffectiveLengthM = 240L, source = TraDoorValueSource.GAME_DEFAULT),
        TraPlatformGradeRule(grade = TraPlatformGrade.FIRST, displayName = "一等站", minimumEffectiveLengthM = 200L, source = TraDoorValueSource.GAME_DEFAULT),
        TraPlatformGradeRule(grade = TraPlatformGrade.SECOND, displayName = "二等站", minimumEffectiveLengthM = 150L, source = TraDoorValueSource.GAME_DEFAULT),
        TraPlatformGradeRule(grade = TraPlatformGrade.THIRD, displayName = "三等站", minimumEffectiveLengthM = 120L, source = TraDoorValueSource.GAME_DEFAULT),
        TraPlatformGradeRule(grade = TraPlatformGrade.SIMPLE, displayName = "簡易站", minimumEffectiveLengthM = 60L, source = TraDoorValueSource.GAME_DEFAULT),
    )

    /**
     * Eight representative platform faces (no real station's measured
     * layout; every position is `gameDefault`).
     */
    val platforms: List<TraPlatform> = listOf(
        TraPlatform(
            id = "bigStation260",
            name = "大站 260 m 島式月台",
            grade = TraPlatformGrade.FIRST,
            effectiveLengthCm = 26_000L,
            rampStartCm = 12_000L,
            rampEndCm = 14_000L,
            accessPoints = listOf(
                TraAccessPoint(name = "北端樓梯", kind = TraAccessKind.STAIR, positionCm = 4_000L, sharePermille = 250L),
                TraAccessPoint(name = "中央電梯", kind = TraAccessKind.ELEVATOR, positionCm = 13_000L, sharePermille = 150L),
                TraAccessPoint(name = "中央電扶梯", kind = TraAccessKind.ESCALATOR, positionCm = 14_000L, sharePermille = 400L),
                TraAccessPoint(name = "南端樓梯", kind = TraAccessKind.STAIR, positionCm = 22_000L, sharePermille = 200L),
            ),
            source = TraDoorValueSource.GAME_DEFAULT,
        ),
        TraPlatform(
            id = "commuter180",
            name = "區間快停靠站 180 m 月台",
            grade = TraPlatformGrade.SECOND,
            effectiveLengthCm = 18_000L,
            rampStartCm = 8_000L,
            rampEndCm = 10_000L,
            accessPoints = listOf(
                TraAccessPoint(name = "北端出口", kind = TraAccessKind.STAIR, positionCm = 2_000L, sharePermille = 200L),
                TraAccessPoint(name = "中央樓梯", kind = TraAccessKind.STAIR, positionCm = 9_000L, sharePermille = 700L),
                TraAccessPoint(name = "中央電梯", kind = TraAccessKind.ELEVATOR, positionCm = 9_600L, sharePermille = 100L),
            ),
            source = TraDoorValueSource.GAME_DEFAULT,
        ),
        TraPlatform(
            id = "ppLong300",
            name = "長編組 300 m 月台",
            grade = TraPlatformGrade.SPECIAL,
            effectiveLengthCm = 30_000L,
            rampStartCm = 14_500L,
            rampEndCm = 16_500L,
            accessPoints = listOf(
                TraAccessPoint(name = "北端樓梯", kind = TraAccessKind.STAIR, positionCm = 7_500L, sharePermille = 300L),
                TraAccessPoint(name = "中央樓梯", kind = TraAccessKind.STAIR, positionCm = 15_000L, sharePermille = 300L),
                TraAccessPoint(name = "中央電梯", kind = TraAccessKind.ELEVATOR, positionCm = 15_600L, sharePermille = 100L),
                TraAccessPoint(name = "南端樓梯", kind = TraAccessKind.STAIR, positionCm = 22_500L, sharePermille = 300L),
            ),
            source = TraDoorValueSource.GAME_DEFAULT,
        ),
        TraPlatform(
            id = "thirdClass150",
            name = "三等小站 150 m 月台",
            grade = TraPlatformGrade.THIRD,
            effectiveLengthCm = 15_000L,
            rampStartCm = 6_500L,
            rampEndCm = 8_500L,
            accessPoints = listOf(
                TraAccessPoint(name = "跨站天橋樓梯", kind = TraAccessKind.STAIR, positionCm = 7_500L, sharePermille = 1_000L),
            ),
            source = TraDoorValueSource.GAME_DEFAULT,
        ),
        TraPlatform(
            id = "small200",
            name = "小站 200 m 月台",
            grade = TraPlatformGrade.SECOND,
            effectiveLengthCm = 20_000L,
            rampStartCm = 9_000L,
            rampEndCm = 11_000L,
            accessPoints = listOf(
                TraAccessPoint(name = "中央樓梯", kind = TraAccessKind.STAIR, positionCm = 10_000L, sharePermille = 800L),
                TraAccessPoint(name = "中央電梯", kind = TraAccessKind.ELEVATOR, positionCm = 10_800L, sharePermille = 200L),
            ),
            source = TraDoorValueSource.GAME_DEFAULT,
        ),
        TraPlatform(
            id = "simple80",
            name = "簡易站 80 m 月台",
            grade = TraPlatformGrade.SIMPLE,
            effectiveLengthCm = 8_000L,
            rampStartCm = 3_000L,
            rampEndCm = 5_000L,
            accessPoints = listOf(
                TraAccessPoint(name = "平面出入口", kind = TraAccessKind.STAIR, positionCm = 4_000L, sharePermille = 1_000L),
            ),
            source = TraDoorValueSource.GAME_DEFAULT,
        ),
        TraPlatform(
            id = "taipeiPeak240",
            name = "臺北尖峰（代表）240 m 月台",
            grade = TraPlatformGrade.SPECIAL,
            effectiveLengthCm = 24_000L,
            rampStartCm = 10_000L,
            rampEndCm = 12_000L,
            accessPoints = listOf(
                TraAccessPoint(name = "南端電梯", kind = TraAccessKind.ELEVATOR, positionCm = 2_400L, sharePermille = 100L),
                TraAccessPoint(name = "中央樓梯", kind = TraAccessKind.STAIR, positionCm = 11_000L, sharePermille = 750L),
                TraAccessPoint(name = "北端樓梯", kind = TraAccessKind.STAIR, positionCm = 21_600L, sharePermille = 150L),
            ),
            source = TraDoorValueSource.GAME_DEFAULT,
        ),
        TraPlatform(
            id = "endStair180",
            name = "端部樓梯 180 m 月台",
            grade = TraPlatformGrade.SECOND,
            effectiveLengthCm = 18_000L,
            rampStartCm = 1_000L,
            rampEndCm = 3_000L,
            accessPoints = listOf(
                TraAccessPoint(name = "南端樓梯", kind = TraAccessKind.STAIR, positionCm = 1_500L, sharePermille = 850L),
                TraAccessPoint(name = "北端電梯", kind = TraAccessKind.ELEVATOR, positionCm = 16_500L, sharePermille = 150L),
            ),
            source = TraDoorValueSource.GAME_DEFAULT,
        ),
    )

    val scenarios: List<TraDockingScenario> = listOf(
        TraDockingScenario(id = "S01", title = "EMU3000 12 輛停 260 m 大站全門開啟", kind = TraDockingKind.STOP, formation = TraFormationID.EMU3000_EXPRESS, platform = "bigStation260", stopPolicy = TraStopPolicy.CENTERED, headCm = 0L, boardingPassengers = 0L, alightingPassengers = 0L),
        TraDockingScenario(id = "S02", title = "EMU800 8 輛區間快對準 180 m 月台中央停車", kind = TraDockingKind.STOP, formation = TraFormationID.EMU800_COMMUTER, platform = "commuter180", stopPolicy = TraStopPolicy.CENTERED, headCm = 0L, boardingPassengers = 0L, alightingPassengers = 0L),
        TraDockingScenario(id = "S03", title = "E1000 推拉式兩端機車無客門不納入候車格", kind = TraDockingKind.STOP, formation = TraFormationID.PP_CHU_KUANG_12, platform = "ppLong300", stopPolicy = TraStopPolicy.CENTERED, headCm = 0L, boardingPassengers = 0L, alightingPassengers = 0L),
        TraDockingScenario(id = "S04", title = "推拉式 12 節客車誤排停 150 m 三等小站", kind = TraDockingKind.STOP, formation = TraFormationID.PP_CHU_KUANG_12, platform = "thirdClass150", stopPolicy = TraStopPolicy.CENTERED, headCm = 0L, boardingPassengers = 0L, alightingPassengers = 0L),
        TraDockingScenario(id = "S05", title = "EMU3000 12 輛進 200 m 小站選擇性開門", kind = TraDockingKind.STOP, formation = TraFormationID.EMU3000_EXPRESS, platform = "small200", stopPolicy = TraStopPolicy.CENTERED, headCm = 0L, boardingPassengers = 0L, alightingPassengers = 0L),
        TraDockingScenario(id = "S06", title = "EMU3000 12 輛進 180 m 月台懸空超過一節禁停", kind = TraDockingKind.STOP, formation = TraFormationID.EMU3000_EXPRESS, platform = "commuter180", stopPolicy = TraStopPolicy.CENTERED, headCm = 0L, boardingPassengers = 0L, alightingPassengers = 0L),
        TraDockingScenario(id = "S07", title = "普悠瑪 8 輛停 150 m 月台車頭懸出單門在內", kind = TraDockingKind.STOP, formation = TraFormationID.PUYUMA_TILTING, platform = "thirdClass150", stopPolicy = TraStopPolicy.CENTERED, headCm = 0L, boardingPassengers = 0L, alightingPassengers = 0L),
        TraDockingScenario(id = "S08", title = "EMU500 4 輛停 80 m 簡易站剛好齊平", kind = TraDockingKind.STOP, formation = TraFormationID.EMU500_QUAD, platform = "simple80", stopPolicy = TraStopPolicy.HEAD_AT, headCm = 0L, boardingPassengers = 0L, alightingPassengers = 0L),
        TraDockingScenario(id = "S09", title = "EMU900 10 輛臺北尖峰第 4–6 車瓶頸與看板引導", kind = TraDockingKind.CROWD, formation = TraFormationID.EMU900_COMMUTER, platform = "taipeiPeak240", stopPolicy = TraStopPolicy.CENTERED, headCm = 0L, boardingPassengers = 900L, alightingPassengers = 300L),
        TraDockingScenario(id = "S10", title = "EMU3000 尖峰大站騰雲座艙分流", kind = TraDockingKind.CROWD, formation = TraFormationID.EMU3000_EXPRESS, platform = "bigStation260", stopPolicy = TraStopPolicy.CENTERED, headCm = 0L, boardingPassengers = 600L, alightingPassengers = 200L),
        TraDockingScenario(id = "S11", title = "EMU800 區間快端部樓梯月台前段擁擠", kind = TraDockingKind.CROWD, formation = TraFormationID.EMU800_COMMUTER, platform = "endStair180", stopPolicy = TraStopPolicy.CENTERED, headCm = 0L, boardingPassengers = 500L, alightingPassengers = 150L),
        TraDockingScenario(id = "S12", title = "推拉式自強號 300 m 月台機車不設候車格", kind = TraDockingKind.CROWD, formation = TraFormationID.PP_CHU_KUANG_12, platform = "ppLong300", stopPolicy = TraStopPolicy.CENTERED, headCm = 0L, boardingPassengers = 480L, alightingPassengers = 120L),
    )

    val standardCases: List<TraDoorStandardCase> = listOf(
        TraDoorStandardCase(id = "C01", scenario = "S01", platformLengthOverrideCm = null, boardingOverride = null, expected = "allDoorsOpen vehicles=12 openCars=12/12 doors=24/24 closed=- overhang=0/0 accessible=7:ramp gap=150 business=6:on"),
        TraDoorStandardCase(id = "C02", scenario = "S02", platformLengthOverrideCm = null, boardingOverride = null, expected = "allDoorsOpen vehicles=8 openCars=8/8 doors=24/24 closed=- overhang=0/0 accessible=5:ramp gap=250 business=-"),
        TraDoorStandardCase(id = "C03", scenario = "S03", platformLengthOverrideCm = null, boardingOverride = null, expected = "allDoorsOpen vehicles=14 openCars=12/12 doors=24/24 closed=- overhang=0/0 accessible=13:level gap=9550 business=-"),
        TraDoorStandardCase(id = "C04", scenario = "S04", platformLengthOverrideCm = null, boardingOverride = null, expected = "rejected(overhang,accessibleOff) vehicles=14 openCars=0/12 doors=0/24 closed=all overhang=6300/6300 accessible=13:off gap=- business=-"),
        TraDoorStandardCase(id = "C05", scenario = "S05", platformLengthOverrideCm = null, boardingOverride = null, expected = "selectiveDoorOperation vehicles=12 openCars=10/12 doors=20/24 closed=1,12 overhang=2000/2000 accessible=7:ramp gap=650 business=6:on"),
        TraDoorStandardCase(id = "C06", scenario = "S06", platformLengthOverrideCm = null, boardingOverride = null, expected = "rejected(overhang) vehicles=12 openCars=0/12 doors=0/24 closed=all overhang=3000/3000 accessible=7:ramp gap=450 business=6:off"),
        TraDoorStandardCase(id = "C07", scenario = "S07", platformLengthOverrideCm = null, boardingOverride = null, expected = "allDoorsOpen vehicles=8 openCars=8/8 doors=14/14 closed=- overhang=600/600 accessible=4:ramp gap=- business=-"),
        TraDoorStandardCase(id = "C08", scenario = "S08", platformLengthOverrideCm = null, boardingOverride = null, expected = "allDoorsOpen vehicles=4 openCars=4/4 doors=12/12 closed=- overhang=0/0 accessible=2:ramp gap=- business=-"),
        TraDoorStandardCase(id = "C09", scenario = "S09", platformLengthOverrideCm = null, boardingOverride = null, expected = "crowd doors=30 unguided=108s@car4 guided=77s@car4 dwell=116/85 saved=31s improve=287‰ overload=1787/1281‰"),
        TraDoorStandardCase(id = "C10", scenario = "S10", platformLengthOverrideCm = null, boardingOverride = null, expected = "crowd doors=24 unguided=105s@car5 guided=81s@car5 dwell=113/89 saved=24s improve=228‰ overload=1566/1214‰"),
        TraDoorStandardCase(id = "C11", scenario = "S11", platformLengthOverrideCm = null, boardingOverride = null, expected = "crowd doors=24 unguided=69s@car1 guided=51s@car1 dwell=77/59 saved=18s improve=260‰ overload=1682/1243‰"),
        TraDoorStandardCase(id = "C12", scenario = "S12", platformLengthOverrideCm = null, boardingOverride = null, expected = "crowd doors=24 unguided=67s@car7 guided=56s@car7 dwell=75/64 saved=11s improve=164‰ overload=1336/1120‰"),
        TraDoorStandardCase(id = "C13", scenario = "S05", platformLengthOverrideCm = 19_998L, boardingOverride = null, expected = "rejected(overhang) vehicles=12 openCars=0/12 doors=0/24 closed=all overhang=2001/2001 accessible=7:ramp gap=651 business=6:off"),
        TraDoorStandardCase(id = "C14", scenario = "S09", platformLengthOverrideCm = null, boardingOverride = 120L, expected = "crowd doors=30 unguided=28s@car4 guided=24s@car4 dwell=36/32 saved=4s improve=142‰ overload=1300/1107‰"),
        TraDoorStandardCase(id = "C15", scenario = "S07", platformLengthOverrideCm = 12_000L, boardingOverride = null, expected = "selectiveDoorOperation vehicles=8 openCars=6/8 doors=12/14 closed=1,8 overhang=2100/2100 accessible=4:level gap=- business=-"),
        TraDoorStandardCase(id = "C16", scenario = "S07", platformLengthOverrideCm = 14_999L, boardingOverride = null, expected = "allDoorsOpen vehicles=8 openCars=8/8 doors=14/14 closed=- overhang=601/600 accessible=4:ramp gap=- business=-"),
    )

    fun carType(id: String): TraCarType? = carTypes.firstOrNull { it.id == id }

    fun formation(id: TraFormationID): TraFormation? = formations.firstOrNull { it.id == id }

    fun platform(id: String): TraPlatform? = platforms.firstOrNull { it.id == id }

    fun gradeRule(grade: TraPlatformGrade): TraPlatformGradeRule? = grades.firstOrNull { it.grade == grade }

    fun scenario(id: String): TraDockingScenario? = scenarios.firstOrNull { it.id == id }
}
