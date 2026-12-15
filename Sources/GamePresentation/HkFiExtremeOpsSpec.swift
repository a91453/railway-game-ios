import Foundation

// Decision 1544: Hong Kong tropical cyclone signals (T3 / T8 / T9 / T10)
// with open-air withdrawal to shelter, the black rainstorm floodgate
// interlock, and Finland's extreme cold point-heater and snowplow guard
// (HK-FI-EXTREME-OPS-SPEC).
//
// Only values: the constants with where each comes from, the valid signal
// codes, the pending assumptions, the twelve Hong Kong and Finland
// scenarios and the sixteen worked cases with their exact output lines.
// The rules are in `HkFiExtremeOpsEngine`. Every quantity is an integer:
// the signal number (`signalCode`), rain in millimetres an hour, water in
// millimetres, temperatures in whole degrees Celsius (`tempC`), snow in
// centimetres, speeds in km/h, line lengths in metres and ratios in
// thousandths (`Permille`). Nothing here is wired into the game yet.

/// Where the rules are set.
public enum HkFiExtremeRegion: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case hongKong
    case finland
}

/// What the track of the segment is exposed to.
public enum HkFiSegmentExposure: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    /// Bored or cut-and-cover tunnel under land.
    case undergroundTunnel
    /// Immersed or bored tunnel under the harbour, the lowest point of a line.
    case crossHarbourTunnel
    /// Open track on the ground.
    case atGrade
    /// Open track on a viaduct.
    case elevatedViaduct
    /// Open track on a bridge over the sea (Tsing Ma, Kap Shui Mun).
    case seaCrossingBridge

    /// Under a roof of earth: wind, snow and frost do not reach the track.
    public var isUnderground: Bool { self == .undergroundTunnel || self == .crossHarbourTunnel }
}

/// Where a number comes from.
public enum HkFiExtremeProvenance: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    /// Follows from the other numbers or a formula; not to be tuned.
    case exactMath
    /// The project's own starting value, to be tuned in play.
    case gameDefault
}

/// The unit a constant is counted in.
public enum HkFiExtremeUnit: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case kmh
    case mmPerHour
    case mm
    case tempC
    case cm
    case permille
}

/// One named constant of the contract.
public struct HkFiExtremeConstant: Sendable, Equatable, Hashable, Codable {
    public let name: String
    public let value: Int
    public let unit: HkFiExtremeUnit
    public let provenance: HkFiExtremeProvenance

    public init(name: String, value: Int, unit: HkFiExtremeUnit, provenance: HkFiExtremeProvenance) {
        self.name = name
        self.value = value
        self.unit = unit
        self.provenance = provenance
    }
}

/// One assumption behind the constants, grouped for tuning.
public struct HkFiPendingAssumption: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let provenance: HkFiExtremeProvenance
    public let titleZh: String
    public let constantNames: [String]

    public init(id: String, provenance: HkFiExtremeProvenance, titleZh: String, constantNames: [String]) {
        self.id = id
        self.provenance = provenance
        self.titleZh = titleZh
        self.constantNames = constantNames
    }
}

/// Which rule a scenario mainly exercises.
public enum HkFiExtremeRule: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case typhoonSignal
    case blackRainstorm
    case winterPoints
    case snowplowGuard
    case sensorGuard
}

/// One real-world extreme weather situation and the worked cases that pin it.
public struct HkFiExtremeScenario: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let region: HkFiExtremeRegion
    public let rule: HkFiExtremeRule
    public let titleZh: String
    public let titleEn: String
    public let caseIDs: [String]

    public init(id: String, region: HkFiExtremeRegion, rule: HkFiExtremeRule, titleZh: String, titleEn: String,
                caseIDs: [String]) {
        self.id = id
        self.region = region
        self.rule = rule
        self.titleZh = titleZh
        self.titleEn = titleEn
        self.caseIDs = caseIDs
    }
}

/// What the dispatcher knows about one segment of a line at one moment.
public struct HkFiExtremeOpsInput: Sendable, Equatable, Hashable, Codable {
    public let region: HkFiExtremeRegion
    public let exposure: HkFiSegmentExposure
    /// The Hong Kong Observatory's tropical cyclone signal in force: 0 (none), 1, 3, 8, 9 or 10.
    public let signalCode: Int
    /// The rain of the last hour, mm/h.
    public let rainfallMmPerHour: Int
    /// The segment's station has low-lying entrances that can flood.
    public let lowLyingStation: Bool
    /// Standing water measured at that station's entrances, mm.
    public let stationWaterDepthMm: Int
    /// Air temperature, whole degrees Celsius.
    public let tempC: Int
    /// Snow lying on the track, cm.
    public let snowDepthCm: Int
    /// A snowplow has cleared the segment since the snow fell.
    public let snowCleared: Bool
    /// The points' heaters answer their resistance check.
    public let pointHeaterOperational: Bool
    /// The next train is routed over a diverging (non-through) road.
    public let divergingRouteRequested: Bool
    /// The segment's normal line speed, km/h.
    public let lineSpeedKmh: Int
    /// The line's length in tunnel, metres.
    public let undergroundLengthM: Int
    /// The line's length in the open (at grade, viaduct, bridge), metres.
    public let openAirLengthM: Int

    public init(region: HkFiExtremeRegion, exposure: HkFiSegmentExposure, signalCode: Int, rainfallMmPerHour: Int,
                lowLyingStation: Bool, stationWaterDepthMm: Int, tempC: Int, snowDepthCm: Int, snowCleared: Bool,
                pointHeaterOperational: Bool, divergingRouteRequested: Bool, lineSpeedKmh: Int,
                undergroundLengthM: Int, openAirLengthM: Int) {
        self.region = region
        self.exposure = exposure
        self.signalCode = signalCode
        self.rainfallMmPerHour = rainfallMmPerHour
        self.lowLyingStation = lowLyingStation
        self.stationWaterDepthMm = stationWaterDepthMm
        self.tempC = tempC
        self.snowDepthCm = snowDepthCm
        self.snowCleared = snowCleared
        self.pointHeaterOperational = pointHeaterOperational
        self.divergingRouteRequested = divergingRouteRequested
        self.lineSpeedKmh = lineSpeedKmh
        self.undergroundLengthM = undergroundLengthM
        self.openAirLengthM = openAirLengthM
    }
}

/// One worked case: an input and the exact line the engine must print for it.
public struct HkFiExtremeAuditCase: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let scenarioID: String
    public let input: HkFiExtremeOpsInput
    public let expectedLine: String

    public init(id: String, scenarioID: String, input: HkFiExtremeOpsInput, expectedLine: String) {
        self.id = id
        self.scenarioID = scenarioID
        self.input = input
        self.expectedLine = expectedLine
    }
}

/// The registry of decision 1544.
public enum HkFiExtremeOpsSpec {
    // MARK: Constants

    public static let permilleScale = 1_000
    public static let normalHeadwayMultiplierPermille = 1_000

    // Rule 1: tropical cyclone signals.
    public static let t8HeadwayMultiplierPermille = 1_500
    public static let t8OpenAirSpeedCapKmh = 60
    public static let t8SeaCrossingSpeedCapKmh = 40
    public static let t9UndergroundHeadwayMultiplierPermille = 2_000
    public static let t10UndergroundHeadwayMultiplierPermille = 2_500
    public static let shelterRunSpeedCapKmh = 40

    // Rule 2: black rainstorm and floodgates.
    public static let blackRainstormMmPerHour = 70
    public static let floodAlertDepthMm = 50
    public static let lowLyingTunnelSpeedCapKmh = 40
    public static let blackRainOpenAirSpeedCapKmh = 60
    public static let blackRainHeadwayMultiplierPermille = 1_250

    // Rule 3: extreme cold, point heaters and snow.
    public static let extremeColdTempC = -20
    public static let extremeColdHeadwayMultiplierPermille = 1_200
    public static let pointLockTempC = -15
    public static let pointFreezeLimitTempC = -25
    public static let frozenPointsSpeedCapKmh = 40
    public static let heaterOverwhelmedTempC = -30
    public static let snowSafetyLimitCm = 25
    public static let snowUnclearedSpeedCapKmh = 30
    public static let snowStandbyLimitCm = 40

    // Sensor plausibility.
    public static let snowMeltContradictionTempC = 10
    public static let minPlausibleTempC = -60
    public static let maxPlausibleTempC = 50
    public static let maxLineSpeedKmh = 350

    /// The Hong Kong Observatory's tropical cyclone signal numbers, with 0 for none.
    public static let validSignalCodes: [Int] = [0, 1, 3, 8, 9, 10]

    /// Every constant with its unit and provenance.
    public static let constants: [HkFiExtremeConstant] = [
        .init(name: "permilleScale", value: permilleScale, unit: .permille, provenance: .exactMath),
        .init(name: "normalHeadwayMultiplierPermille", value: normalHeadwayMultiplierPermille, unit: .permille, provenance: .exactMath),
        .init(name: "t8HeadwayMultiplierPermille", value: t8HeadwayMultiplierPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "t8OpenAirSpeedCapKmh", value: t8OpenAirSpeedCapKmh, unit: .kmh, provenance: .gameDefault),
        .init(name: "t8SeaCrossingSpeedCapKmh", value: t8SeaCrossingSpeedCapKmh, unit: .kmh, provenance: .gameDefault),
        .init(name: "t9UndergroundHeadwayMultiplierPermille", value: t9UndergroundHeadwayMultiplierPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "t10UndergroundHeadwayMultiplierPermille", value: t10UndergroundHeadwayMultiplierPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "shelterRunSpeedCapKmh", value: shelterRunSpeedCapKmh, unit: .kmh, provenance: .gameDefault),
        .init(name: "blackRainstormMmPerHour", value: blackRainstormMmPerHour, unit: .mmPerHour, provenance: .gameDefault),
        .init(name: "floodAlertDepthMm", value: floodAlertDepthMm, unit: .mm, provenance: .gameDefault),
        .init(name: "lowLyingTunnelSpeedCapKmh", value: lowLyingTunnelSpeedCapKmh, unit: .kmh, provenance: .gameDefault),
        .init(name: "blackRainOpenAirSpeedCapKmh", value: blackRainOpenAirSpeedCapKmh, unit: .kmh, provenance: .gameDefault),
        .init(name: "blackRainHeadwayMultiplierPermille", value: blackRainHeadwayMultiplierPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "extremeColdTempC", value: extremeColdTempC, unit: .tempC, provenance: .gameDefault),
        .init(name: "extremeColdHeadwayMultiplierPermille", value: extremeColdHeadwayMultiplierPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "pointLockTempC", value: pointLockTempC, unit: .tempC, provenance: .gameDefault),
        .init(name: "pointFreezeLimitTempC", value: pointFreezeLimitTempC, unit: .tempC, provenance: .gameDefault),
        .init(name: "frozenPointsSpeedCapKmh", value: frozenPointsSpeedCapKmh, unit: .kmh, provenance: .gameDefault),
        .init(name: "heaterOverwhelmedTempC", value: heaterOverwhelmedTempC, unit: .tempC, provenance: .gameDefault),
        .init(name: "snowSafetyLimitCm", value: snowSafetyLimitCm, unit: .cm, provenance: .gameDefault),
        .init(name: "snowUnclearedSpeedCapKmh", value: snowUnclearedSpeedCapKmh, unit: .kmh, provenance: .gameDefault),
        .init(name: "snowStandbyLimitCm", value: snowStandbyLimitCm, unit: .cm, provenance: .gameDefault),
        .init(name: "snowMeltContradictionTempC", value: snowMeltContradictionTempC, unit: .tempC, provenance: .gameDefault),
        .init(name: "minPlausibleTempC", value: minPlausibleTempC, unit: .tempC, provenance: .gameDefault),
        .init(name: "maxPlausibleTempC", value: maxPlausibleTempC, unit: .tempC, provenance: .gameDefault),
        .init(name: "maxLineSpeedKmh", value: maxLineSpeedKmh, unit: .kmh, provenance: .gameDefault),
    ]

    /// The gameDefault constants, still to tune in play.
    public static var pendingConstants: [HkFiExtremeConstant] {
        constants.filter { $0.provenance == .gameDefault }
    }

    // MARK: Pending assumptions

    /// The assumptions behind the constants. exactMath ones follow from a
    /// formula; gameDefault ones are listed by the audit's `--pending`.
    public static let pendingAssumptions: [HkFiPendingAssumption] = [
        .init(id: "A01", provenance: .exactMath, titleZh: "隧道／露天比例運能：地底占比 = 地底長 × 1000 / 全長；保留運能 = 保留占比 × 1000 / 班距倍率",
              constantNames: ["permilleScale"]),
        .init(id: "A02", provenance: .exactMath, titleZh: "疊加規則：速度取各上限最小值，班距倍率取各倍率最大值，平常倍率 1000",
              constantNames: ["normalHeadwayMultiplierPermille"]),
        .init(id: "A03", provenance: .gameDefault, titleZh: "八號風球有限度服務：班距拉長、露天與跨海段限速",
              constantNames: ["t8HeadwayMultiplierPermille", "t8OpenAirSpeedCapKmh", "t8SeaCrossingSpeedCapKmh"]),
        .init(id: "A04", provenance: .gameDefault, titleZh: "九號／十號風球露天段即時停駛退避與地底骨架班距",
              constantNames: ["t9UndergroundHeadwayMultiplierPermille", "t10UndergroundHeadwayMultiplierPermille", "shelterRunSpeedCapKmh"]),
        .init(id: "A05", provenance: .gameDefault, titleZh: "黑雨地底站防洪閘關閉條件與過海／低窪隧道限速",
              constantNames: ["blackRainstormMmPerHour", "floodAlertDepthMm", "lowLyingTunnelSpeedCapKmh", "blackRainOpenAirSpeedCapKmh", "blackRainHeadwayMultiplierPermille"]),
        .init(id: "A06", provenance: .gameDefault, titleZh: "芬蘭嚴寒班距與加熱器故障鎖定主線直股溫度",
              constantNames: ["extremeColdTempC", "extremeColdHeadwayMultiplierPermille", "pointLockTempC"]),
        .init(id: "A07", provenance: .gameDefault, titleZh: "-25 °C 轉轍器加熱失效凍結上限與 -30 °C 加熱器不敵暴雪",
              constantNames: ["pointFreezeLimitTempC", "frozenPointsSpeedCapKmh", "heaterOverwhelmedTempC"]),
        .init(id: "A08", provenance: .gameDefault, titleZh: "除雪安全限值、未清限速與待命除雪雪深",
              constantNames: ["snowSafetyLimitCm", "snowUnclearedSpeedCapKmh", "snowStandbyLimitCm"]),
        .init(id: "A09", provenance: .gameDefault, titleZh: "感測合理範圍：融雪矛盾溫度、氣溫上下限、最高線速",
              constantNames: ["snowMeltContradictionTempC", "minPlausibleTempC", "maxPlausibleTempC", "maxLineSpeedKmh"]),
    ]

    // MARK: Scenarios

    public static let standardScenarios: [HkFiExtremeScenario] = [
        .init(id: "S01", region: .hongKong, rule: .typhoonSignal, titleZh: "機場快線青馬大橋：九號風球即時停駛退避青衣站，八號風球跨海限速",
              titleEn: "Airport Express on Tsing Ma Bridge: shelter at Tsing Yi under T9, slow under T8", caseIDs: ["C01", "C02"]),
        .init(id: "S02", region: .hongKong, rule: .typhoonSignal, titleZh: "東鐵線露天段八號風球減速加疏班距",
              titleEn: "East Rail open section under T8: slower and sparser", caseIDs: ["C03"]),
        .init(id: "S03", region: .hongKong, rule: .typhoonSignal, titleZh: "屯馬線高架十號風球清客後駛入車廠避風",
              titleEn: "Tuen Ma viaduct under T10: clear the train and run to the depot", caseIDs: ["C04"]),
        .init(id: "S04", region: .hongKong, rule: .typhoonSignal, titleZh: "港島線純地底十號風球維持地底骨架服務",
              titleEn: "Island Line, all underground, keeps a core service under T10", caseIDs: ["C05"]),
        .init(id: "S05", region: .hongKong, rule: .typhoonSignal, titleZh: "東鐵線金鐘–紅磡過海地底段九號風球短編組折返接駁",
              titleEn: "East Rail Admiralty–Hung Hom harbour tunnel shuttles under T9", caseIDs: ["C06"]),
        .init(id: "S06", region: .hongKong, rule: .blackRainstorm, titleZh: "荃灣線過海段黑雨：低窪出入口防洪板與過海隧道限速，69 mm/h 不觸發",
              titleEn: "Tsuen Wan Line harbour section in a black rainstorm: floodgates and 40 km/h", caseIDs: ["C07", "C08"]),
        .init(id: "S07", region: .hongKong, rule: .blackRainstorm, titleZh: "八號風球疊加黑雨的高架段：取較嚴限速與較疏班距，積水未達警戒不關閘",
              titleEn: "T8 and a black rainstorm on a viaduct: the stricter of each", caseIDs: ["C09"]),
        .init(id: "S08", region: .finland, rule: .winterPoints, titleZh: "羅瓦涅米 -28 °C 轉轍器加熱故障強制鎖定主線直股；回暖至 -15 °C 剛好不鎖",
              titleEn: "Rovaniemi at -28 °C: failed point heater locks the through road", caseIDs: ["C10", "C11"]),
        .init(id: "S09", region: .finland, rule: .snowplowGuard, titleZh: "赫爾辛基電車積雪 45 cm 未清，待命除雪車",
              titleEn: "Helsinki tram under 45 cm of uncleared snow waits for the plow", caseIDs: ["C12"]),
        .init(id: "S10", region: .finland, rule: .snowplowGuard, titleZh: "VR 主線積雪 26 cm 未清限速 30 km/h 除雪車先行；25 cm 剛好不限",
              titleEn: "VR main line: 26 cm uncleared runs behind the plow at 30 km/h", caseIDs: ["C13", "C14"]),
        .init(id: "S11", region: .finland, rule: .winterPoints, titleZh: "赫爾辛基地鐵地面段 -31 °C 暴雪：加熱器不敵，鎖定直股並隨除雪車",
              titleEn: "Helsinki metro open section at -31 °C in heavy snow: heaters overwhelmed", caseIDs: ["C15"]),
        .init(id: "S12", region: .hongKong, rule: .sensorGuard, titleZh: "感測數值矛盾：香港 24 °C 回報積雪，拒絕並待人工確認",
              titleEn: "Contradictory readings: snow reported in Hong Kong at 24 °C is refused", caseIDs: ["C16"]),
    ]

    // MARK: Worked cases

    public static let standardAuditCases: [HkFiExtremeAuditCase] = [
        .init(
            id: "C01", scenarioID: "S01",
            input: .init(region: .hongKong, exposure: .seaCrossingBridge, signalCode: 9, rainfallMmPerHour: 20,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: 26, snowDepthCm: 0, snowCleared: true,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 135,
                         undergroundLengthM: 9_000, openAirLengthM: 26_300),
            expectedLine: "C01 status=shelterWithdrawal speed=40 scope=withdrawToShelter headway=0 underground=254 capacity=127 flags=openAirWithdrawal,dischargeAtCurrentStation,proceedToShelter"
        ),
        .init(
            id: "C02", scenarioID: "S01",
            input: .init(region: .hongKong, exposure: .seaCrossingBridge, signalCode: 8, rainfallMmPerHour: 20,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: 26, snowDepthCm: 0, snowCleared: true,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 135,
                         undergroundLengthM: 9_000, openAirLengthM: 26_300),
            expectedLine: "C02 status=reducedService speed=40 scope=limitedService headway=1500 underground=254 capacity=666 flags=t8ReducedService"
        ),
        .init(
            id: "C03", scenarioID: "S02",
            input: .init(region: .hongKong, exposure: .atGrade, signalCode: 8, rainfallMmPerHour: 10,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: 27, snowDepthCm: 0, snowCleared: true,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 120,
                         undergroundLengthM: 4_000, openAirLengthM: 37_000),
            expectedLine: "C03 status=reducedService speed=60 scope=limitedService headway=1500 underground=97 capacity=666 flags=t8ReducedService"
        ),
        .init(
            id: "C04", scenarioID: "S03",
            input: .init(region: .hongKong, exposure: .elevatedViaduct, signalCode: 10, rainfallMmPerHour: 30,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: 25, snowDepthCm: 0, snowCleared: true,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 100,
                         undergroundLengthM: 20_000, openAirLengthM: 36_000),
            expectedLine: "C04 status=shelterWithdrawal speed=40 scope=withdrawToShelter headway=0 underground=357 capacity=142 flags=openAirWithdrawal,dischargeAtCurrentStation,proceedToShelter"
        ),
        .init(
            id: "C05", scenarioID: "S04",
            input: .init(region: .hongKong, exposure: .undergroundTunnel, signalCode: 10, rainfallMmPerHour: 40,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: 25, snowDepthCm: 0, snowCleared: true,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 80,
                         undergroundLengthM: 16_000, openAirLengthM: 0),
            expectedLine: "C05 status=undergroundCoreOnly speed=80 scope=undergroundShuttleOnly headway=2500 underground=1000 capacity=400 flags=undergroundCoreRetained,shortFormationShuttle"
        ),
        .init(
            id: "C06", scenarioID: "S05",
            input: .init(region: .hongKong, exposure: .crossHarbourTunnel, signalCode: 9, rainfallMmPerHour: 30,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: 26, snowDepthCm: 0, snowCleared: true,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 120,
                         undergroundLengthM: 4_000, openAirLengthM: 37_000),
            expectedLine: "C06 status=undergroundCoreOnly speed=120 scope=undergroundShuttleOnly headway=2000 underground=97 capacity=48 flags=undergroundCoreRetained,shortFormationShuttle"
        ),
        .init(
            id: "C07", scenarioID: "S06",
            input: .init(region: .hongKong, exposure: .crossHarbourTunnel, signalCode: 0, rainfallMmPerHour: 85,
                         lowLyingStation: true, stationWaterDepthMm: 80, tempC: 27, snowDepthCm: 0, snowCleared: true,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 80,
                         undergroundLengthM: 14_000, openAirLengthM: 2_000),
            expectedLine: "C07 status=reducedService speed=40 scope=limitedService headway=1250 underground=875 capacity=800 flags=blackRainstorm,floodgateClosureAdvised,lowLyingTunnelSpeedCap"
        ),
        .init(
            id: "C08", scenarioID: "S06",
            input: .init(region: .hongKong, exposure: .crossHarbourTunnel, signalCode: 0, rainfallMmPerHour: 69,
                         lowLyingStation: true, stationWaterDepthMm: 80, tempC: 27, snowDepthCm: 0, snowCleared: true,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 80,
                         undergroundLengthM: 14_000, openAirLengthM: 2_000),
            expectedLine: "C08 status=normal speed=80 scope=fullNetwork headway=1000 underground=875 capacity=1000 flags=-"
        ),
        .init(
            id: "C09", scenarioID: "S07",
            input: .init(region: .hongKong, exposure: .elevatedViaduct, signalCode: 8, rainfallMmPerHour: 72,
                         lowLyingStation: true, stationWaterDepthMm: 49, tempC: 26, snowDepthCm: 0, snowCleared: true,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 100,
                         undergroundLengthM: 20_000, openAirLengthM: 36_000),
            expectedLine: "C09 status=reducedService speed=60 scope=limitedService headway=1500 underground=357 capacity=666 flags=t8ReducedService,blackRainstorm"
        ),
        .init(
            id: "C10", scenarioID: "S08",
            input: .init(region: .finland, exposure: .atGrade, signalCode: 0, rainfallMmPerHour: 0,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: -28, snowDepthCm: 10, snowCleared: false,
                         pointHeaterOperational: false, divergingRouteRequested: true, lineSpeedKmh: 160,
                         undergroundLengthM: 0, openAirLengthM: 220_000),
            expectedLine: "C10 status=winterDegraded speed=40 scope=mainLineThroughOnly headway=1200 underground=0 capacity=833 flags=extremeCold,pointHeaterFailed,pointsLockedMainLine,divergingRouteRefused,pointsFrozenLimit"
        ),
        .init(
            id: "C11", scenarioID: "S08",
            input: .init(region: .finland, exposure: .atGrade, signalCode: 0, rainfallMmPerHour: 0,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: -15, snowDepthCm: 5, snowCleared: true,
                         pointHeaterOperational: false, divergingRouteRequested: true, lineSpeedKmh: 160,
                         undergroundLengthM: 0, openAirLengthM: 220_000),
            expectedLine: "C11 status=winterDegraded speed=160 scope=fullNetwork headway=1000 underground=0 capacity=1000 flags=pointHeaterFailed"
        ),
        .init(
            id: "C12", scenarioID: "S09",
            input: .init(region: .finland, exposure: .atGrade, signalCode: 0, rainfallMmPerHour: 0,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: -8, snowDepthCm: 45, snowCleared: false,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 40,
                         undergroundLengthM: 0, openAirLengthM: 12_000),
            expectedLine: "C12 status=snowStandby speed=0 scope=standbyForSnowplow headway=0 underground=0 capacity=0 flags=snowOverSafetyLimit,standbyForSnowplow"
        ),
        .init(
            id: "C13", scenarioID: "S10",
            input: .init(region: .finland, exposure: .atGrade, signalCode: 0, rainfallMmPerHour: 0,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: -12, snowDepthCm: 26, snowCleared: false,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 200,
                         undergroundLengthM: 1_000, openAirLengthM: 186_000),
            expectedLine: "C13 status=winterDegraded speed=30 scope=fullNetwork headway=1000 underground=5 capacity=1000 flags=snowOverSafetyLimit,snowplowLeads"
        ),
        .init(
            id: "C14", scenarioID: "S10",
            input: .init(region: .finland, exposure: .atGrade, signalCode: 0, rainfallMmPerHour: 0,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: -20, snowDepthCm: 25, snowCleared: false,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 200,
                         undergroundLengthM: 1_000, openAirLengthM: 186_000),
            expectedLine: "C14 status=winterDegraded speed=200 scope=fullNetwork headway=1200 underground=5 capacity=833 flags=extremeCold"
        ),
        .init(
            id: "C15", scenarioID: "S11",
            input: .init(region: .finland, exposure: .atGrade, signalCode: 0, rainfallMmPerHour: 0,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: -31, snowDepthCm: 30, snowCleared: false,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 80,
                         undergroundLengthM: 21_000, openAirLengthM: 22_000),
            expectedLine: "C15 status=winterDegraded speed=30 scope=mainLineThroughOnly headway=1200 underground=488 capacity=833 flags=extremeCold,heaterOverwhelmed,pointsLockedMainLine,pointsFrozenLimit,snowOverSafetyLimit,snowplowLeads"
        ),
        .init(
            id: "C16", scenarioID: "S12",
            input: .init(region: .hongKong, exposure: .atGrade, signalCode: 8, rainfallMmPerHour: 30,
                         lowLyingStation: false, stationWaterDepthMm: 0, tempC: 24, snowDepthCm: 5, snowCleared: true,
                         pointHeaterOperational: true, divergingRouteRequested: false, lineSpeedKmh: 120,
                         undergroundLengthM: 4_000, openAirLengthM: 37_000),
            expectedLine: "C16 status=rejectedSensorConflict speed=0 scope=heldPendingVerification headway=0 underground=0 capacity=0 flags=rejectSnowInHongKong,rejectSnowAboveMeltPoint"
        ),
    ]

    // MARK: Consistency

    /// What is wrong with the registry; empty when it holds together.
    public static func problems() -> [String] {
        var found: [String] = []
        if normalHeadwayMultiplierPermille != permilleScale {
            found.append("normalHeadwayMultiplierPermille is not permilleScale")
        }
        if !(t8HeadwayMultiplierPermille <= t9UndergroundHeadwayMultiplierPermille
            && t9UndergroundHeadwayMultiplierPermille <= t10UndergroundHeadwayMultiplierPermille) {
            found.append("T8 <= T9 <= T10 headway multipliers do not hold")
        }
        if !(heaterOverwhelmedTempC < pointFreezeLimitTempC && pointFreezeLimitTempC < extremeColdTempC
            && extremeColdTempC < pointLockTempC) {
            found.append("the cold thresholds are out of order")
        }
        if !(snowSafetyLimitCm < snowStandbyLimitCm) { found.append("snowSafetyLimitCm is not under snowStandbyLimitCm") }
        if !(minPlausibleTempC < heaterOverwhelmedTempC && snowMeltContradictionTempC < maxPlausibleTempC) {
            found.append("the plausible temperature range does not hold the rules")
        }
        var names = Set<String>()
        for constant in constants where !names.insert(constant.name).inserted {
            found.append("constant \(constant.name) listed twice")
        }
        var owners: [String: Int] = [:]
        for assumption in pendingAssumptions {
            for name in assumption.constantNames {
                owners[name, default: 0] += 1
                guard let constant = constants.first(where: { $0.name == name }) else {
                    found.append("\(assumption.id) names unknown \(name)")
                    continue
                }
                if constant.provenance != assumption.provenance {
                    found.append("\(assumption.id) holds \(name) of another provenance")
                }
            }
        }
        for constant in constants where owners[constant.name] != 1 {
            found.append("\(constant.name) is not in exactly one assumption")
        }
        if standardScenarios.count != 12 { found.append("\(standardScenarios.count) scenarios, not 12") }
        if standardAuditCases.count != 16 { found.append("\(standardAuditCases.count) cases, not 16") }
        if Set(standardScenarios.map(\.id)).count != standardScenarios.count { found.append("duplicate scenario id") }
        if Set(standardAuditCases.map(\.id)).count != standardAuditCases.count { found.append("duplicate case id") }
        if Set(standardScenarios.map(\.region)) != Set(HkFiExtremeRegion.allCases) { found.append("a region has no scenario") }
        if Set(standardScenarios.map(\.rule)) != Set(HkFiExtremeRule.allCases) { found.append("a rule has no scenario") }
        for (index, item) in standardAuditCases.enumerated() {
            let id = "C" + (index + 1 < 10 ? "0" : "") + String(index + 1)
            if item.id != id { found.append("case \(index + 1) is \(item.id), not \(id)") }
            if !item.expectedLine.hasPrefix(item.id + " ") { found.append("\(item.id) line does not start with its id") }
            guard let scenario = standardScenarios.first(where: { $0.id == item.scenarioID }) else {
                found.append("\(item.id) names unknown scenario \(item.scenarioID)")
                continue
            }
            if !scenario.caseIDs.contains(item.id) { found.append("\(scenario.id) does not list \(item.id)") }
            if scenario.region != item.input.region { found.append("\(item.id) is set outside \(scenario.id)'s region") }
        }
        for scenario in standardScenarios {
            if scenario.caseIDs.isEmpty { found.append("\(scenario.id) has no case") }
            for caseID in scenario.caseIDs
            where !standardAuditCases.contains(where: { $0.id == caseID && $0.scenarioID == scenario.id }) {
                found.append("\(scenario.id) lists \(caseID), which is not its case")
            }
        }
        return found
    }
}
