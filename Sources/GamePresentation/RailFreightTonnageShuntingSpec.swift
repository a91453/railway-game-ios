import Foundation

// MARK: - Decision 1562: RAIL-FREIGHT-TONNAGE-RULING-GRADE-SHUNTING-SPEC

/// Decision 1562: the integer contract for how heavy a freight train one
/// locomotive may take over a corridor's ruling grade, when a helper
/// (banker or second locomotive) is added, when the train must be split,
/// when an axle load keeps it off a line, and whether the consist may be
/// shunted into a private siding (port, quarry, cement silo, timber yard).
///
/// - Ruling grade: the corridor's steepest sustained grade plus the
///   equivalent grade of its sharpest curve (`curveFactor / radius`, rounded
///   up), in permille.
/// - Rating: a Davis-style basic resistance plus the exact gravity term per
///   permille gives the resistance of one tonne in micronewtons; the
///   locomotive's tractive effort divided by it is the heaviest whole train,
///   and the locomotive's own mass is taken off (train mass = locomotive +
///   wagons).
/// - Rain and snow reduce adhesion: the rating is scaled by a permille and
///   floored. A helper adds its own reduced rating.
/// - The siding gate checks effective length, the buffer-stop margin of bulk
///   and dangerous cargo, axle load, the 25 km/h propelling and 15 km/h
///   yard-entry caps, and how long a level crossing stays closed.
///
/// Pure values, no floating point: ``RailFreightShuntingEngine`` computes
/// every verdict from these numbers, and
/// `tools/freight-study/rail_freight_tonnage_shunting_audit.py` recomputes
/// the 16 reference cases from this file's text. Every number says where it
/// comes from (``FreightTonnageSourceLevel``); the `gameDefault` ones are
/// the decision's pending list.

/// Where a number comes from.
enum FreightTonnageSourceLevel: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Physics or arithmetic: unit conversions, the standard gravity, sums.
    case exactMath
    /// The game's own simulated value, not yet calibrated against real
    /// operating documents.
    case gameDefault
}

/// One named number of the decision, with its source.
struct FreightTonnageConstant: Sendable, Equatable, Hashable, Codable {
    let id: String
    let value: Int
    let source: FreightTonnageSourceLevel
    let note: String
}

/// The four regions of the contract.
enum FreightTonnageRegion: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case taiwan
    case hongKong
    case japan
    case finland
}

/// Track gauge; it picks the curve-resistance factor.
enum FreightTonnageGauge: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case narrow762
    case cape1067
    case standard1435
    case broad1524
}

/// Rail condition; it picks the adhesion permille.
enum FreightTonnageWeather: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case dry
    case typhoonRain
    case arcticSnowIce
}

/// What the wagons carry; it picks the buffer-stop margin in a siding.
enum FreightTonnageCargoClass: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case cementBulk
    case aggregate
    case timber
    case ore
    case container
    case hazardous
}

/// A simulated locomotive class (all values `gameDefault`).
struct FreightTonnageLocomotive: Sendable, Equatable, Hashable, Codable {
    let id: String
    let region: FreightTonnageRegion
    let gauge: FreightTonnageGauge
    let nameZh: String
    /// Service mass, metric tons.
    let massTons: Int
    let axles: Int
    /// Continuous tractive effort at the ruling-grade speed, kilonewtons.
    let tractiveEffortKN: Int
    let lengthM: Int
    let source: FreightTonnageSourceLevel
}

/// A simulated wagon type (all values `gameDefault`).
struct FreightTonnageWagon: Sendable, Equatable, Hashable, Codable {
    let id: String
    let region: FreightTonnageRegion
    let gauge: FreightTonnageGauge
    let nameZh: String
    let cargo: FreightTonnageCargoClass
    let axles: Int
    let tareTons: Int
    let payloadCapacityTons: Int
    let lengthM: Int
    let source: FreightTonnageSourceLevel
}

/// A freight corridor with its ruling grade, sharpest curve and the helper
/// locomotive stationed on it (if any).
struct FreightTonnageCorridor: Sendable, Equatable, Hashable, Codable {
    let id: String
    let region: FreightTonnageRegion
    let gauge: FreightTonnageGauge
    let nameZh: String
    /// Steepest sustained grade, permille (rounded up to a whole permille).
    let maxGradePermille: Int
    /// Sharpest curve on the ruling grade, metres.
    let minCurveRadiusM: Int
    /// Speed the rating is computed at, km/h.
    let rulingSpeedKmh: Int
    /// Heaviest axle the line takes, kilograms.
    let axleLoadLimitKg: Int
    /// The helper (banker or second locomotive) stationed here, or nil.
    let helperLocomotiveId: String?
    /// Whether the corridor has a yard where a train may be divided.
    let splitAllowed: Bool
    let source: FreightTonnageSourceLevel
}

/// A private siding at a port, quarry, cement silo or timber yard.
struct RailFreightShuntingSiding: Sendable, Equatable, Hashable, Codable {
    let id: String
    let region: FreightTonnageRegion
    let gauge: FreightTonnageGauge
    let nameZh: String
    let effectiveLengthM: Int
    let axleLoadLimitKg: Int
    /// Width of the level crossing the propelling movement occupies; 0 when
    /// there is none.
    let levelCrossingWidthM: Int
    let source: FreightTonnageSourceLevel
}

/// The tables the engine looks ids up in.
struct FreightTonnageCatalog: Sendable, Equatable, Hashable, Codable {
    let locomotives: [FreightTonnageLocomotive]
    let wagons: [FreightTonnageWagon]
    let corridors: [FreightTonnageCorridor]
    let sidings: [RailFreightShuntingSiding]

    static let standard = FreightTonnageCatalog(
        locomotives: FreightTonnageRegistry.locomotives,
        wagons: FreightTonnageRegistry.wagons,
        corridors: FreightTonnageRegistry.corridors,
        sidings: FreightTonnageRegistry.sidings
    )
}

/// One train to judge: a homogeneous rake behind one lead locomotive, run
/// over a corridor and propelled into a siding.
struct FreightTonnageRequest: Sendable, Equatable, Hashable, Codable {
    let corridorId: String
    let leadLocomotiveId: String
    let wagonId: String
    let wagonCount: Int
    let payloadTonsPerWagon: Int
    let weather: FreightTonnageWeather
    let sidingId: String
    let pushSpeedKmh: Int
    let yardEntrySpeedKmh: Int
}

/// The traction verdict, in the order it is decided.
enum FreightTonnageVerdict: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// A locomotive or a wagon is heavier per axle than the corridor takes.
    case axleLoadExceeded
    /// The lead locomotive alone is enough.
    case singleLocoWithinRating
    /// The corridor's helper makes it enough.
    case requireBankingHelper
    /// Too heavy even with the helper: divide into parts at a yard.
    case splitConsistRequired
    /// Too heavy and no helper or yard to divide it: the train is not run.
    case overRatingRejected
}

/// Which vehicle breaks the corridor's axle-load limit (first one wins).
enum FreightTonnageAxleCheck: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case ok
    case lead
    case helper
    case wagon
}

/// The siding gate's verdict, in the order it is decided.
enum RailFreightShuntingVerdict: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case clear
    /// The train never runs (axle load or rating), so it never reaches the siding.
    case notReached
    case sidingAxleLoadExceeded
    case consistTooLongForSiding
    case bufferStopMarginShort
    case pushSpeedTooHigh
    case yardEntrySpeedTooHigh
    /// The level crossing would stay closed too long: propel in cuts.
    case crossingCutRequired
}

/// Everything the engine works out for one request.
struct FreightTonnageResult: Sendable, Equatable, Hashable, Codable {
    let region: FreightTonnageRegion
    let corridorId: String
    let leadLocomotiveId: String
    let weather: FreightTonnageWeather
    let equivalentGradePermille: Int
    let ratedSingleTons: Int
    let adhesionPermille: Int
    let effectiveSingleTons: Int
    let combinedTons: Int
    let trailingTons: Int
    let axleCheck: FreightTonnageAxleCheck
    let verdict: FreightTonnageVerdict
    /// The helper used, or nil.
    let helperLocomotiveId: String?
    /// Parts the train runs in; 0 when it does not run.
    let parts: Int
    let sidingId: String
    /// Lead locomotive and the longest part's wagons; 0 when not reached.
    let consistLengthM: Int
    let shunting: RailFreightShuntingVerdict
    let crossingOccupancySeconds: Int
    let crossingCuts: Int
    let shuntingWorkSeconds: Int
}

/// One of the 12 situations.
struct FreightTonnageScenario: Sendable, Equatable, Hashable, Codable {
    let id: String
    let region: FreightTonnageRegion
    let titleZh: String
    let caseIds: [String]
}

/// One of the 16 reference cases, with its canonical line.
struct FreightTonnageAuditCase: Sendable, Equatable, Hashable, Codable {
    let id: String
    let scenarioId: String
    let request: FreightTonnageRequest
    let expectedLine: String
}

/// One assumption of the contract: `exactMath` ones are invariants,
/// `gameDefault` ones wait for calibration.
struct FreightTonnagePendingAssumption: Sendable, Equatable, Hashable, Codable {
    let id: String
    let source: FreightTonnageSourceLevel
    let summary: String
}

/// Why a request or a table entry is refused.
enum RailFreightShuntingError: Error, Sendable, Equatable, Hashable {
    case unknownLocomotive(String)
    case unknownWagon(String)
    case unknownCorridor(String)
    case unknownSiding(String)
    case gaugeMismatch(String)
    case regionMismatch(String)
    case invalidLocomotive(String)
    case invalidWagon(String)
    case invalidCorridor(String)
    case invalidSiding(String)
    case invalidRequest(String)
}

// MARK: - The registry

enum FreightTonnageRegistry {
    // Exact arithmetic.
    static let gravityMicroNewtonPerTonnePerPermille = 9_806_650
    static let microNewtonPerKiloNewton = 1_000_000_000
    static let microNewtonPerMilliNewton = 1000
    static let kilogramsPerTonne = 1000
    static let permilleWhole = 1000
    static let metresPerKilometre = 1000
    static let secondsPerHour = 3600
    static let adhesionDryPermille = 1000

    // Game defaults.
    static let davisAMilliNewtonPerTonne = 12_000
    static let davisBMilliNewtonPerTonnePerKmh = 100
    static let davisCMilliNewtonPerTonnePerKmhSquared = 2
    static let curveFactorNarrow762 = 600
    static let curveFactorCape1067 = 800
    static let curveFactorStandard1435 = 700
    static let curveFactorBroad1524 = 700
    static let adhesionTyphoonRainPermille = 850
    static let adhesionArcticSnowIcePermille = 800
    static let maxPushShuntSpeedKmh = 25
    static let maxYardEntrySpeedKmh = 15
    static let crossingOccupancyLimitSeconds = 120
    static let bufferMarginHazardousM = 20
    static let bufferMarginBulkM = 10
    static let bufferMarginContainerM = 0
    static let helperAttachSeconds = 420
    static let helperDetachSeconds = 300
    static let splitPartExtraSeconds = 1800
    static let sidingSpotSeconds = 900
    static let crossingCutExtraSeconds = 300
    static let gradeCeilingPermille = 100
    static let curveRadiusFloorM = 30
    static let tractiveEffortCeilingKN = 2000
    static let wagonCountCeiling = 120
    static let speedCeilingKmh = 160

    static let constants: [FreightTonnageConstant] = [
        FreightTonnageConstant(id: "gravityMicroNewtonPerTonnePerPermille", value: 9_806_650, source: .exactMath, note: "standard gravity 9.80665 m/s2: one tonne on one permille pulls back 9.80665 N"),
        FreightTonnageConstant(id: "microNewtonPerKiloNewton", value: 1_000_000_000, source: .exactMath, note: "kN to micronewton"),
        FreightTonnageConstant(id: "microNewtonPerMilliNewton", value: 1000, source: .exactMath, note: "mN to micronewton"),
        FreightTonnageConstant(id: "kilogramsPerTonne", value: 1000, source: .exactMath, note: "metric ton to kilogram"),
        FreightTonnageConstant(id: "permilleWhole", value: 1000, source: .exactMath, note: "permille scale"),
        FreightTonnageConstant(id: "metresPerKilometre", value: 1000, source: .exactMath, note: "km to m"),
        FreightTonnageConstant(id: "secondsPerHour", value: 3600, source: .exactMath, note: "hour to second"),
        FreightTonnageConstant(id: "adhesionDryPermille", value: 1000, source: .exactMath, note: "dry rail is the baseline: no reduction"),
        FreightTonnageConstant(id: "davisAMilliNewtonPerTonne", value: 12_000, source: .gameDefault, note: "Davis-style constant term of freight basic resistance"),
        FreightTonnageConstant(id: "davisBMilliNewtonPerTonnePerKmh", value: 100, source: .gameDefault, note: "Davis-style speed term"),
        FreightTonnageConstant(id: "davisCMilliNewtonPerTonnePerKmhSquared", value: 2, source: .gameDefault, note: "Davis-style speed-squared term"),
        FreightTonnageConstant(id: "curveFactorNarrow762", value: 600, source: .gameDefault, note: "curve resistance factor, 762 mm"),
        FreightTonnageConstant(id: "curveFactorCape1067", value: 800, source: .gameDefault, note: "curve resistance factor, 1067 mm"),
        FreightTonnageConstant(id: "curveFactorStandard1435", value: 700, source: .gameDefault, note: "curve resistance factor, 1435 mm"),
        FreightTonnageConstant(id: "curveFactorBroad1524", value: 700, source: .gameDefault, note: "curve resistance factor, 1524 mm"),
        FreightTonnageConstant(id: "adhesionTyphoonRainPermille", value: 850, source: .gameDefault, note: "typhoon and heavy rain"),
        FreightTonnageConstant(id: "adhesionArcticSnowIcePermille", value: 800, source: .gameDefault, note: "arctic snow and ice"),
        FreightTonnageConstant(id: "maxPushShuntSpeedKmh", value: 25, source: .gameDefault, note: "propelling movement cap"),
        FreightTonnageConstant(id: "maxYardEntrySpeedKmh", value: 15, source: .gameDefault, note: "entering the private yard"),
        FreightTonnageConstant(id: "crossingOccupancyLimitSeconds", value: 120, source: .gameDefault, note: "longest a level crossing stays closed for one cut"),
        FreightTonnageConstant(id: "bufferMarginHazardousM", value: 20, source: .gameDefault, note: "clear metres before the buffer stop, dangerous goods"),
        FreightTonnageConstant(id: "bufferMarginBulkM", value: 10, source: .gameDefault, note: "cement, aggregate, timber, ore"),
        FreightTonnageConstant(id: "bufferMarginContainerM", value: 0, source: .gameDefault, note: "containers"),
        FreightTonnageConstant(id: "helperAttachSeconds", value: 420, source: .gameDefault, note: "attach the helper"),
        FreightTonnageConstant(id: "helperDetachSeconds", value: 300, source: .gameDefault, note: "cut the helper off at the summit or yard throat"),
        FreightTonnageConstant(id: "splitPartExtraSeconds", value: 1800, source: .gameDefault, note: "each part beyond the first"),
        FreightTonnageConstant(id: "sidingSpotSeconds", value: 900, source: .gameDefault, note: "propel and spot the wagons in the siding"),
        FreightTonnageConstant(id: "crossingCutExtraSeconds", value: 300, source: .gameDefault, note: "each crossing cut beyond the first"),
        FreightTonnageConstant(id: "gradeCeilingPermille", value: 100, source: .gameDefault, note: "steepest grade the engine accepts"),
        FreightTonnageConstant(id: "curveRadiusFloorM", value: 30, source: .gameDefault, note: "sharpest curve the engine accepts"),
        FreightTonnageConstant(id: "tractiveEffortCeilingKN", value: 2000, source: .gameDefault, note: "input ceiling"),
        FreightTonnageConstant(id: "wagonCountCeiling", value: 120, source: .gameDefault, note: "input ceiling"),
        FreightTonnageConstant(id: "speedCeilingKmh", value: 160, source: .gameDefault, note: "input ceiling"),
    ]

    static let locomotives: [FreightTonnageLocomotive] = [
        FreightTonnageLocomotive(id: "traR100", region: .taiwan, gauge: .cape1067, nameZh: "台鐵 R100 柴電機車（模擬）", massTons: 60, axles: 4, tractiveEffortKN: 150, lengthM: 14, source: .gameDefault),
        FreightTonnageLocomotive(id: "traR200", region: .taiwan, gauge: .cape1067, nameZh: "台鐵 R200 柴電機車（模擬）", massTons: 96, axles: 6, tractiveEffortKN: 280, lengthM: 20, source: .gameDefault),
        FreightTonnageLocomotive(id: "traE200", region: .taiwan, gauge: .cape1067, nameZh: "台鐵 E200 電力機車（模擬）", massTons: 96, axles: 6, tractiveEffortKN: 240, lengthM: 17, source: .gameDefault),
        FreightTonnageLocomotive(id: "traE500", region: .taiwan, gauge: .cape1067, nameZh: "台鐵 E500 電力機車（模擬）", massTons: 96, axles: 6, tractiveEffortKN: 300, lengthM: 19, source: .gameDefault),
        FreightTonnageLocomotive(id: "afrDiesel", region: .taiwan, gauge: .narrow762, nameZh: "阿里山林業鐵路柴油機車（模擬）", massTons: 28, axles: 4, tractiveEffortKN: 70, lengthM: 10, source: .gameDefault),
        FreightTonnageLocomotive(id: "vrSr2", region: .finland, gauge: .broad1524, nameZh: "芬蘭 Sr2 電力機車（模擬）", massTons: 84, axles: 4, tractiveEffortKN: 250, lengthM: 19, source: .gameDefault),
        FreightTonnageLocomotive(id: "vrSr3", region: .finland, gauge: .broad1524, nameZh: "芬蘭 Sr3 電力機車（模擬）", massTons: 90, axles: 4, tractiveEffortKN: 300, lengthM: 19, source: .gameDefault),
        FreightTonnageLocomotive(id: "jrfEF210", region: .japan, gauge: .cape1067, nameZh: "日本 EF210 電力機車（模擬）", massTons: 100, axles: 6, tractiveEffortKN: 230, lengthM: 18, source: .gameDefault),
        FreightTonnageLocomotive(id: "jrfEH500", region: .japan, gauge: .cape1067, nameZh: "日本 EH500 電力機車（模擬）", massTons: 134, axles: 8, tractiveEffortKN: 320, lengthM: 25, source: .gameDefault),
        FreightTonnageLocomotive(id: "hkSandboxDiesel", region: .hongKong, gauge: .standard1435, nameZh: "港區沙盒柴電機車（模擬）", massTons: 100, axles: 6, tractiveEffortKN: 250, lengthM: 18, source: .gameDefault),
    ]

    static let wagons: [FreightTonnageWagon] = [
        FreightTonnageWagon(id: "twCementHopper", region: .taiwan, gauge: .cape1067, nameZh: "台鐵散裝水泥車（模擬）", cargo: .cementBulk, axles: 4, tareTons: 22, payloadCapacityTons: 40, lengthM: 12, source: .gameDefault),
        FreightTonnageWagon(id: "twAggregateHopper", region: .taiwan, gauge: .narrow762, nameZh: "阿里山建材料車（模擬）", cargo: .aggregate, axles: 4, tareTons: 5, payloadCapacityTons: 8, lengthM: 9, source: .gameDefault),
        FreightTonnageWagon(id: "jpKoki", region: .japan, gauge: .cape1067, nameZh: "コキ形貨櫃車（模擬）", cargo: .container, axles: 4, tareTons: 19, payloadCapacityTons: 21, lengthM: 20, source: .gameDefault),
        FreightTonnageWagon(id: "fiTimberWagon", region: .finland, gauge: .broad1524, nameZh: "芬蘭木材車（模擬）", cargo: .timber, axles: 4, tareTons: 24, payloadCapacityTons: 66, lengthM: 20, source: .gameDefault),
        FreightTonnageWagon(id: "fiOreHopper", region: .finland, gauge: .broad1524, nameZh: "芬蘭礦砂車（模擬）", cargo: .ore, axles: 4, tareTons: 25, payloadCapacityTons: 75, lengthM: 14, source: .gameDefault),
        FreightTonnageWagon(id: "hkTankWagon", region: .hongKong, gauge: .standard1435, nameZh: "港區油罐車（模擬）", cargo: .hazardous, axles: 4, tareTons: 25, payloadCapacityTons: 45, lengthM: 15, source: .gameDefault),
    ]

    static let corridors: [FreightTonnageCorridor] = [
        FreightTonnageCorridor(id: "twNorthLinkHeping", region: .taiwan, gauge: .cape1067, nameZh: "北迴線和平—蘇澳新", maxGradePermille: 10, minCurveRadiusM: 400, rulingSpeedKmh: 40, axleLoadLimitKg: 18_000, helperLocomotiveId: "traE500", splitAllowed: true, source: .gameDefault),
        FreightTonnageCorridor(id: "twSuaoPortBranch", region: .taiwan, gauge: .cape1067, nameZh: "蘇澳—蘇澳港支線", maxGradePermille: 12, minCurveRadiusM: 300, rulingSpeedKmh: 30, axleLoadLimitKg: 18_000, helperLocomotiveId: nil, splitAllowed: false, source: .gameDefault),
        FreightTonnageCorridor(id: "twAlishanMaterials", region: .taiwan, gauge: .narrow762, nameZh: "阿里山建材線（嘉義—奮起湖）", maxGradePermille: 62, minCurveRadiusM: 40, rulingSpeedKmh: 15, axleLoadLimitKg: 7000, helperLocomotiveId: "afrDiesel", splitAllowed: true, source: .gameDefault),
        FreightTonnageCorridor(id: "twWestFlat", region: .taiwan, gauge: .cape1067, nameZh: "西部幹線平原段", maxGradePermille: 5, minCurveRadiusM: 800, rulingSpeedKmh: 60, axleLoadLimitKg: 18_000, helperLocomotiveId: nil, splitAllowed: false, source: .gameDefault),
        FreightTonnageCorridor(id: "twLegacyBranch", region: .taiwan, gauge: .cape1067, nameZh: "老舊支線（沙盒）", maxGradePermille: 15, minCurveRadiusM: 200, rulingSpeedKmh: 30, axleLoadLimitKg: 15_000, helperLocomotiveId: nil, splitAllowed: false, source: .gameDefault),
        FreightTonnageCorridor(id: "jpTokaidoFreight", region: .japan, gauge: .cape1067, nameZh: "東海道本線貨物", maxGradePermille: 10, minCurveRadiusM: 400, rulingSpeedKmh: 50, axleLoadLimitKg: 16_800, helperLocomotiveId: nil, splitAllowed: false, source: .gameDefault),
        FreightTonnageCorridor(id: "jpSanyoSenohachi", region: .japan, gauge: .cape1067, nameZh: "山陽本線瀬野—八本松", maxGradePermille: 23, minCurveRadiusM: 300, rulingSpeedKmh: 40, axleLoadLimitKg: 16_800, helperLocomotiveId: "jrfEF210", splitAllowed: false, source: .gameDefault),
        FreightTonnageCorridor(id: "fiRovaniemiTimber", region: .finland, gauge: .broad1524, nameZh: "羅瓦涅米—凱米耶爾維木材線", maxGradePermille: 10, minCurveRadiusM: 500, rulingSpeedKmh: 50, axleLoadLimitKg: 22_500, helperLocomotiveId: "vrSr3", splitAllowed: true, source: .gameDefault),
        FreightTonnageCorridor(id: "fiRovaniemiOre", region: .finland, gauge: .broad1524, nameZh: "羅瓦涅米礦砂線（沙盒）", maxGradePermille: 8, minCurveRadiusM: 600, rulingSpeedKmh: 40, axleLoadLimitKg: 25_000, helperLocomotiveId: "vrSr3", splitAllowed: true, source: .gameDefault),
        FreightTonnageCorridor(id: "hkEastRailFreight", region: .hongKong, gauge: .standard1435, nameZh: "東鐵線紅磡—羅湖貨運（沙盒）", maxGradePermille: 8, minCurveRadiusM: 400, rulingSpeedKmh: 45, axleLoadLimitKg: 20_000, helperLocomotiveId: nil, splitAllowed: false, source: .gameDefault),
    ]

    static let sidings: [RailFreightShuntingSiding] = [
        RailFreightShuntingSiding(id: "twHepingCementSilo", region: .taiwan, gauge: .cape1067, nameZh: "和平水泥廠專用側線", effectiveLengthM: 540, axleLoadLimitKg: 18_000, levelCrossingWidthM: 0, source: .gameDefault),
        RailFreightShuntingSiding(id: "twSuaoPortQuay", region: .taiwan, gauge: .cape1067, nameZh: "蘇澳港碼頭側線", effectiveLengthM: 360, axleLoadLimitKg: 18_000, levelCrossingWidthM: 12, source: .gameDefault),
        RailFreightShuntingSiding(id: "twFenqihuMaterialsYard", region: .taiwan, gauge: .narrow762, nameZh: "奮起湖建材料場", effectiveLengthM: 100, axleLoadLimitKg: 7000, levelCrossingWidthM: 6, source: .gameDefault),
        RailFreightShuntingSiding(id: "twLegacyBranchYard", region: .taiwan, gauge: .cape1067, nameZh: "老舊支線貨場（沙盒）", effectiveLengthM: 300, axleLoadLimitKg: 15_000, levelCrossingWidthM: 0, source: .gameDefault),
        RailFreightShuntingSiding(id: "twWestFlatYard", region: .taiwan, gauge: .cape1067, nameZh: "西部幹線貨場", effectiveLengthM: 600, axleLoadLimitKg: 18_000, levelCrossingWidthM: 0, source: .gameDefault),
        RailFreightShuntingSiding(id: "jpNagoyaFreightTerminal", region: .japan, gauge: .cape1067, nameZh: "名古屋貨物ターミナル著發線", effectiveLengthM: 540, axleLoadLimitKg: 16_800, levelCrossingWidthM: 0, source: .gameDefault),
        RailFreightShuntingSiding(id: "jpHiroshimaFreightTerminal", region: .japan, gauge: .cape1067, nameZh: "広島貨物ターミナル著發線", effectiveLengthM: 560, axleLoadLimitKg: 16_800, levelCrossingWidthM: 0, source: .gameDefault),
        RailFreightShuntingSiding(id: "fiRovaniemiTimberYard", region: .finland, gauge: .broad1524, nameZh: "羅瓦涅米木材裝車場", effectiveLengthM: 700, axleLoadLimitKg: 22_500, levelCrossingWidthM: 10, source: .gameDefault),
        RailFreightShuntingSiding(id: "fiOreLoadingSiding", region: .finland, gauge: .broad1524, nameZh: "礦砂裝車側線（沙盒）", effectiveLengthM: 300, axleLoadLimitKg: 25_000, levelCrossingWidthM: 0, source: .gameDefault),
        RailFreightShuntingSiding(id: "hkHungHomFreightYard", region: .hongKong, gauge: .standard1435, nameZh: "紅磡貨場（沙盒）", effectiveLengthM: 450, axleLoadLimitKg: 20_000, levelCrossingWidthM: 8, source: .gameDefault),
    ]

    static let pendingAssumptions: [FreightTonnagePendingAssumption] = [
        FreightTonnagePendingAssumption(id: "X1-total-mass", source: .exactMath, summary: "train mass = locomotive mass + wagon gross mass; the rating is the heaviest whole train minus the locomotive"),
        FreightTonnagePendingAssumption(id: "X2-grade-resistance", source: .exactMath, summary: "one permille costs 9.80665 N per tonne, held as 9806650 micronewton; floors only at the final division"),
        FreightTonnagePendingAssumption(id: "X3-helper-sum", source: .exactMath, summary: "a helper adds its own adhesion-reduced rating; two of a class make exactly twice one"),
        FreightTonnagePendingAssumption(id: "X4-adhesion-floor", source: .exactMath, summary: "reduced rating = rating * adhesion / 1000, floored, never above the dry rating"),
        FreightTonnagePendingAssumption(id: "X5-siding-invariants", source: .exactMath, summary: "consist length plus buffer margin within effective length; gross per axle within the axle limit"),
        FreightTonnagePendingAssumption(id: "P1-davis-coefficients", source: .gameDefault, summary: "basic resistance 12000 + 100 v + 2 v2 mN per tonne, not fitted to measured freight runs"),
        FreightTonnagePendingAssumption(id: "P2-curve-factors", source: .gameDefault, summary: "curve factor 600, 800, 700, 700 for 762, 1067, 1435, 1524 mm, rounded up per curve"),
        FreightTonnagePendingAssumption(id: "P3-locomotive-table", source: .gameDefault, summary: "mass, axles, tractive effort and length of the ten simulated classes"),
        FreightTonnagePendingAssumption(id: "P4-wagon-table", source: .gameDefault, summary: "tare, payload and length of the six simulated wagon types"),
        FreightTonnagePendingAssumption(id: "P5-corridor-table", source: .gameDefault, summary: "grades, curves, ruling speeds, axle limits, helper stationing and split yards of the ten corridors"),
        FreightTonnagePendingAssumption(id: "P6-siding-table", source: .gameDefault, summary: "effective lengths, axle limits and crossing widths of the ten sidings"),
        FreightTonnagePendingAssumption(id: "P7-adhesion-factors", source: .gameDefault, summary: "typhoon rain 850 and arctic snow and ice 800 permille"),
        FreightTonnagePendingAssumption(id: "P8-shunting-caps", source: .gameDefault, summary: "25 km/h propelling, 15 km/h yard entry, 120 s crossing closure"),
        FreightTonnagePendingAssumption(id: "P9-buffer-margins", source: .gameDefault, summary: "20 m dangerous goods, 10 m bulk, 0 m containers"),
        FreightTonnagePendingAssumption(id: "P10-work-durations", source: .gameDefault, summary: "helper 420 + 300 s, 1800 s a further part, 900 s spotting, 300 s a further crossing cut"),
        FreightTonnagePendingAssumption(id: "P11-input-ceilings", source: .gameDefault, summary: "grade 100 permille, radius 30 m, effort 2000 kN, 120 wagons, 160 km/h"),
    ]

    static let standardScenarios: [FreightTonnageScenario] = [
        FreightTonnageScenario(id: "s01-heping-r200-single", region: .taiwan, titleZh: "台鐵東部和平水泥 R200 單機達標", caseIds: ["ft-01-heping-r200-single"]),
        FreightTonnageScenario(id: "s02-northlink-e500-heavy", region: .taiwan, titleZh: "E500 重載水泥列過北迴坡道：雙機與超出雙機定數分段", caseIds: ["ft-02-northlink-e500-helper", "ft-03-northlink-e500-split"]),
        FreightTonnageScenario(id: "s03-typhoon-adhesion-helper", region: .taiwan, titleZh: "颱風豪雨黏著折減觸發補機", caseIds: ["ft-04-typhoon-rain-helper"]),
        FreightTonnageScenario(id: "s04-suao-port-quay", region: .taiwan, titleZh: "蘇澳港碼頭側線：平交道切分與推進超速", caseIds: ["ft-05-suao-quay-crossing-cut", "ft-06-suao-quay-push-overspeed"]),
        FreightTonnageScenario(id: "s05-alishan-materials", region: .taiwan, titleZh: "阿里山建材線 62 千分比推挽補機", caseIds: ["ft-07-alishan-62-permille-helper"]),
        FreightTonnageScenario(id: "s06-legacy-branch-axle", region: .taiwan, titleZh: "軸重超標進入老舊支線拒絕", caseIds: ["ft-08-legacy-branch-axle-reject"]),
        FreightTonnageScenario(id: "s07-west-flat-single-reject", region: .taiwan, titleZh: "平地單機超限且無補機無分段：拒絕發車", caseIds: ["ft-09-west-flat-over-rating-reject"]),
        FreightTonnageScenario(id: "s08-rovaniemi-sr3-timber", region: .finland, titleZh: "芬蘭 Sr3 雙機北極木材：乾軌補機、冰雪分段", caseIds: ["ft-10-rovaniemi-sr3-double-timber", "ft-11-rovaniemi-ice-split"]),
        FreightTonnageScenario(id: "s09-ore-buffer-margin", region: .finland, titleZh: "礦砂長編組：車擋餘裕不足", caseIds: ["ft-12-ore-buffer-margin-short"]),
        FreightTonnageScenario(id: "s10-tokaido-siding-boundary", region: .japan, titleZh: "東海道貨物 EF210 26 車剛好、EH500 26 車超出著發線", caseIds: ["ft-13-tokaido-ef210-26-fits", "ft-14-tokaido-eh500-26-too-long"]),
        FreightTonnageScenario(id: "s11-senohachi-banker", region: .japan, titleZh: "瀬野八 EF210 後補機", caseIds: ["ft-15-senohachi-ef210-banker"]),
        FreightTonnageScenario(id: "s12-hk-east-rail-sandbox", region: .hongKong, titleZh: "港區東鐵貨運沙盒：危險品進貨場超速", caseIds: ["ft-16-hk-sandbox-yard-overspeed"]),
    ]

    static let standardAuditCases: [FreightTonnageAuditCase] = [
        FreightTonnageAuditCase(id: "ft-01-heping-r200-single", scenarioId: "s01-heping-r200-single", request: FreightTonnageRequest(corridorId: "twNorthLinkHeping", leadLocomotiveId: "traR200", wagonId: "twCementHopper", wagonCount: 30, payloadTonsPerWagon: 40, weather: .dry, sidingId: "twHepingCementSilo", pushSpeedKmh: 20, yardEntrySpeedKmh: 12), expectedLine: "ft-01-heping-r200-single region=taiwan corridor=twNorthLinkHeping lead=traR200 weather=dry equivGrade=12 ratedSingle=1949 adhesion=1000 effectiveSingle=1949 combined=4044 trailing=1860 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=twHepingCementSilo lengthM=380 shunt=clear crossingSec=0 cuts=1 workSec=900"),
        FreightTonnageAuditCase(id: "ft-02-northlink-e500-helper", scenarioId: "s02-northlink-e500-heavy", request: FreightTonnageRequest(corridorId: "twNorthLinkHeping", leadLocomotiveId: "traE500", wagonId: "twCementHopper", wagonCount: 40, payloadTonsPerWagon: 40, weather: .dry, sidingId: "twHepingCementSilo", pushSpeedKmh: 20, yardEntrySpeedKmh: 12), expectedLine: "ft-02-northlink-e500-helper region=taiwan corridor=twNorthLinkHeping lead=traE500 weather=dry equivGrade=12 ratedSingle=2095 adhesion=1000 effectiveSingle=2095 combined=4190 trailing=2480 axle=ok verdict=requireBankingHelper helper=traE500 parts=1 siding=twHepingCementSilo lengthM=499 shunt=clear crossingSec=0 cuts=1 workSec=1620"),
        FreightTonnageAuditCase(id: "ft-03-northlink-e500-split", scenarioId: "s02-northlink-e500-heavy", request: FreightTonnageRequest(corridorId: "twNorthLinkHeping", leadLocomotiveId: "traE500", wagonId: "twCementHopper", wagonCount: 70, payloadTonsPerWagon: 40, weather: .dry, sidingId: "twHepingCementSilo", pushSpeedKmh: 20, yardEntrySpeedKmh: 12), expectedLine: "ft-03-northlink-e500-split region=taiwan corridor=twNorthLinkHeping lead=traE500 weather=dry equivGrade=12 ratedSingle=2095 adhesion=1000 effectiveSingle=2095 combined=4190 trailing=4340 axle=ok verdict=splitConsistRequired helper=traE500 parts=2 siding=twHepingCementSilo lengthM=439 shunt=clear crossingSec=0 cuts=1 workSec=3420"),
        FreightTonnageAuditCase(id: "ft-04-typhoon-rain-helper", scenarioId: "s03-typhoon-adhesion-helper", request: FreightTonnageRequest(corridorId: "twNorthLinkHeping", leadLocomotiveId: "traR200", wagonId: "twCementHopper", wagonCount: 30, payloadTonsPerWagon: 40, weather: .typhoonRain, sidingId: "twHepingCementSilo", pushSpeedKmh: 20, yardEntrySpeedKmh: 12), expectedLine: "ft-04-typhoon-rain-helper region=taiwan corridor=twNorthLinkHeping lead=traR200 weather=typhoonRain equivGrade=12 ratedSingle=1949 adhesion=850 effectiveSingle=1656 combined=3436 trailing=1860 axle=ok verdict=requireBankingHelper helper=traE500 parts=1 siding=twHepingCementSilo lengthM=380 shunt=clear crossingSec=0 cuts=1 workSec=1620"),
        FreightTonnageAuditCase(id: "ft-05-suao-quay-crossing-cut", scenarioId: "s04-suao-port-quay", request: FreightTonnageRequest(corridorId: "twSuaoPortBranch", leadLocomotiveId: "traR200", wagonId: "twCementHopper", wagonCount: 24, payloadTonsPerWagon: 40, weather: .dry, sidingId: "twSuaoPortQuay", pushSpeedKmh: 8, yardEntrySpeedKmh: 8), expectedLine: "ft-05-suao-quay-crossing-cut region=taiwan corridor=twSuaoPortBranch lead=traR200 weather=dry equivGrade=15 ratedSingle=1612 adhesion=1000 effectiveSingle=1612 combined=1612 trailing=1488 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=twSuaoPortQuay lengthM=308 shunt=crossingCutRequired crossingSec=144 cuts=2 workSec=1200"),
        FreightTonnageAuditCase(id: "ft-06-suao-quay-push-overspeed", scenarioId: "s04-suao-port-quay", request: FreightTonnageRequest(corridorId: "twSuaoPortBranch", leadLocomotiveId: "traR200", wagonId: "twCementHopper", wagonCount: 24, payloadTonsPerWagon: 40, weather: .dry, sidingId: "twSuaoPortQuay", pushSpeedKmh: 30, yardEntrySpeedKmh: 12), expectedLine: "ft-06-suao-quay-push-overspeed region=taiwan corridor=twSuaoPortBranch lead=traR200 weather=dry equivGrade=15 ratedSingle=1612 adhesion=1000 effectiveSingle=1612 combined=1612 trailing=1488 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=twSuaoPortQuay lengthM=308 shunt=pushSpeedTooHigh crossingSec=39 cuts=1 workSec=0"),
        FreightTonnageAuditCase(id: "ft-07-alishan-62-permille-helper", scenarioId: "s05-alishan-materials", request: FreightTonnageRequest(corridorId: "twAlishanMaterials", leadLocomotiveId: "afrDiesel", wagonId: "twAggregateHopper", wagonCount: 8, payloadTonsPerWagon: 8, weather: .dry, sidingId: "twFenqihuMaterialsYard", pushSpeedKmh: 10, yardEntrySpeedKmh: 10), expectedLine: "ft-07-alishan-62-permille-helper region=taiwan corridor=twAlishanMaterials lead=afrDiesel weather=dry equivGrade=77 ratedSingle=63 adhesion=1000 effectiveSingle=63 combined=126 trailing=104 axle=ok verdict=requireBankingHelper helper=afrDiesel parts=1 siding=twFenqihuMaterialsYard lengthM=82 shunt=clear crossingSec=32 cuts=1 workSec=1620"),
        FreightTonnageAuditCase(id: "ft-08-legacy-branch-axle-reject", scenarioId: "s06-legacy-branch-axle", request: FreightTonnageRequest(corridorId: "twLegacyBranch", leadLocomotiveId: "traR100", wagonId: "twCementHopper", wagonCount: 10, payloadTonsPerWagon: 40, weather: .dry, sidingId: "twLegacyBranchYard", pushSpeedKmh: 15, yardEntrySpeedKmh: 10), expectedLine: "ft-08-legacy-branch-axle-reject region=taiwan corridor=twLegacyBranch lead=traR100 weather=dry equivGrade=19 ratedSingle=678 adhesion=1000 effectiveSingle=678 combined=678 trailing=620 axle=wagon verdict=axleLoadExceeded helper=none parts=0 siding=twLegacyBranchYard lengthM=0 shunt=notReached crossingSec=0 cuts=0 workSec=0"),
        FreightTonnageAuditCase(id: "ft-09-west-flat-over-rating-reject", scenarioId: "s07-west-flat-single-reject", request: FreightTonnageRequest(corridorId: "twWestFlat", leadLocomotiveId: "traR100", wagonId: "twCementHopper", wagonCount: 30, payloadTonsPerWagon: 40, weather: .dry, sidingId: "twWestFlatYard", pushSpeedKmh: 15, yardEntrySpeedKmh: 10), expectedLine: "ft-09-west-flat-over-rating-reject region=taiwan corridor=twWestFlat lead=traR100 weather=dry equivGrade=6 ratedSingle=1724 adhesion=1000 effectiveSingle=1724 combined=1724 trailing=1860 axle=ok verdict=overRatingRejected helper=none parts=0 siding=twWestFlatYard lengthM=0 shunt=notReached crossingSec=0 cuts=0 workSec=0"),
        FreightTonnageAuditCase(id: "ft-10-rovaniemi-sr3-double-timber", scenarioId: "s08-rovaniemi-sr3-timber", request: FreightTonnageRequest(corridorId: "fiRovaniemiTimber", leadLocomotiveId: "vrSr3", wagonId: "fiTimberWagon", wagonCount: 30, payloadTonsPerWagon: 66, weather: .dry, sidingId: "fiRovaniemiTimberYard", pushSpeedKmh: 20, yardEntrySpeedKmh: 12), expectedLine: "ft-10-rovaniemi-sr3-double-timber region=finland corridor=fiRovaniemiTimber lead=vrSr3 weather=dry equivGrade=12 ratedSingle=2057 adhesion=1000 effectiveSingle=2057 combined=4114 trailing=2700 axle=ok verdict=requireBankingHelper helper=vrSr3 parts=1 siding=fiRovaniemiTimberYard lengthM=619 shunt=clear crossingSec=114 cuts=1 workSec=1620"),
        FreightTonnageAuditCase(id: "ft-11-rovaniemi-ice-split", scenarioId: "s08-rovaniemi-sr3-timber", request: FreightTonnageRequest(corridorId: "fiRovaniemiTimber", leadLocomotiveId: "vrSr3", wagonId: "fiTimberWagon", wagonCount: 40, payloadTonsPerWagon: 66, weather: .arcticSnowIce, sidingId: "fiRovaniemiTimberYard", pushSpeedKmh: 20, yardEntrySpeedKmh: 12), expectedLine: "ft-11-rovaniemi-ice-split region=finland corridor=fiRovaniemiTimber lead=vrSr3 weather=arcticSnowIce equivGrade=12 ratedSingle=2057 adhesion=800 effectiveSingle=1645 combined=3290 trailing=3600 axle=ok verdict=splitConsistRequired helper=vrSr3 parts=2 siding=fiRovaniemiTimberYard lengthM=419 shunt=clear crossingSec=78 cuts=1 workSec=3420"),
        FreightTonnageAuditCase(id: "ft-12-ore-buffer-margin-short", scenarioId: "s09-ore-buffer-margin", request: FreightTonnageRequest(corridorId: "fiRovaniemiOre", leadLocomotiveId: "vrSr2", wagonId: "fiOreHopper", wagonCount: 20, payloadTonsPerWagon: 75, weather: .dry, sidingId: "fiOreLoadingSiding", pushSpeedKmh: 15, yardEntrySpeedKmh: 10), expectedLine: "ft-12-ore-buffer-margin-short region=finland corridor=fiRovaniemiOre lead=vrSr2 weather=dry equivGrade=10 ratedSingle=2047 adhesion=1000 effectiveSingle=2047 combined=4515 trailing=2000 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=fiOreLoadingSiding lengthM=299 shunt=bufferStopMarginShort crossingSec=0 cuts=1 workSec=0"),
        FreightTonnageAuditCase(id: "ft-13-tokaido-ef210-26-fits", scenarioId: "s10-tokaido-siding-boundary", request: FreightTonnageRequest(corridorId: "jpTokaidoFreight", leadLocomotiveId: "jrfEF210", wagonId: "jpKoki", wagonCount: 26, payloadTonsPerWagon: 21, weather: .dry, sidingId: "jpNagoyaFreightTerminal", pushSpeedKmh: 15, yardEntrySpeedKmh: 10), expectedLine: "ft-13-tokaido-ef210-26-fits region=japan corridor=jpTokaidoFreight lead=jrfEF210 weather=dry equivGrade=12 ratedSingle=1546 adhesion=1000 effectiveSingle=1546 combined=1546 trailing=1040 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=jpNagoyaFreightTerminal lengthM=538 shunt=clear crossingSec=0 cuts=1 workSec=900"),
        FreightTonnageAuditCase(id: "ft-14-tokaido-eh500-26-too-long", scenarioId: "s10-tokaido-siding-boundary", request: FreightTonnageRequest(corridorId: "jpTokaidoFreight", leadLocomotiveId: "jrfEH500", wagonId: "jpKoki", wagonCount: 26, payloadTonsPerWagon: 21, weather: .dry, sidingId: "jpNagoyaFreightTerminal", pushSpeedKmh: 15, yardEntrySpeedKmh: 10), expectedLine: "ft-14-tokaido-eh500-26-too-long region=japan corridor=jpTokaidoFreight lead=jrfEH500 weather=dry equivGrade=12 ratedSingle=2156 adhesion=1000 effectiveSingle=2156 combined=2156 trailing=1040 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=jpNagoyaFreightTerminal lengthM=545 shunt=consistTooLongForSiding crossingSec=0 cuts=1 workSec=0"),
        FreightTonnageAuditCase(id: "ft-15-senohachi-ef210-banker", scenarioId: "s11-senohachi-banker", request: FreightTonnageRequest(corridorId: "jpSanyoSenohachi", leadLocomotiveId: "jrfEF210", wagonId: "jpKoki", wagonCount: 26, payloadTonsPerWagon: 21, weather: .dry, sidingId: "jpHiroshimaFreightTerminal", pushSpeedKmh: 15, yardEntrySpeedKmh: 10), expectedLine: "ft-15-senohachi-ef210-banker region=japan corridor=jpSanyoSenohachi lead=jrfEF210 weather=dry equivGrade=26 ratedSingle=738 adhesion=1000 effectiveSingle=738 combined=1476 trailing=1040 axle=ok verdict=requireBankingHelper helper=jrfEF210 parts=1 siding=jpHiroshimaFreightTerminal lengthM=538 shunt=clear crossingSec=0 cuts=1 workSec=1620"),
        FreightTonnageAuditCase(id: "ft-16-hk-sandbox-yard-overspeed", scenarioId: "s12-hk-east-rail-sandbox", request: FreightTonnageRequest(corridorId: "hkEastRailFreight", leadLocomotiveId: "hkSandboxDiesel", wagonId: "hkTankWagon", wagonCount: 25, payloadTonsPerWagon: 45, weather: .dry, sidingId: "hkHungHomFreightYard", pushSpeedKmh: 20, yardEntrySpeedKmh: 20), expectedLine: "ft-16-hk-sandbox-yard-overspeed region=hongKong corridor=hkEastRailFreight lead=hkSandboxDiesel weather=dry equivGrade=10 ratedSingle=2007 adhesion=1000 effectiveSingle=2007 combined=2007 trailing=1750 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=hkHungHomFreightYard lengthM=393 shunt=yardEntrySpeedTooHigh crossingSec=73 cuts=1 workSec=0"),
    ]
}
