// TRA-CARRIAGE-DOOR-PLATFORM-MAPPING-SPEC (decision 1529): where the doors
// of six representative Taiwan Railway formations stand on a platform, when
// a train longer than the platform may still stop with some cars' doors kept
// shut (selective door operation, SDO) and when it must not stop at all,
// whether the accessible (無障礙／親子) door lands in the platform's ramp
// zone, where the EMU3000's 騰雲座艙 car stops, and how far a platform car
// guide (月台車廂電子看板) shortens the slowest door's boarding time.
//
// Rules and data only, in whole numbers: centimetres, metres, doors,
// passengers, seconds and permille. Nothing here draws a door, moves a
// passenger or runs a train; decision 1325's Map3DTrainDoors.swift (which
// doors a 3D car opens at a platform) and decision 1342's
// Map3DTrainDoorTable.swift (the studio meshes' door outlines) are
// untouched and keep their own car-space metres. The engine is
// TraCarriageDoorPlatformEngine.swift;
// tools/taiwan-rail/tra_carriage_door_platform_audit.py recomputes the
// sixteen standard cases from this file with the same integer formulas.
//
// Every value carries where it comes from: `exactMath` (a unit, or a value
// derived by arithmetic: lengths summed, the one-vehicle overhang rule, the
// flush and overhang geometry), `publicRailwayFact` (a public fact about the
// rolling stock: cars per set, no passenger door on an E1000 power car) or `gameDefault` (a representative
// value no measurement has tuned yet: door flow rates, the business-car
// share, crowd concentration, platforms and car positions; all of them are
// listed by the audit's `--pending`).

import Foundation

/// Where a value comes from (decision 1529).
enum TraDoorValueSource: String, Sendable, Equatable, Codable, CaseIterable {
    /// A unit or a value derived by arithmetic.
    case exactMath
    /// A public fact about the rolling stock.
    case publicRailwayFact
    /// A representative value still to be tuned.
    case gameDefault
}

/// A named whole-number constant of the rules.
struct TraDoorConstant: Sendable, Equatable, Codable {
    let name: String
    let value: Int
    let unit: String
    let source: TraDoorValueSource
}

/// One kind of vehicle: its length and its passenger doors on one side.
struct TraCarType: Sendable, Equatable, Codable {
    let id: String
    let displayName: String
    /// Body length over couplers, cm.
    let lengthCm: Int
    /// Each passenger door's centre, cm from the vehicle's front end (the
    /// end toward the formation's car 1), front to back.
    let doorOffsetsCm: [Int]
    /// Clear door width, cm; 0 for a vehicle with no passenger door.
    let doorWidthCm: Int
    /// A locomotive or power car: no passenger door, no queue mark.
    let isLocomotive: Bool
    let source: TraDoorValueSource

    var doorsPerSide: Int { doorOffsetsCm.count }
}

/// The six representative formations.
public enum TraFormationID: String, Sendable, Equatable, Codable, CaseIterable {
    /// EMU500 4 輛區間車.
    case emu500Quad
    /// EMU800 8 輛區間快.
    case emu800Commuter
    /// EMU900 10 輛通勤區間車.
    case emu900Commuter
    /// TEMU2000 普悠瑪 8 輛.
    case puyumaTilting
    /// EMU3000 新自強 12 輛.
    case emu3000Express
    /// E1000 推拉式自強號: two power cars and twelve coaches.
    case ppChuKuang12
}

/// A formation: its vehicles from car 1, and where its special cars are.
struct TraFormation: Sendable, Equatable, Codable {
    let id: TraFormationID
    let displayName: String
    /// Car type ids from car 1 (the front at the stop) to the last.
    let cars: [String]
    /// The nominal length the decision's table states, m.
    let declaredLengthM: Int
    /// The 無障礙／親子推車 car, numbered from 1 among all vehicles.
    let accessibleCar: Int
    /// Which of that car's doors is the wheelchair and pram door, from 0.
    let accessibleDoorIndex: Int
    /// The 騰雲座艙 business car, 0 when the formation has none.
    let businessCar: Int
    /// The source of the cars per set (the doors per side are the car
    /// types').
    let compositionSource: TraDoorValueSource
    /// The source of the special cars' positions.
    let layoutSource: TraDoorValueSource
}

/// Station classes, by the platform effective length each is laid for.
enum TraPlatformGrade: String, Sendable, Equatable, Codable, CaseIterable {
    /// 特等站.
    case special
    /// 一等站.
    case first
    /// 二等站.
    case second
    /// 三等站.
    case third
    /// 簡易站.
    case simple
}

/// A station class's least platform effective length.
struct TraPlatformGradeRule: Sendable, Equatable, Codable {
    let grade: TraPlatformGrade
    let displayName: String
    let minimumEffectiveLengthM: Int
    let source: TraDoorValueSource
}

/// What brings passengers onto the platform.
enum TraAccessKind: String, Sendable, Equatable, Codable, CaseIterable {
    case stair
    case escalator
    case elevator
}

/// A stair, escalator or elevator landing on the platform.
struct TraAccessPoint: Sendable, Equatable, Codable {
    let name: String
    let kind: TraAccessKind
    /// cm from the platform's front end (where car 1 stops).
    let positionCm: Int
    /// Share of the boarding passengers who come this way, permille.
    let sharePermille: Int
}

/// A platform face: its effective length, its ramp zone (where a portable
/// ramp or a level boarding spot serves the wheelchair door) and its
/// access points, all measured from its front end.
struct TraPlatform: Sendable, Equatable, Codable {
    let id: String
    let name: String
    let grade: TraPlatformGrade
    let effectiveLengthCm: Int
    let rampStartCm: Int
    let rampEndCm: Int
    let accessPoints: [TraAccessPoint]
    let source: TraDoorValueSource
}

/// Where the train's front stops.
enum TraStopPolicy: String, Sendable, Equatable, Codable, CaseIterable {
    /// Centred: front at ⌊(platform − train) / 2⌋ cm, negative when the
    /// train is longer.
    case centered
    /// Front at the scenario's `headCm`.
    case headAt
}

/// What a scenario asks.
enum TraDockingKind: String, Sendable, Equatable, Codable, CaseIterable {
    /// Platform fit, SDO and the special cars' doors.
    case stop
    /// Boarding crowd per door, without and with the car guide.
    case crowd
}

/// One of the twelve stopping scenarios.
struct TraDockingScenario: Sendable, Equatable, Codable {
    let id: String
    let title: String
    let kind: TraDockingKind
    let formation: TraFormationID
    let platform: String
    let stopPolicy: TraStopPolicy
    /// Used by `.headAt` only.
    let headCm: Int
    /// Passengers boarding at this stop (crowd scenarios).
    let boardingPassengers: Int
    /// Passengers alighting at this stop (crowd scenarios).
    let alightingPassengers: Int
}

/// A standard case: a scenario, small overrides and the exact output.
struct TraDoorStandardCase: Sendable, Equatable, Codable {
    let id: String
    let scenario: String
    /// The platform's effective length used instead of its own, cm.
    let platformLengthOverrideCm: Int?
    /// The boarding passengers used instead of the scenario's.
    let boardingOverride: Int?
    let expected: String
}

/// The decision's registry: constants, vehicles, formations, platforms,
/// scenarios and standard cases.
enum TraCarriageDoorPlatformRegistry {
    static let decision = 1529
    static let specID = "TRA-CARRIAGE-DOOR-PLATFORM-MAPPING-SPEC"

    static let constants: [TraDoorConstant] = [
        TraDoorConstant(name: "permilleDenominator", value: 1_000, unit: "permille", source: .exactMath),
        TraDoorConstant(name: "secondsPerMinute", value: 60, unit: "s", source: .exactMath),
        TraDoorConstant(name: "centimetresPerMetre", value: 100, unit: "cm", source: .exactMath),
        TraDoorConstant(name: "loadScale", value: 1_000_000_000, unit: "nanoPassenger", source: .exactMath),
        TraDoorConstant(name: "maxOverhangVehicles", value: 1, unit: "vehicles", source: .exactMath),
        TraDoorConstant(name: "wideDoorFlowPerMinute", value: 40, unit: "passengers/min", source: .gameDefault),
        TraDoorConstant(name: "narrowDoorFlowPerMinute", value: 30, unit: "passengers/min", source: .gameDefault),
        TraDoorConstant(name: "wideDoorMinimumWidthCm", value: 130, unit: "cm", source: .gameDefault),
        TraDoorConstant(name: "nearCarsPerAccess", value: 3, unit: "cars", source: .gameDefault),
        TraDoorConstant(name: "unguidedConcentrationPermille", value: 700, unit: "permille", source: .gameDefault),
        TraDoorConstant(name: "guidedConcentrationPermille", value: 250, unit: "permille", source: .gameDefault),
        TraDoorConstant(name: "businessSharePermille", value: 60, unit: "permille", source: .gameDefault),
        TraDoorConstant(name: "doorCycleSec", value: 8, unit: "s", source: .gameDefault),
        TraDoorConstant(name: "minimumDwellSec", value: 20, unit: "s", source: .gameDefault),
    ]

    static func constant(_ name: String) -> Int {
        constants.first { $0.name == name }?.value ?? 0
    }

    static var permilleDenominator: Int { constant("permilleDenominator") }
    static var secondsPerMinute: Int { constant("secondsPerMinute") }
    static var centimetresPerMetre: Int { constant("centimetresPerMetre") }
    static var loadScale: Int { constant("loadScale") }
    static var maxOverhangVehicles: Int { constant("maxOverhangVehicles") }
    static var wideDoorFlowPerMinute: Int { constant("wideDoorFlowPerMinute") }
    static var narrowDoorFlowPerMinute: Int { constant("narrowDoorFlowPerMinute") }
    static var wideDoorMinimumWidthCm: Int { constant("wideDoorMinimumWidthCm") }
    static var nearCarsPerAccess: Int { constant("nearCarsPerAccess") }
    static var unguidedConcentrationPermille: Int { constant("unguidedConcentrationPermille") }
    static var guidedConcentrationPermille: Int { constant("guidedConcentrationPermille") }
    static var businessSharePermille: Int { constant("businessSharePermille") }
    static var doorCycleSec: Int { constant("doorCycleSec") }
    static var minimumDwellSec: Int { constant("minimumDwellSec") }

    /// Nine vehicle kinds. Door centres and widths are representative
    /// (`gameDefault`); the E1000 power car's lack of a passenger door is
    /// a fact of the stock.
    static let carTypes: [TraCarType] = [
        TraCarType(id: "emu500Car", displayName: "EMU500 車廂", lengthCm: 2_000, doorOffsetsCm: [350, 1_000, 1_650], doorWidthCm: 130, isLocomotive: false, source: .gameDefault),
        TraCarType(id: "emu800Car", displayName: "EMU800 車廂", lengthCm: 2_000, doorOffsetsCm: [350, 1_000, 1_650], doorWidthCm: 130, isLocomotive: false, source: .gameDefault),
        TraCarType(id: "emu900Car", displayName: "EMU900 車廂", lengthCm: 2_000, doorOffsetsCm: [350, 1_000, 1_650], doorWidthCm: 130, isLocomotive: false, source: .gameDefault),
        TraCarType(id: "temu2000CabFront", displayName: "TEMU2000 前端駕駛車", lengthCm: 2_100, doorOffsetsCm: [1_850], doorWidthCm: 100, isLocomotive: false, source: .gameDefault),
        TraCarType(id: "temu2000Mid", displayName: "TEMU2000 中間車", lengthCm: 2_000, doorOffsetsCm: [150, 1_850], doorWidthCm: 100, isLocomotive: false, source: .gameDefault),
        TraCarType(id: "temu2000CabRear", displayName: "TEMU2000 後端駕駛車", lengthCm: 2_100, doorOffsetsCm: [250], doorWidthCm: 100, isLocomotive: false, source: .gameDefault),
        TraCarType(id: "emu3000Car", displayName: "EMU3000 車廂", lengthCm: 2_000, doorOffsetsCm: [150, 1_850], doorWidthCm: 100, isLocomotive: false, source: .gameDefault),
        TraCarType(id: "e1000PowerCar", displayName: "E1000 電力機車", lengthCm: 1_800, doorOffsetsCm: [], doorWidthCm: 0, isLocomotive: true, source: .publicRailwayFact),
        TraCarType(id: "ppCoach", displayName: "PP 推拉式客車", lengthCm: 2_000, doorOffsetsCm: [150, 1_850], doorWidthCm: 100, isLocomotive: false, source: .gameDefault),
    ]

    static let formations: [TraFormation] = [
        TraFormation(id: .emu500Quad, displayName: "EMU500 4 輛區間車", cars: ["emu500Car", "emu500Car", "emu500Car", "emu500Car"], declaredLengthM: 80, accessibleCar: 2, accessibleDoorIndex: 2, businessCar: 0, compositionSource: .publicRailwayFact, layoutSource: .gameDefault),
        TraFormation(id: .emu800Commuter, displayName: "EMU800 8 輛區間快", cars: ["emu800Car", "emu800Car", "emu800Car", "emu800Car", "emu800Car", "emu800Car", "emu800Car", "emu800Car"], declaredLengthM: 160, accessibleCar: 5, accessibleDoorIndex: 0, businessCar: 0, compositionSource: .publicRailwayFact, layoutSource: .gameDefault),
        TraFormation(id: .emu900Commuter, displayName: "EMU900 10 輛通勤區間車", cars: ["emu900Car", "emu900Car", "emu900Car", "emu900Car", "emu900Car", "emu900Car", "emu900Car", "emu900Car", "emu900Car", "emu900Car"], declaredLengthM: 200, accessibleCar: 5, accessibleDoorIndex: 1, businessCar: 0, compositionSource: .publicRailwayFact, layoutSource: .gameDefault),
        TraFormation(id: .puyumaTilting, displayName: "TEMU2000 普悠瑪 8 輛", cars: ["temu2000CabFront", "temu2000Mid", "temu2000Mid", "temu2000Mid", "temu2000Mid", "temu2000Mid", "temu2000Mid", "temu2000CabRear"], declaredLengthM: 162, accessibleCar: 4, accessibleDoorIndex: 1, businessCar: 0, compositionSource: .publicRailwayFact, layoutSource: .gameDefault),
        TraFormation(id: .emu3000Express, displayName: "EMU3000 新自強 12 輛", cars: ["emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car", "emu3000Car"], declaredLengthM: 240, accessibleCar: 7, accessibleDoorIndex: 0, businessCar: 6, compositionSource: .publicRailwayFact, layoutSource: .gameDefault),
        TraFormation(id: .ppChuKuang12, displayName: "E1000 推拉式自強號 2 機 12 客", cars: ["e1000PowerCar", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "ppCoach", "e1000PowerCar"], declaredLengthM: 276, accessibleCar: 13, accessibleDoorIndex: 0, businessCar: 0, compositionSource: .publicRailwayFact, layoutSource: .gameDefault),
    ]

    static let grades: [TraPlatformGradeRule] = [
        TraPlatformGradeRule(grade: .special, displayName: "特等站", minimumEffectiveLengthM: 240, source: .gameDefault),
        TraPlatformGradeRule(grade: .first, displayName: "一等站", minimumEffectiveLengthM: 200, source: .gameDefault),
        TraPlatformGradeRule(grade: .second, displayName: "二等站", minimumEffectiveLengthM: 150, source: .gameDefault),
        TraPlatformGradeRule(grade: .third, displayName: "三等站", minimumEffectiveLengthM: 120, source: .gameDefault),
        TraPlatformGradeRule(grade: .simple, displayName: "簡易站", minimumEffectiveLengthM: 60, source: .gameDefault),
    ]

    /// Eight representative platform faces (no real station's measured
    /// layout; every position is `gameDefault`).
    static let platforms: [TraPlatform] = [
        TraPlatform(id: "bigStation260", name: "大站 260 m 島式月台", grade: .first, effectiveLengthCm: 26_000, rampStartCm: 12_000, rampEndCm: 14_000, accessPoints: [
            TraAccessPoint(name: "北端樓梯", kind: .stair, positionCm: 4_000, sharePermille: 250),
            TraAccessPoint(name: "中央電梯", kind: .elevator, positionCm: 13_000, sharePermille: 150),
            TraAccessPoint(name: "中央電扶梯", kind: .escalator, positionCm: 14_000, sharePermille: 400),
            TraAccessPoint(name: "南端樓梯", kind: .stair, positionCm: 22_000, sharePermille: 200),
        ], source: .gameDefault),
        TraPlatform(id: "commuter180", name: "區間快停靠站 180 m 月台", grade: .second, effectiveLengthCm: 18_000, rampStartCm: 8_000, rampEndCm: 10_000, accessPoints: [
            TraAccessPoint(name: "北端出口", kind: .stair, positionCm: 2_000, sharePermille: 200),
            TraAccessPoint(name: "中央樓梯", kind: .stair, positionCm: 9_000, sharePermille: 700),
            TraAccessPoint(name: "中央電梯", kind: .elevator, positionCm: 9_600, sharePermille: 100),
        ], source: .gameDefault),
        TraPlatform(id: "ppLong300", name: "長編組 300 m 月台", grade: .special, effectiveLengthCm: 30_000, rampStartCm: 14_500, rampEndCm: 16_500, accessPoints: [
            TraAccessPoint(name: "北端樓梯", kind: .stair, positionCm: 7_500, sharePermille: 300),
            TraAccessPoint(name: "中央樓梯", kind: .stair, positionCm: 15_000, sharePermille: 300),
            TraAccessPoint(name: "中央電梯", kind: .elevator, positionCm: 15_600, sharePermille: 100),
            TraAccessPoint(name: "南端樓梯", kind: .stair, positionCm: 22_500, sharePermille: 300),
        ], source: .gameDefault),
        TraPlatform(id: "thirdClass150", name: "三等小站 150 m 月台", grade: .third, effectiveLengthCm: 15_000, rampStartCm: 6_500, rampEndCm: 8_500, accessPoints: [
            TraAccessPoint(name: "跨站天橋樓梯", kind: .stair, positionCm: 7_500, sharePermille: 1_000),
        ], source: .gameDefault),
        TraPlatform(id: "small200", name: "小站 200 m 月台", grade: .second, effectiveLengthCm: 20_000, rampStartCm: 9_000, rampEndCm: 11_000, accessPoints: [
            TraAccessPoint(name: "中央樓梯", kind: .stair, positionCm: 10_000, sharePermille: 800),
            TraAccessPoint(name: "中央電梯", kind: .elevator, positionCm: 10_800, sharePermille: 200),
        ], source: .gameDefault),
        TraPlatform(id: "simple80", name: "簡易站 80 m 月台", grade: .simple, effectiveLengthCm: 8_000, rampStartCm: 3_000, rampEndCm: 5_000, accessPoints: [
            TraAccessPoint(name: "平面出入口", kind: .stair, positionCm: 4_000, sharePermille: 1_000),
        ], source: .gameDefault),
        TraPlatform(id: "taipeiPeak240", name: "臺北尖峰（代表）240 m 月台", grade: .special, effectiveLengthCm: 24_000, rampStartCm: 10_000, rampEndCm: 12_000, accessPoints: [
            TraAccessPoint(name: "南端電梯", kind: .elevator, positionCm: 2_400, sharePermille: 100),
            TraAccessPoint(name: "中央樓梯", kind: .stair, positionCm: 11_000, sharePermille: 750),
            TraAccessPoint(name: "北端樓梯", kind: .stair, positionCm: 21_600, sharePermille: 150),
        ], source: .gameDefault),
        TraPlatform(id: "endStair180", name: "端部樓梯 180 m 月台", grade: .second, effectiveLengthCm: 18_000, rampStartCm: 1_000, rampEndCm: 3_000, accessPoints: [
            TraAccessPoint(name: "南端樓梯", kind: .stair, positionCm: 1_500, sharePermille: 850),
            TraAccessPoint(name: "北端電梯", kind: .elevator, positionCm: 16_500, sharePermille: 150),
        ], source: .gameDefault),
    ]

    static let scenarios: [TraDockingScenario] = [
        TraDockingScenario(id: "S01", title: "EMU3000 12 輛停 260 m 大站全門開啟", kind: .stop, formation: .emu3000Express, platform: "bigStation260", stopPolicy: .centered, headCm: 0, boardingPassengers: 0, alightingPassengers: 0),
        TraDockingScenario(id: "S02", title: "EMU800 8 輛區間快對準 180 m 月台中央停車", kind: .stop, formation: .emu800Commuter, platform: "commuter180", stopPolicy: .centered, headCm: 0, boardingPassengers: 0, alightingPassengers: 0),
        TraDockingScenario(id: "S03", title: "E1000 推拉式兩端機車無客門不納入候車格", kind: .stop, formation: .ppChuKuang12, platform: "ppLong300", stopPolicy: .centered, headCm: 0, boardingPassengers: 0, alightingPassengers: 0),
        TraDockingScenario(id: "S04", title: "推拉式 12 節客車誤排停 150 m 三等小站", kind: .stop, formation: .ppChuKuang12, platform: "thirdClass150", stopPolicy: .centered, headCm: 0, boardingPassengers: 0, alightingPassengers: 0),
        TraDockingScenario(id: "S05", title: "EMU3000 12 輛進 200 m 小站選擇性開門", kind: .stop, formation: .emu3000Express, platform: "small200", stopPolicy: .centered, headCm: 0, boardingPassengers: 0, alightingPassengers: 0),
        TraDockingScenario(id: "S06", title: "EMU3000 12 輛進 180 m 月台懸空超過一節禁停", kind: .stop, formation: .emu3000Express, platform: "commuter180", stopPolicy: .centered, headCm: 0, boardingPassengers: 0, alightingPassengers: 0),
        TraDockingScenario(id: "S07", title: "普悠瑪 8 輛停 150 m 月台車頭懸出單門在內", kind: .stop, formation: .puyumaTilting, platform: "thirdClass150", stopPolicy: .centered, headCm: 0, boardingPassengers: 0, alightingPassengers: 0),
        TraDockingScenario(id: "S08", title: "EMU500 4 輛停 80 m 簡易站剛好齊平", kind: .stop, formation: .emu500Quad, platform: "simple80", stopPolicy: .headAt, headCm: 0, boardingPassengers: 0, alightingPassengers: 0),
        TraDockingScenario(id: "S09", title: "EMU900 10 輛臺北尖峰第 4–6 車瓶頸與看板引導", kind: .crowd, formation: .emu900Commuter, platform: "taipeiPeak240", stopPolicy: .centered, headCm: 0, boardingPassengers: 900, alightingPassengers: 300),
        TraDockingScenario(id: "S10", title: "EMU3000 尖峰大站騰雲座艙分流", kind: .crowd, formation: .emu3000Express, platform: "bigStation260", stopPolicy: .centered, headCm: 0, boardingPassengers: 600, alightingPassengers: 200),
        TraDockingScenario(id: "S11", title: "EMU800 區間快端部樓梯月台前段擁擠", kind: .crowd, formation: .emu800Commuter, platform: "endStair180", stopPolicy: .centered, headCm: 0, boardingPassengers: 500, alightingPassengers: 150),
        TraDockingScenario(id: "S12", title: "推拉式自強號 300 m 月台機車不設候車格", kind: .crowd, formation: .ppChuKuang12, platform: "ppLong300", stopPolicy: .centered, headCm: 0, boardingPassengers: 480, alightingPassengers: 120),
    ]

    static let standardCases: [TraDoorStandardCase] = [
        TraDoorStandardCase(id: "C01", scenario: "S01", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "allDoorsOpen vehicles=12 openCars=12/12 doors=24/24 closed=- overhang=0/0 accessible=7:ramp gap=150 business=6:on"),
        TraDoorStandardCase(id: "C02", scenario: "S02", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "allDoorsOpen vehicles=8 openCars=8/8 doors=24/24 closed=- overhang=0/0 accessible=5:ramp gap=250 business=-"),
        TraDoorStandardCase(id: "C03", scenario: "S03", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "allDoorsOpen vehicles=14 openCars=12/12 doors=24/24 closed=- overhang=0/0 accessible=13:level gap=9550 business=-"),
        TraDoorStandardCase(id: "C04", scenario: "S04", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "rejected(overhang,accessibleOff) vehicles=14 openCars=0/12 doors=0/24 closed=all overhang=6300/6300 accessible=13:off gap=- business=-"),
        TraDoorStandardCase(id: "C05", scenario: "S05", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "selectiveDoorOperation vehicles=12 openCars=10/12 doors=20/24 closed=1,12 overhang=2000/2000 accessible=7:ramp gap=650 business=6:on"),
        TraDoorStandardCase(id: "C06", scenario: "S06", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "rejected(overhang) vehicles=12 openCars=0/12 doors=0/24 closed=all overhang=3000/3000 accessible=7:ramp gap=450 business=6:off"),
        TraDoorStandardCase(id: "C07", scenario: "S07", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "allDoorsOpen vehicles=8 openCars=8/8 doors=14/14 closed=- overhang=600/600 accessible=4:ramp gap=- business=-"),
        TraDoorStandardCase(id: "C08", scenario: "S08", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "allDoorsOpen vehicles=4 openCars=4/4 doors=12/12 closed=- overhang=0/0 accessible=2:ramp gap=- business=-"),
        TraDoorStandardCase(id: "C09", scenario: "S09", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "crowd doors=30 unguided=108s@car4 guided=77s@car4 dwell=116/85 saved=31s improve=287‰ overload=1787/1281‰"),
        TraDoorStandardCase(id: "C10", scenario: "S10", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "crowd doors=24 unguided=105s@car5 guided=81s@car5 dwell=113/89 saved=24s improve=228‰ overload=1566/1214‰"),
        TraDoorStandardCase(id: "C11", scenario: "S11", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "crowd doors=24 unguided=69s@car1 guided=51s@car1 dwell=77/59 saved=18s improve=260‰ overload=1682/1243‰"),
        TraDoorStandardCase(id: "C12", scenario: "S12", platformLengthOverrideCm: nil, boardingOverride: nil, expected: "crowd doors=24 unguided=67s@car7 guided=56s@car7 dwell=75/64 saved=11s improve=164‰ overload=1336/1120‰"),
        TraDoorStandardCase(id: "C13", scenario: "S05", platformLengthOverrideCm: 19_998, boardingOverride: nil, expected: "rejected(overhang) vehicles=12 openCars=0/12 doors=0/24 closed=all overhang=2001/2001 accessible=7:ramp gap=651 business=6:off"),
        TraDoorStandardCase(id: "C14", scenario: "S09", platformLengthOverrideCm: nil, boardingOverride: 120, expected: "crowd doors=30 unguided=28s@car4 guided=24s@car4 dwell=36/32 saved=4s improve=142‰ overload=1300/1107‰"),
        TraDoorStandardCase(id: "C15", scenario: "S07", platformLengthOverrideCm: 12_000, boardingOverride: nil, expected: "selectiveDoorOperation vehicles=8 openCars=6/8 doors=12/14 closed=1,8 overhang=2100/2100 accessible=4:level gap=- business=-"),
        TraDoorStandardCase(id: "C16", scenario: "S07", platformLengthOverrideCm: 14_999, boardingOverride: nil, expected: "allDoorsOpen vehicles=8 openCars=8/8 doors=14/14 closed=- overhang=601/600 accessible=4:ramp gap=- business=-"),
    ]

    static func carType(id: String) -> TraCarType? {
        carTypes.first { $0.id == id }
    }

    static func formation(_ id: TraFormationID) -> TraFormation? {
        formations.first { $0.id == id }
    }

    static func platform(id: String) -> TraPlatform? {
        platforms.first { $0.id == id }
    }

    static func gradeRule(for grade: TraPlatformGrade) -> TraPlatformGradeRule? {
        grades.first { $0.grade == grade }
    }

    static func scenario(id: String) -> TraDockingScenario? {
        scenarios.first { $0.id == id }
    }
}
