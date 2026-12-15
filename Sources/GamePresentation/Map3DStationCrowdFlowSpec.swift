import Foundation

// Decision 1518: the station crowd flow contract of the native 3D map
// (MAP3D-STATION-CROWD-FLOW-VISUAL-SPEC). Plain values only: how full a
// platform looks (five density levels), how many figures stand in for the
// simulated passengers, how they split over the train's doors behind the
// yellow line, and how many figures the whole scene may draw on each device
// tier. Integers throughout: people, millimetres (`Mm`), square metres
// (`Sqm`), metres (`M`) and per mille (`Permille`). Nothing reads it yet:
// the renderer, `Map3DPedestrian`, GameCore and saves are untouched.
// The engine is `Map3DStationCrowdFlowEngine`; the audit
// `tools/map3d-preview/station_crowd_flow_audit.py` recomputes every case.

/// How full a platform's waiting area is, from the people per 100 m².
public enum Map3DStationCrowdDensityLevel: String, Sendable, Equatable, Codable, CaseIterable {
    case sparse, comfortable, busy, crowded, crushWarning
}

/// One file of people per door, or two side by side.
public enum Map3DStationCrowdQueueFile: String, Sendable, Equatable, Codable, CaseIterable {
    case narrowPlatformSingleFile, doubleFile
}

/// The four device tiers, by memory.
public enum Map3DStationCrowdDeviceTier: String, Sendable, Equatable, Codable, CaseIterable {
    case gb4, gb6, gb8, gb12Plus
}

/// How a station's figures are drawn at the camera's distance.
public enum Map3DStationCrowdLOD: String, Sendable, Equatable, Codable, CaseIterable {
    case animatedFull, staticBillboardOrLowPoly, culled
}

/// `exactMath`: a formula, exact by construction. `gameDefault`: a value the
/// game chose that still waits for an on-device look (the pending list).
public enum Map3DStationCrowdValueStatus: String, Sendable, Equatable, Codable, CaseIterable {
    case exactMath, gameDefault
}

public enum Map3DStationCrowdRegion: String, Sendable, Equatable, Codable, CaseIterable {
    case taiwan, japan, hongKong, finland
}

/// A level begins at `fromPer100Sqm` people per 100 m² and runs to the next
/// level's start.
public struct Map3DStationCrowdDensityThreshold: Sendable, Equatable, Codable {
    public let level: Map3DStationCrowdDensityLevel
    public let fromPer100Sqm: Int
}

public struct Map3DStationCrowdDeviceBudget: Sendable, Equatable, Codable {
    public let tier: Map3DStationCrowdDeviceTier
    public let maxScenePedestrians: Int
}

/// One platform face at one moment: the simulation's waiting passengers,
/// the usable waiting area and width, and the stopping train.
public struct Map3DStationCrowdPlatformInput: Sendable, Equatable, Codable {
    public let waitingPassengers: Int
    public let usableAreaSqm: Int
    public let platformWidthMm: Int
    public let isIslandPlatform: Bool
    public let carCount: Int
    public let doorsPerCar: Int

    public init(waitingPassengers: Int, usableAreaSqm: Int, platformWidthMm: Int, isIslandPlatform: Bool, carCount: Int, doorsPerCar: Int) {
        self.waitingPassengers = waitingPassengers
        self.usableAreaSqm = usableAreaSqm
        self.platformWidthMm = platformWidthMm
        self.isIslandPlatform = isIslandPlatform
        self.carCount = carCount
        self.doorsPerCar = doorsPerCar
    }
}

/// A real platform's crowd at one hour, in the game's own numbers
/// (`gameDefault`: illustrative, not counted passengers).
public struct Map3DStationCrowdScenario: Sendable, Equatable, Codable {
    public let id: String
    public let nameZh: String
    public let region: Map3DStationCrowdRegion
    public let input: Map3DStationCrowdPlatformInput
    public let status: Map3DStationCrowdValueStatus
}

/// One station in view: the figures it wants, how far the camera is, and
/// whether the camera looks at it.
public struct Map3DStationCrowdSceneStation: Sendable, Equatable, Codable {
    public let stationID: String
    public let desiredActors: Int
    public let cameraDistanceM: Int
    public let isFocusedStation: Bool

    public init(stationID: String, desiredActors: Int, cameraDistanceM: Int, isFocusedStation: Bool) {
        self.stationID = stationID
        self.desiredActors = desiredActors
        self.cameraDistanceM = cameraDistanceM
        self.isFocusedStation = isFocusedStation
    }
}

/// One of the 16 standard cases and its expected line, character for
/// character.
public struct Map3DStationCrowdCase: Sendable, Equatable, Codable {
    public enum Kind: String, Sendable, Equatable, Codable, CaseIterable {
        case platform, scene, lod
    }

    public let id: String
    public let kind: Kind
    public let scenarioID: String?
    public let platform: Map3DStationCrowdPlatformInput?
    public let tier: Map3DStationCrowdDeviceTier?
    public let stations: [Map3DStationCrowdSceneStation]
    public let distanceM: Int?
    public let expected: String
}

public struct Map3DStationCrowdTunable: Sendable, Equatable, Codable {
    public let key: String
    public let value: Int
    public let unit: String
    public let status: Map3DStationCrowdValueStatus
}

public struct Map3DStationCrowdFormula: Sendable, Equatable, Codable {
    public let key: String
    public let expression: String
    public let status: Map3DStationCrowdValueStatus
}

public enum Map3DStationCrowdFlowRegistry: Sendable {
    // Visual representative scaling.
    public static let maxPlatformActors = 96
    public static let compressionPassThrough = 20
    public static let compressionDivisor = 4
    // Yellow line and queues.
    public static let yellowLineSetbackMm = 800
    public static let minSafeQueueDepthMm = 1_200
    public static let queueSpacingMm = 550
    public static let baseZoneWeightPermille = 1_000
    public static let hotZoneBonusPermille = 250
    public static let coldZonePenaltyPermille = 200
    // Scene budget and distance.
    public static let minFocusedStationSharePermille = 400
    public static let animatedFullBelowM = 140
    public static let staticBelowM = 380
    // Input bounds (contract validation, not tunables).
    public static let maxWaitingPassengers = 1_000_000
    public static let maxUsableAreaSqm = 1_000_000
    public static let maxPlatformWidthMm = 50_000
    public static let carCountRange = 1...16
    public static let doorsPerCarRange = 2...4
    public static let maxSceneDesiredActors = 10_000
    public static let maxCameraDistanceM = 100_000

    public static let densityThresholds: [Map3DStationCrowdDensityThreshold] = [
        threshold(.sparse, from: 0),
        threshold(.comfortable, from: 25),
        threshold(.busy, from: 80),
        threshold(.crowded, from: 160),
        threshold(.crushWarning, from: 280),
    ]

    public static let deviceBudgets: [Map3DStationCrowdDeviceBudget] = [
        budget(.gb4, maxScenePedestrians: 240),
        budget(.gb6, maxScenePedestrians: 420),
        budget(.gb8, maxScenePedestrians: 720),
        budget(.gb12Plus, maxScenePedestrians: 1_200),
    ]

    public static func maxScenePedestrians(_ tier: Map3DStationCrowdDeviceTier) -> Int {
        deviceBudgets.first { $0.tier == tier }?.maxScenePedestrians ?? 0
    }

    public static let scenarios: [Map3DStationCrowdScenario] = [
        scenario("shinjuku-chuo-rapid-am-peak", "新宿 中央線快速 早尖峰", .japan, waiting: 1_200, areaSqm: 400, widthMm: 9_000, island: true, cars: 10, doors: 4),
        scenario("taipei-main-bannan-transfer", "台北車站 板南線轉乘", .taiwan, waiting: 300, areaSqm: 300, widthMm: 10_000, island: true, cars: 6, doors: 4),
        scenario("taipei-main-tra-transfer", "台北車站 台鐵轉乘", .taiwan, waiting: 280, areaSqm: 170, widthMm: 8_000, island: true, cars: 10, doors: 3),
        scenario("admiralty-island-line-peak", "金鐘 島式月台 尖峰", .hongKong, waiting: 840, areaSqm: 300, widthMm: 11_000, island: true, cars: 8, doors: 4),
        scenario("guanshan-offpeak", "關山 離峰", .taiwan, waiting: 6, areaSqm: 420, widthMm: 4_500, island: false, cars: 4, doors: 2),
        scenario("fuli-offpeak", "富里 離峰", .taiwan, waiting: 3, areaSqm: 300, widthMm: 4_000, island: false, cars: 3, doors: 2),
        scenario("kaohsiung-formosa-boulevard", "高雄 美麗島 轉乘", .taiwan, waiting: 150, areaSqm: 400, widthMm: 9_000, island: true, cars: 3, doors: 4),
        scenario("umeda-midosuji-peak", "梅田 御堂筋線 尖峰", .japan, waiting: 600, areaSqm: 350, widthMm: 8_500, island: false, cars: 10, doors: 4),
        scenario("legacy-narrow-island", "老式窄島式月台（泛例）", .japan, waiting: 40, areaSqm: 120, widthMm: 2_700, island: true, cars: 4, doors: 3),
        scenario("helsinki-central-commuter", "赫爾辛基中央車站 通勤月台", .finland, waiting: 120, areaSqm: 700, widthMm: 7_000, island: false, cars: 8, doors: 2),
        scenario("helsinki-kamppi-metro", "赫爾辛基 坎皮 地鐵", .finland, waiting: 90, areaSqm: 260, widthMm: 9_000, island: true, cars: 4, doors: 3),
        scenario("mong-kok-cross-platform", "旺角 同月台轉乘", .hongKong, waiting: 700, areaSqm: 320, widthMm: 12_000, island: true, cars: 8, doors: 4),
    ]

    public static func scenario(id: String) -> Map3DStationCrowdScenario? {
        scenarios.first { $0.id == id }
    }

    public static let cases: [Map3DStationCrowdCase] = [
        platformCase(
            "C01", scenario: "shinjuku-chuo-rapid-am-peak", waiting: 1_200, areaSqm: 400, widthMm: 9_000, island: true, cars: 10, doors: 4,
            expected: "C01 platform waiting=1200 area=400 density=300 level=crushWarning overcrowded=true actors=96 depth=7400 file=doubleFile lanes=1075,1625 zones=40 doors=2,2,2,2/3,3,3,3/3,3,3,3/2,2,2,2/3,3,3,3/3,3,3,3/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2 sum=96 maxRows=2"
        ),
        platformCase(
            "C02", scenario: "taipei-main-bannan-transfer", waiting: 300, areaSqm: 300, widthMm: 10_000, island: true, cars: 6, doors: 4,
            expected: "C02 platform waiting=300 area=300 density=100 level=busy overcrowded=false actors=90 depth=8400 file=doubleFile lanes=1075,1625 zones=24 doors=3,3,3,3/4,4,4,4/5,5,4,4/4,4,4,4/4,4,4,4/3,3,3,3 sum=90 maxRows=3"
        ),
        platformCase(
            "C03", scenario: "taipei-main-tra-transfer", waiting: 280, areaSqm: 170, widthMm: 8_000, island: true, cars: 10, doors: 3,
            expected: "C03 platform waiting=280 area=170 density=164 level=crowded overcrowded=false actors=85 depth=6400 file=doubleFile lanes=1075,1625 zones=30 doors=2,2,2/3,3,3/3,3,3/3,3,3/4,3,3/3,3,3/3,3,3/3,3,3/3,3,3/2,2,2 sum=85 maxRows=2"
        ),
        platformCase(
            "C04", scenario: "admiralty-island-line-peak", waiting: 840, areaSqm: 300, widthMm: 11_000, island: true, cars: 8, doors: 4,
            expected: "C04 platform waiting=840 area=300 density=280 level=crushWarning overcrowded=true actors=96 depth=9400 file=doubleFile lanes=1075,1625 zones=32 doors=2,2,2,2/3,3,3,3/3,3,3,3/4,4,4,4/4,4,4,4/3,3,3,3/3,3,3,3/2,2,2,2 sum=96 maxRows=2"
        ),
        platformCase(
            "C05", scenario: "guanshan-offpeak", waiting: 6, areaSqm: 420, widthMm: 4_500, island: false, cars: 4, doors: 2,
            expected: "C05 platform waiting=6 area=420 density=1 level=sparse overcrowded=false actors=6 depth=3700 file=doubleFile lanes=1075,1625 zones=8 doors=1,1/1,1/1,1/0,0 sum=6 maxRows=1"
        ),
        platformCase(
            "C06", scenario: "legacy-narrow-island", waiting: 40, areaSqm: 120, widthMm: 2_700, island: true, cars: 4, doors: 3,
            expected: "C06 platform waiting=40 area=120 density=33 level=comfortable overcrowded=false actors=25 depth=1100 file=narrowPlatformSingleFile lanes=1075 zones=12 doors=2,2,2/3,2,2/2,2,2/2,2,2 sum=25 maxRows=3"
        ),
        platformCase(
            "C07", scenario: nil, waiting: 24, areaSqm: 100, widthMm: 2_799, island: true, cars: 2, doors: 2,
            expected: "C07 platform waiting=24 area=100 density=24 level=sparse overcrowded=false actors=21 depth=1199 file=narrowPlatformSingleFile lanes=1075 zones=4 doors=6,5/5,5 sum=21 maxRows=6"
        ),
        platformCase(
            "C08", scenario: nil, waiting: 25, areaSqm: 100, widthMm: 2_000, island: false, cars: 1, doors: 3,
            expected: "C08 platform waiting=25 area=100 density=25 level=comfortable overcrowded=false actors=21 depth=1200 file=doubleFile lanes=1075,1625 zones=3 doors=7,7,7 sum=21 maxRows=4"
        ),
        platformCase(
            "C09", scenario: nil, waiting: 0, areaSqm: 500, widthMm: 9_000, island: true, cars: 16, doors: 4,
            expected: "C09 platform waiting=0 area=500 density=0 level=sparse overcrowded=false actors=0 depth=7400 file=doubleFile lanes=1075,1625 zones=64 doors=0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0/0,0,0,0 sum=0 maxRows=0"
        ),
        platformCase(
            "C10", scenario: nil, waiting: 324, areaSqm: 1_000, widthMm: 3_500, island: false, cars: 12, doors: 4,
            expected: "C10 platform waiting=324 area=1000 density=32 level=comfortable overcrowded=false actors=96 depth=2700 file=doubleFile lanes=1075,1625 zones=48 doors=2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2/2,2,2,2 sum=96 maxRows=1"
        ),
        sceneCase(
            "C11", tier: .gb4, stations: [
                station("jp-shinjuku", actors: 96, distanceM: 60, focused: true),
                station("jp-yoyogi", actors: 96, distanceM: 100, focused: false),
                station("jp-shin-okubo", actors: 96, distanceM: 200, focused: false),
                station("jp-minami-shinjuku", actors: 96, distanceM: 300, focused: false),
                station("jp-harajuku", actors: 96, distanceM: 400, focused: false),
            ],
            expected: "C11 scene tier=gb4 cap=240 demand=384 drawn=240 focusFloor=96 focus=96 animated=144 static=96 alloc=jp-shinjuku:96/96:animatedFull,jp-yoyogi:48/96:animatedFull,jp-shin-okubo:48/96:staticBillboardOrLowPoly,jp-minami-shinjuku:48/96:staticBillboardOrLowPoly,jp-harajuku:0/96:culled"
        ),
        sceneCase(
            "C12", tier: .gb6, stations: [
                station("tw-taipei-main", actors: 96, distanceM: 45, focused: true),
                station("tw-ximen", actors: 96, distanceM: 150, focused: false),
                station("tw-beimen", actors: 80, distanceM: 90, focused: false),
                station("tw-shandao-temple", actors: 96, distanceM: 260, focused: false),
                station("tw-zhongshan", actors: 96, distanceM: 139, focused: false),
            ],
            expected: "C12 scene tier=gb6 cap=420 demand=464 drawn=420 focusFloor=96 focus=96 animated=252 static=168 alloc=tw-taipei-main:96/96:animatedFull,tw-beimen:71/80:animatedFull,tw-zhongshan:85/96:animatedFull,tw-ximen:84/96:staticBillboardOrLowPoly,tw-shandao-temple:84/96:staticBillboardOrLowPoly"
        ),
        lodCase("C13", distanceM: 139, expected: "C13 lod distance=139 level=animatedFull"),
        lodCase("C14", distanceM: 140, expected: "C14 lod distance=140 level=staticBillboardOrLowPoly"),
        lodCase("C15", distanceM: 379, expected: "C15 lod distance=379 level=staticBillboardOrLowPoly"),
        lodCase("C16", distanceM: 380, expected: "C16 lod distance=380 level=culled"),
    ]

    public static let tunables: [Map3DStationCrowdTunable] = [
        tunable("maxPlatformActors", 96, unit: "actors", .gameDefault),
        tunable("compressionPassThrough", 20, unit: "actors", .gameDefault),
        tunable("compressionDivisor", 4, unit: "passengers per actor", .gameDefault),
        tunable("densityComfortableFrom", 25, unit: "people per 100 m2", .gameDefault),
        tunable("densityBusyFrom", 80, unit: "people per 100 m2", .gameDefault),
        tunable("densityCrowdedFrom", 160, unit: "people per 100 m2", .gameDefault),
        tunable("densityCrushWarningFrom", 280, unit: "people per 100 m2", .gameDefault),
        tunable("yellowLineSetbackMm", 800, unit: "mm", .gameDefault),
        tunable("minSafeQueueDepthMm", 1_200, unit: "mm", .gameDefault),
        tunable("queueSpacingMm", 550, unit: "mm", .gameDefault),
        tunable("hotZoneBonusPermille", 250, unit: "permille", .gameDefault),
        tunable("coldZonePenaltyPermille", 200, unit: "permille", .gameDefault),
        tunable("gb4MaxScenePedestrians", 240, unit: "actors", .gameDefault),
        tunable("gb6MaxScenePedestrians", 420, unit: "actors", .gameDefault),
        tunable("gb8MaxScenePedestrians", 720, unit: "actors", .gameDefault),
        tunable("gb12PlusMaxScenePedestrians", 1_200, unit: "actors", .gameDefault),
        tunable("animatedFullBelowM", 140, unit: "m", .gameDefault),
        tunable("staticBelowM", 380, unit: "m", .gameDefault),
        tunable("minFocusedStationSharePermille", 400, unit: "permille", .gameDefault),
        tunable("scenarioInputs", 12, unit: "scenarios", .gameDefault),
    ]

    public static let formulas: [Map3DStationCrowdFormula] = [
        formula("densityPer100Sqm", "(waitingPassengers * 100) / usableAreaSqm", .exactMath),
        formula("desiredActors", "min(maxPlatformActors, w == 0 ? 0 : (w <= 20 ? w : 20 + (w - 20) / 4))", .exactMath),
        formula("queueDepthMm", "platformWidthMm - (isIslandPlatform ? 2 : 1) * yellowLineSetbackMm", .exactMath),
        formula("laneCenterOffsetsMm", "yellowLineSetbackMm + queueSpacingMm / 2 + lane * queueSpacingMm", .exactMath),
        formula("doorZoneLargestRemainder", "floor(actors * weight / sum) then +1 by remainder desc, zone index asc", .exactMath),
        formula("sceneFocusFloor", "min(focusDemand, maxScenePedestrians * 400 / 1000)", .exactMath),
        formula("sceneProportionalRemainder", "floor(room * rest / restSum) then +1 by focus, distance, stationID", .exactMath),
    ]

    /// The tunables still waiting for an on-device look.
    public static var pending: [Map3DStationCrowdTunable] {
        tunables.filter { $0.status == .gameDefault }
    }

    // MARK: - Literal helpers

    private static func threshold(_ level: Map3DStationCrowdDensityLevel, from: Int) -> Map3DStationCrowdDensityThreshold {
        Map3DStationCrowdDensityThreshold(level: level, fromPer100Sqm: from)
    }

    private static func budget(_ tier: Map3DStationCrowdDeviceTier, maxScenePedestrians: Int) -> Map3DStationCrowdDeviceBudget {
        Map3DStationCrowdDeviceBudget(tier: tier, maxScenePedestrians: maxScenePedestrians)
    }

    private static func input(_ waiting: Int, _ areaSqm: Int, _ widthMm: Int, _ island: Bool, _ cars: Int, _ doors: Int) -> Map3DStationCrowdPlatformInput {
        Map3DStationCrowdPlatformInput(
            waitingPassengers: waiting, usableAreaSqm: areaSqm, platformWidthMm: widthMm,
            isIslandPlatform: island, carCount: cars, doorsPerCar: doors
        )
    }

    private static func scenario(
        _ id: String, _ nameZh: String, _ region: Map3DStationCrowdRegion,
        waiting: Int, areaSqm: Int, widthMm: Int, island: Bool, cars: Int, doors: Int
    ) -> Map3DStationCrowdScenario {
        Map3DStationCrowdScenario(
            id: id, nameZh: nameZh, region: region,
            input: input(waiting, areaSqm, widthMm, island, cars, doors), status: .gameDefault
        )
    }

    private static func platformCase(
        _ id: String, scenario: String?, waiting: Int, areaSqm: Int, widthMm: Int, island: Bool, cars: Int, doors: Int,
        expected: String
    ) -> Map3DStationCrowdCase {
        Map3DStationCrowdCase(
            id: id, kind: .platform, scenarioID: scenario, platform: input(waiting, areaSqm, widthMm, island, cars, doors),
            tier: nil, stations: [], distanceM: nil, expected: expected
        )
    }

    private static func station(_ id: String, actors: Int, distanceM: Int, focused: Bool) -> Map3DStationCrowdSceneStation {
        Map3DStationCrowdSceneStation(stationID: id, desiredActors: actors, cameraDistanceM: distanceM, isFocusedStation: focused)
    }

    private static func sceneCase(
        _ id: String, tier: Map3DStationCrowdDeviceTier, stations: [Map3DStationCrowdSceneStation], expected: String
    ) -> Map3DStationCrowdCase {
        Map3DStationCrowdCase(
            id: id, kind: .scene, scenarioID: nil, platform: nil, tier: tier, stations: stations, distanceM: nil,
            expected: expected
        )
    }

    private static func lodCase(_ id: String, distanceM: Int, expected: String) -> Map3DStationCrowdCase {
        Map3DStationCrowdCase(
            id: id, kind: .lod, scenarioID: nil, platform: nil, tier: nil, stations: [], distanceM: distanceM,
            expected: expected
        )
    }

    private static func tunable(_ key: String, _ value: Int, unit: String, _ status: Map3DStationCrowdValueStatus) -> Map3DStationCrowdTunable {
        Map3DStationCrowdTunable(key: key, value: value, unit: unit, status: status)
    }

    private static func formula(_ key: String, _ expression: String, _ status: Map3DStationCrowdValueStatus) -> Map3DStationCrowdFormula {
        Map3DStationCrowdFormula(key: key, expression: expression, status: status)
    }
}
