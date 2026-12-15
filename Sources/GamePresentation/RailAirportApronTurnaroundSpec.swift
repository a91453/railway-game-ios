// RAIL-AIRPORT-APRON-TURNAROUND-SPEC (decision 1568): the airside half of
// an airport that a railway serves. Three rules, in whole numbers only:
//
// 1. Stand wingspan envelopes and the adjacent-stand interlock: two
//    neighbouring stands whose centres are closer than half the sum of
//    the two wingspans plus the wing-tip clearance may not both hold the
//    aircraft they are built for; the neighbour is capped to a smaller
//    code letter (or blocked), the request waits for the neighbour to push
//    back, or it is downgraded to a narrow-body fallback.
// 2. The cross-leg turnaround of one airframe: landing rounded up to the
//    minute, plus taxi-in, deboarding, cleaning and boarding, is the
//    earliest push-back of the next leg; a delay carries forward leg by
//    leg, or a spare airframe takes the rest of the rotation.
// 3. Curfews and the last airport train: a curfewed city airport refuses a
//    late departure or diverts a late arrival; a late arrival at a 24-hour
//    airport may hold the last airport train within a cap that never eats
//    into the night possession or the first morning train.
//
// Rules and data only. Nothing here reads the world, moves an aircraft or
// runs a train: Map3DAircraft draws the airport scene (its stand rooms,
// decision 1287, and its one turnaround figure), AirportTaxiConflictResolver
// orders the taxiways (decisions 1318 and 1399). The engine is
// RailAirportApronTurnaroundEngine.swift; the audit
// tools/airport-audit/rail_airport_apron_turnaround_audit.py recomputes
// the sixteen standard cases from this file with the same integer rules.
//
// Units: seconds (`Sec`) on one game clock that runs past 24:00 into the
// next morning, millimetres (`Mm`), passengers. Every value carries its
// source: `exactMath`, `publishedFigure` (ICAO Annex 14 code letters and
// stand clearances, the makers' wingspans) or `gameDefault` (still to be
// tuned; the audit's `--pending` lists each).

import Foundation

/// Where a value comes from (decision 1568).
enum RailAirportApronValueSource: String, Sendable, Equatable, Codable, CaseIterable {
    /// A unit, an arithmetic boundary or an identity of the rules.
    case exactMath
    /// A published standard or maker's figure.
    case publishedFigure
    /// A representative value still to be tuned.
    case gameDefault
}

/// The aerodrome reference code letters the contract handles (ICAO Annex
/// 14): C is the narrow-body letter, D, E and F the wide-bodies.
enum RailAirportApronCode: String, Sendable, Equatable, Codable, CaseIterable {
    case codeC
    case codeD
    case codeE
    case codeF
}

/// Narrow-body (code C) or wide-body (D, E or F): which ground-handling
/// times a turnaround takes.
enum RailAirportApronBody: String, Sendable, Equatable, Codable, CaseIterable {
    case narrow
    case wide
}

/// A named whole-number constant of the rules.
struct RailAirportApronConstant: Sendable, Equatable, Codable {
    let name: String
    let value: Int
    let unit: String
    let source: RailAirportApronValueSource
}

/// An aircraft type and its wingspan.
struct RailAirportApronAircraftType: Sendable, Equatable, Codable {
    /// ICAO type designator.
    let code: String
    let title: String
    let wingspanMm: Int
    let source: RailAirportApronValueSource
}

/// The ground-handling steps between in-block and push-back.
struct RailAirportApronTurnSteps: Sendable, Equatable, Codable {
    let deboardSec: Int
    let cleanSec: Int
    let boardSec: Int
}

/// The hours a curfewed airport is closed: movements are allowed from
/// `reopenSec` to the cut-off, both included, each day.
struct RailAirportApronCurfew: Sendable, Equatable, Codable {
    let departureCutoffSec: Int
    let arrivalCutoffSec: Int
    let reopenSec: Int
}

/// One of the six airports of the contract.
struct RailAirportApronAirport: Sendable, Equatable, Codable {
    /// IATA code.
    let code: String
    let title: String
    /// Touchdown to in-block.
    let taxiInSec: Int
    let narrow: RailAirportApronTurnSteps
    let wide: RailAirportApronTurnSteps
    /// nil for a 24-hour airport.
    let curfew: RailAirportApronCurfew?
    /// Where a flight goes when it cannot land here.
    let alternate: String
    /// In-block to the airport station's platform (deplaning, passport
    /// control, baggage, walk).
    let egressSec: Int
    let source: RailAirportApronValueSource
}

/// The last train of an airport railway and the night that follows it.
struct RailAirportApronRailLink: Sendable, Equatable, Codable {
    let id: String
    let airport: String
    let title: String
    /// The last train's scheduled departure from the airport station.
    let lastDepartureSec: Int
    /// The longest the last train may wait.
    let maxHoldSec: Int
    /// Airport station to the far terminus.
    let runSec: Int
    /// When the night possession (maintenance, track closed) is planned to
    /// start.
    let possessionStartSec: Int
    /// The first morning train's depot departure; never moved.
    let firstTrainOutSec: Int
    let source: RailAirportApronValueSource
}

/// An aircraft already on a stand.
struct RailAirportApronOccupant: Sendable, Equatable, Codable {
    let typeCode: String
    let wingspanMm: Int
    let inSec: Int
    let outSec: Int
}

/// A stand next to the one asked for.
struct RailAirportApronNeighbor: Sendable, Equatable, Codable {
    let stand: String
    /// Centre line to centre line.
    let centreDistanceMm: Int
    /// The largest code letter the stand is built for.
    let envelope: RailAirportApronCode
    let occupant: RailAirportApronOccupant?
}

/// A request to put an aircraft on a stand for `[onSec, offSec)`.
struct RailAirportApronStandRequest: Sendable, Equatable, Codable {
    let airport: String
    let stand: String
    let envelope: RailAirportApronCode
    let typeCode: String
    let wingspanMm: Int
    let onSec: Int
    let offSec: Int
    /// The narrow-body that could take the slot instead, if any.
    let fallbackTypeCode: String?
    let fallbackWingspanMm: Int?
    let neighbors: [RailAirportApronNeighbor]
}

/// One leg of an airframe's rotation.
struct RailAirportApronLeg: Sendable, Equatable, Codable {
    let flight: String
    let from: String
    let to: String
    let scheduledOffSec: Int
    let scheduledInSec: Int
    /// Extra airborne or holding time of this leg.
    let extraDelaySec: Int
}

/// A spare airframe standing at an airport, ready to board from `readySec`.
struct RailAirportApronSpare: Sendable, Equatable, Codable {
    let tail: String
    let typeCode: String
    let airport: String
    let readySec: Int
}

/// One airframe's legs in order, and the delay of its first push-back.
struct RailAirportApronTurnaroundRequest: Sendable, Equatable, Codable {
    let tail: String
    let typeCode: String
    let initialDelaySec: Int
    let legs: [RailAirportApronLeg]
    let spare: RailAirportApronSpare?
}

/// A late arrival whose passengers want the last airport train.
struct RailAirportApronHoldRequest: Sendable, Equatable, Codable {
    let airport: String
    let link: String
    let flight: String
    let inBlockSec: Int
    let passengers: Int
}

/// What a standard case asks the engine.
enum RailAirportApronCaseInput: Sendable, Equatable, Codable {
    case stand(RailAirportApronStandRequest)
    case turnaround(RailAirportApronTurnaroundRequest)
    case hold(RailAirportApronHoldRequest)
}

/// A scenario: a real airport's situation and the cases that check it.
struct RailAirportApronScenario: Sendable, Equatable, Codable {
    let id: String
    let title: String
    let airports: [String]
    let caseIds: [String]
}

/// A standard case: an input and the engine's exact output.
struct RailAirportApronStandardCase: Sendable, Equatable, Codable {
    let id: String
    let scenario: String
    let input: RailAirportApronCaseInput
    let expected: String
}

/// The constants, the six airports, the airport railways, the 12
/// scenarios and the 16 standard cases (decision 1568).
enum RailAirportApronRegistry {
    static let formulaVersion = "rail-airport-apron-turnaround-v1"

    static let secondsPerMinute = 60
    static let secondsPerDay = 86_400
    static let landingRoundingSec = 60
    static let codeCMinWingspanMm = 24_000
    static let codeDMinWingspanMm = 36_000
    static let codeEMinWingspanMm = 52_000
    static let codeFMinWingspanMm = 65_000
    static let codeFLimitWingspanMm = 80_000
    static let codeCClearanceMm = 4_500
    static let codeDEFClearanceMm = 7_500
    static let standDeferMaxSec = 1_800
    static let airframeSwapThresholdSec = 5_400
    static let minHoldPassengers = 20
    static let minimumPossessionSec = 14_400

    static let constants: [RailAirportApronConstant] = [
        RailAirportApronConstant(name: "secondsPerMinute", value: 60, unit: "s", source: .exactMath),
        RailAirportApronConstant(name: "secondsPerDay", value: 86_400, unit: "s", source: .exactMath),
        RailAirportApronConstant(name: "landingRoundingSec", value: 60, unit: "s", source: .exactMath),
        RailAirportApronConstant(name: "codeCMinWingspanMm", value: 24_000, unit: "mm", source: .publishedFigure),
        RailAirportApronConstant(name: "codeDMinWingspanMm", value: 36_000, unit: "mm", source: .publishedFigure),
        RailAirportApronConstant(name: "codeEMinWingspanMm", value: 52_000, unit: "mm", source: .publishedFigure),
        RailAirportApronConstant(name: "codeFMinWingspanMm", value: 65_000, unit: "mm", source: .publishedFigure),
        RailAirportApronConstant(name: "codeFLimitWingspanMm", value: 80_000, unit: "mm", source: .publishedFigure),
        RailAirportApronConstant(name: "codeCClearanceMm", value: 4_500, unit: "mm", source: .publishedFigure),
        RailAirportApronConstant(name: "codeDEFClearanceMm", value: 7_500, unit: "mm", source: .publishedFigure),
        RailAirportApronConstant(name: "standDeferMaxSec", value: 1_800, unit: "s", source: .gameDefault),
        RailAirportApronConstant(name: "airframeSwapThresholdSec", value: 5_400, unit: "s", source: .gameDefault),
        RailAirportApronConstant(name: "minHoldPassengers", value: 20, unit: "pax", source: .gameDefault),
        RailAirportApronConstant(name: "minimumPossessionSec", value: 14_400, unit: "s", source: .gameDefault),
    ]

    static let aircraftTypes: [RailAirportApronAircraftType] = [
        RailAirportApronAircraftType(code: "A20N", title: "Airbus A320neo", wingspanMm: 35_800, source: .publishedFigure),
        RailAirportApronAircraftType(code: "B738", title: "Boeing 737-800", wingspanMm: 35_790, source: .publishedFigure),
        RailAirportApronAircraftType(code: "B763", title: "Boeing 767-300ER", wingspanMm: 47_570, source: .publishedFigure),
        RailAirportApronAircraftType(code: "A333", title: "Airbus A330-300", wingspanMm: 60_300, source: .publishedFigure),
        RailAirportApronAircraftType(code: "B789", title: "Boeing 787-9", wingspanMm: 60_120, source: .publishedFigure),
        RailAirportApronAircraftType(code: "A359", title: "Airbus A350-900", wingspanMm: 64_750, source: .publishedFigure),
        RailAirportApronAircraftType(code: "B77W", title: "Boeing 777-300ER", wingspanMm: 64_800, source: .publishedFigure),
        RailAirportApronAircraftType(code: "B748", title: "Boeing 747-8", wingspanMm: 68_400, source: .publishedFigure),
        RailAirportApronAircraftType(code: "A388", title: "Airbus A380-800", wingspanMm: 79_750, source: .publishedFigure),
    ]

    static let airports: [RailAirportApronAirport] = [
        RailAirportApronAirport(
            code: "NGO", title: "中部國際機場", taxiInSec: 300,
            narrow: RailAirportApronTurnSteps(deboardSec: 600, cleanSec: 900, boardSec: 1_200),
            wide: RailAirportApronTurnSteps(deboardSec: 900, cleanSec: 1_500, boardSec: 1_800),
            curfew: nil, alternate: "KIX", egressSec: 1_800, source: .gameDefault),
        RailAirportApronAirport(
            code: "KIX", title: "關西國際機場", taxiInSec: 420,
            narrow: RailAirportApronTurnSteps(deboardSec: 600, cleanSec: 900, boardSec: 1_200),
            wide: RailAirportApronTurnSteps(deboardSec: 900, cleanSec: 1_800, boardSec: 1_800),
            curfew: nil, alternate: "NGO", egressSec: 2_100, source: .gameDefault),
        RailAirportApronAirport(
            code: "HKG", title: "香港國際機場（赤鱲角）", taxiInSec: 480,
            narrow: RailAirportApronTurnSteps(deboardSec: 600, cleanSec: 1_200, boardSec: 1_200),
            wide: RailAirportApronTurnSteps(deboardSec: 900, cleanSec: 1_800, boardSec: 2_100),
            curfew: nil, alternate: "MFM", egressSec: 1_800, source: .gameDefault),
        RailAirportApronAirport(
            code: "TPE", title: "臺灣桃園國際機場", taxiInSec: 360,
            narrow: RailAirportApronTurnSteps(deboardSec: 600, cleanSec: 900, boardSec: 1_200),
            wide: RailAirportApronTurnSteps(deboardSec: 900, cleanSec: 1_500, boardSec: 1_800),
            curfew: nil, alternate: "KHH", egressSec: 1_800, source: .gameDefault),
        RailAirportApronAirport(
            code: "TSA", title: "臺北松山機場", taxiInSec: 240,
            narrow: RailAirportApronTurnSteps(deboardSec: 480, cleanSec: 720, boardSec: 900),
            wide: RailAirportApronTurnSteps(deboardSec: 600, cleanSec: 1_200, boardSec: 1_500),
            curfew: RailAirportApronCurfew(departureCutoffSec: 82_800, arrivalCutoffSec: 82_800, reopenSec: 21_600),
            alternate: "TPE", egressSec: 900, source: .gameDefault),
        RailAirportApronAirport(
            code: "FUK", title: "福岡機場", taxiInSec: 300,
            narrow: RailAirportApronTurnSteps(deboardSec: 480, cleanSec: 720, boardSec: 900),
            wide: RailAirportApronTurnSteps(deboardSec: 600, cleanSec: 1_200, boardSec: 1_500),
            curfew: RailAirportApronCurfew(departureCutoffSec: 79_200, arrivalCutoffSec: 79_200, reopenSec: 25_200),
            alternate: "KKJ", egressSec: 600, source: .gameDefault),
    ]

    static let railLinks: [RailAirportApronRailLink] = [
        RailAirportApronRailLink(
            id: "NGO-MUSKY", airport: "NGO", title: "名鐵 μ-SKY（中部國際機場—名鐵名古屋）",
            lastDepartureSec: 83_400, maxHoldSec: 600, runSec: 1_740,
            possessionStartSec: 90_000, firstTrainOutSec: 106_200, source: .gameDefault),
        RailAirportApronRailLink(
            id: "KIX-HARUKA", airport: "KIX", title: "JR 特急 Haruka（關西機場—京都）",
            lastDepartureSec: 80_160, maxHoldSec: 900, runSec: 4_800,
            possessionStartSec: 89_400, firstTrainOutSec: 106_200, source: .gameDefault),
        RailAirportApronRailLink(
            id: "KIX-RAPIT", airport: "KIX", title: "南海 Rapi:t（關西機場—難波）",
            lastDepartureSec: 82_800, maxHoldSec: 600, runSec: 2_280,
            possessionStartSec: 90_000, firstTrainOutSec: 104_400, source: .gameDefault),
        RailAirportApronRailLink(
            id: "HKG-AEL", airport: "HKG", title: "港鐵機場快綫（機場—香港）",
            lastDepartureSec: 89_280, maxHoldSec: 900, runSec: 1_440,
            possessionStartSec: 91_200, firstTrainOutSec: 105_600, source: .gameDefault),
        RailAirportApronRailLink(
            id: "TPE-AMRT", airport: "TPE", title: "桃園機場捷運（機場第二航廈—台北車站）",
            lastDepartureSec: 84_900, maxHoldSec: 900, runSec: 2_340,
            possessionStartSec: 88_200, firstTrainOutSec: 104_400, source: .gameDefault),
    ]

    static let scenarios: [RailAirportApronScenario] = [
        RailAirportApronScenario(id: "S01", title: "HKG 赤鱲角 A380 進 Code F 位，鄰 E 位暫降為 Code C", airports: ["HKG"], caseIds: ["C01"]),
        RailAirportApronScenario(id: "S02", title: "KIX 關西 777-300ER 等鄰位 787-9 後推再入位（讓渡）", airports: ["KIX"], caseIds: ["C02"]),
        RailAirportApronScenario(id: "S03", title: "TPE 桃園 A350 鄰位衝突過久，降階改派 A320neo", airports: ["TPE"], caseIds: ["C03"]),
        RailAirportApronScenario(id: "S04", title: "NGO 中部窄體與鄰位 787-9 共存並限縮鄰位包絡", airports: ["NGO"], caseIds: ["C04"]),
        RailAirportApronScenario(id: "S05", title: "TPE→NGO→TPE→HKG 同機三腿延誤推遲", airports: ["TPE", "NGO", "HKG"], caseIds: ["C05"]),
        RailAirportApronScenario(id: "S06", title: "HKG→TPE 延誤過門檻，TPE 備用機接手後兩腿", airports: ["HKG", "TPE", "KIX"], caseIds: ["C06"]),
        RailAirportApronScenario(id: "S07", title: "TSA 松山宵禁：晚到班機轉降 TPE", airports: ["FUK", "TSA", "TPE"], caseIds: ["C07"]),
        RailAirportApronScenario(id: "S08", title: "FUK 福岡宵禁離場閘門：回程取消", airports: ["TPE", "FUK"], caseIds: ["C08"]),
        RailAirportApronScenario(id: "S09", title: "NGO 名鐵 μ-SKY 末班保留放行", airports: ["NGO"], caseIds: ["C09"]),
        RailAirportApronScenario(id: "S10", title: "KIX Haruka 超過保留上限照常開出，Rapi:t 短保留", airports: ["KIX"], caseIds: ["C10", "C11"]),
        RailAirportApronScenario(id: "S11", title: "HKG 機場快綫撞夜間封鎖不保留，TPE 機捷保留到上限", airports: ["HKG", "TPE"], caseIds: ["C12", "C13"]),
        RailAirportApronScenario(id: "S12", title: "非法負時間、非法負翼展、同機同時刻雙腿佔用", airports: ["TPE", "NGO"], caseIds: ["C14", "C15", "C16"]),
    ]

    static let cases: [RailAirportApronStandardCase] = [
        RailAirportApronStandardCase(
            id: "C01", scenario: "S01",
            input: .stand(RailAirportApronStandRequest(
                airport: "HKG", stand: "W1", envelope: .codeF, typeCode: "A388", wingspanMm: 79_750,
                onSec: 36_000, offSec: 46_800, fallbackTypeCode: nil, fallbackWingspanMm: nil,
                neighbors: [
                    RailAirportApronNeighbor(stand: "W2", centreDistanceMm: 62_000, envelope: .codeE, occupant: nil),
                    RailAirportApronNeighbor(
                        stand: "W0", centreDistanceMm: 90_000, envelope: .codeF,
                        occupant: RailAirportApronOccupant(typeCode: "B77W", wingspanMm: 64_800, inSec: 32_400, outSec: 43_200)),
                ])),
            expected: "HKG assigned A388@W1 on=10:00 off=13:00 locks=W2:cap=codeC/29250"),
        RailAirportApronStandardCase(
            id: "C02", scenario: "S02",
            input: .stand(RailAirportApronStandRequest(
                airport: "KIX", stand: "13", envelope: .codeE, typeCode: "B77W", wingspanMm: 64_800,
                onSec: 64_800, offSec: 73_800, fallbackTypeCode: nil, fallbackWingspanMm: nil,
                neighbors: [
                    RailAirportApronNeighbor(
                        stand: "12", centreDistanceMm: 60_000, envelope: .codeE,
                        occupant: RailAirportApronOccupant(typeCode: "B789", wingspanMm: 60_120, inSec: 59_400, outSec: 66_000)),
                    RailAirportApronNeighbor(stand: "14", centreDistanceMm: 65_000, envelope: .codeC, occupant: nil),
                ])),
            expected: "KIX deferred B77W@13 on=18:20 off=20:50 wait=+1200s after=12 locks=12:cap=codeD/40200"),
        RailAirportApronStandardCase(
            id: "C03", scenario: "S03",
            input: .stand(RailAirportApronStandRequest(
                airport: "TPE", stand: "C5", envelope: .codeE, typeCode: "A359", wingspanMm: 64_750,
                onSec: 32_400, offSec: 43_200, fallbackTypeCode: "A20N", fallbackWingspanMm: 35_800,
                neighbors: [
                    RailAirportApronNeighbor(
                        stand: "C4", centreDistanceMm: 58_000, envelope: .codeE,
                        occupant: RailAirportApronOccupant(typeCode: "B77W", wingspanMm: 64_800, inSec: 27_000, outSec: 39_600)),
                    RailAirportApronNeighbor(stand: "C6", centreDistanceMm: 45_000, envelope: .codeC, occupant: nil),
                ])),
            expected: "TPE downgrade->A20N@C5 reason=neighborConflict(C4) on=09:00 off=12:00 locks=none"),
        RailAirportApronStandardCase(
            id: "C04", scenario: "S04",
            input: .stand(RailAirportApronStandRequest(
                airport: "NGO", stand: "21", envelope: .codeC, typeCode: "A20N", wingspanMm: 35_800,
                onSec: 25_200, offSec: 28_800, fallbackTypeCode: nil, fallbackWingspanMm: nil,
                neighbors: [
                    RailAirportApronNeighbor(
                        stand: "22", centreDistanceMm: 56_000, envelope: .codeE,
                        occupant: RailAirportApronOccupant(typeCode: "B789", wingspanMm: 60_120, inSec: 23_400, outSec: 32_400)),
                    RailAirportApronNeighbor(stand: "20", centreDistanceMm: 42_000, envelope: .codeC, occupant: nil),
                ])),
            expected: "NGO assigned A20N@21 on=07:00 off=08:00 locks=22:cap=codeE/61200"),
        RailAirportApronStandardCase(
            id: "C05", scenario: "S05",
            input: .turnaround(RailAirportApronTurnaroundRequest(
                tail: "B-99101", typeCode: "A333", initialDelaySec: 2_400,
                legs: [
                    RailAirportApronLeg(flight: "AL101", from: "TPE", to: "NGO", scheduledOffSec: 28_800, scheduledInSec: 39_600, extraDelaySec: 0),
                    RailAirportApronLeg(flight: "AL102", from: "NGO", to: "TPE", scheduledOffSec: 45_000, scheduledInSec: 57_000, extraDelaySec: 90),
                    RailAirportApronLeg(flight: "AL103", from: "TPE", to: "HKG", scheduledOffSec: 61_200, scheduledInSec: 68_400, extraDelaySec: 0),
                ],
                spare: nil)),
            expected: "B-99101 A333 | AL101 TPE-NGO off=08:40 land=11:35 in=11:40 ready=12:50 delay=+2400s | AL102 NGO-TPE off=12:50 land=16:06 in=16:12 ready=17:22 delay=+1200s | AL103 TPE-HKG off=17:22 land=19:14 in=19:22 ready=20:42 delay=+1320s"),
        RailAirportApronStandardCase(
            id: "C06", scenario: "S06",
            input: .turnaround(RailAirportApronTurnaroundRequest(
                tail: "B-99202", typeCode: "A20N", initialDelaySec: 7_200,
                legs: [
                    RailAirportApronLeg(flight: "AL201", from: "HKG", to: "TPE", scheduledOffSec: 25_200, scheduledInSec: 31_500, extraDelaySec: 0),
                    RailAirportApronLeg(flight: "AL202", from: "TPE", to: "HKG", scheduledOffSec: 34_200, scheduledInSec: 40_800, extraDelaySec: 0),
                    RailAirportApronLeg(flight: "AL203", from: "HKG", to: "KIX", scheduledOffSec: 45_000, scheduledInSec: 58_800, extraDelaySec: 0),
                ],
                spare: RailAirportApronSpare(tail: "B-99209", typeCode: "A20N", airport: "TPE", readySec: 32_400))),
            expected: "B-99202 A20N | AL201 HKG-TPE off=09:00 land=10:39 in=10:45 ready=11:30 delay=+7200s | AL202 TPE-HKG swap->B-99209 off=09:30 land=11:12 in=11:20 ready=12:10 delay=+0s | AL203 HKG-KIX off=12:30 land=16:13 in=16:20 ready=17:05 delay=+0s"),
        RailAirportApronStandardCase(
            id: "C07", scenario: "S07",
            input: .turnaround(RailAirportApronTurnaroundRequest(
                tail: "B-99303", typeCode: "A20N", initialDelaySec: 1_800,
                legs: [
                    RailAirportApronLeg(flight: "AL303", from: "FUK", to: "TSA", scheduledOffSec: 72_900, scheduledInSec: 81_600, extraDelaySec: 0),
                    RailAirportApronLeg(flight: "AL304", from: "TSA", to: "FUK", scheduledOffSec: 113_400, scheduledInSec: 121_800, extraDelaySec: 0),
                ],
                spare: nil)),
            expected: "B-99303 A20N | AL303 FUK-TSA off=20:45 land=23:06 divert->TPE delay=+1800s | AL304 cancelled"),
        RailAirportApronStandardCase(
            id: "C08", scenario: "S08",
            input: .turnaround(RailAirportApronTurnaroundRequest(
                tail: "B-99404", typeCode: "B738", initialDelaySec: 0,
                legs: [
                    RailAirportApronLeg(flight: "AL401", from: "TPE", to: "FUK", scheduledOffSec: 63_000, scheduledInSec: 72_300, extraDelaySec: 5_400),
                    RailAirportApronLeg(flight: "AL402", from: "FUK", to: "TPE", scheduledOffSec: 75_600, scheduledInSec: 83_400, extraDelaySec: 0),
                ],
                spare: nil)),
            expected: "B-99404 B738 | AL401 TPE-FUK off=17:30 land=21:30 in=21:35 ready=22:10 delay=+0s | AL402 FUK-TPE curfewCancel off=22:10 cutoff=22:00"),
        RailAirportApronStandardCase(
            id: "C09", scenario: "S09",
            input: .hold(RailAirportApronHoldRequest(airport: "NGO", link: "NGO-MUSKY", flight: "AL710", inBlockSec: 82_080, passengers: 64)),
            expected: "NGO AL710 hold NGO-MUSKY +480s depart=23:18 clear=23:47 possession=25:00-29:30(16200s)"),
        RailAirportApronStandardCase(
            id: "C10", scenario: "S10",
            input: .hold(RailAirportApronHoldRequest(airport: "KIX", link: "KIX-HARUKA", flight: "AL720", inBlockSec: 80_820, passengers: 95)),
            expected: "KIX AL720 released KIX-HARUKA reason=exceedsMaxHold need=+2760s cap=900s"),
        RailAirportApronStandardCase(
            id: "C11", scenario: "S10",
            input: .hold(RailAirportApronHoldRequest(airport: "KIX", link: "KIX-RAPIT", flight: "AL720", inBlockSec: 80_820, passengers: 95)),
            expected: "KIX AL720 hold KIX-RAPIT +120s depart=23:02 clear=23:40 possession=25:00-29:00(14400s)"),
        RailAirportApronStandardCase(
            id: "C12", scenario: "S11",
            input: .hold(RailAirportApronHoldRequest(airport: "HKG", link: "HKG-AEL", flight: "AL730", inBlockSec: 88_080, passengers: 180)),
            expected: "HKG AL730 released HKG-AEL reason=possessionClash need=+600s possession=14280s<14400s"),
        RailAirportApronStandardCase(
            id: "C13", scenario: "S11",
            input: .hold(RailAirportApronHoldRequest(airport: "TPE", link: "TPE-AMRT", flight: "AL740", inBlockSec: 84_000, passengers: 120)),
            expected: "TPE AL740 hold TPE-AMRT +900s depart=23:50 clear=24:29 possession=24:30-29:00(16200s)"),
        RailAirportApronStandardCase(
            id: "C14", scenario: "S12",
            input: .turnaround(RailAirportApronTurnaroundRequest(
                tail: "B-99505", typeCode: "A20N", initialDelaySec: -600,
                legs: [
                    RailAirportApronLeg(flight: "AL501", from: "TPE", to: "NGO", scheduledOffSec: 28_800, scheduledInSec: 39_600, extraDelaySec: 0),
                ],
                spare: nil)),
            expected: "B-99505 A20N rejected reason=negativeTime"),
        RailAirportApronStandardCase(
            id: "C15", scenario: "S12",
            input: .stand(RailAirportApronStandRequest(
                airport: "TPE", stand: "C5", envelope: .codeE, typeCode: "B77W", wingspanMm: -64_800,
                onSec: 32_400, offSec: 43_200, fallbackTypeCode: nil, fallbackWingspanMm: nil,
                neighbors: [
                    RailAirportApronNeighbor(stand: "C6", centreDistanceMm: 45_000, envelope: .codeC, occupant: nil),
                ])),
            expected: "TPE rejected B77W@C5 reason=nonPositiveLength"),
        RailAirportApronStandardCase(
            id: "C16", scenario: "S12",
            input: .turnaround(RailAirportApronTurnaroundRequest(
                tail: "B-99606", typeCode: "B789", initialDelaySec: 0,
                legs: [
                    RailAirportApronLeg(flight: "AL601", from: "TPE", to: "NGO", scheduledOffSec: 28_800, scheduledInSec: 39_600, extraDelaySec: 0),
                    RailAirportApronLeg(flight: "AL602", from: "NGO", to: "TPE", scheduledOffSec: 37_800, scheduledInSec: 49_200, extraDelaySec: 0),
                ],
                spare: nil)),
            expected: "B-99606 B789 rejected reason=airframeDoubleBooked(AL602)"),
    ]

    /// Every `gameDefault` value, as the audit's `--pending` prints it.
    static let pendingAssumptions: [String] = [
        "constant.standDeferMaxSec",
        "constant.airframeSwapThresholdSec",
        "constant.minHoldPassengers",
        "constant.minimumPossessionSec",
        "airport.NGO",
        "airport.KIX",
        "airport.HKG",
        "airport.TPE",
        "airport.TSA",
        "airport.FUK",
        "link.NGO-MUSKY",
        "link.KIX-HARUKA",
        "link.KIX-RAPIT",
        "link.HKG-AEL",
        "link.TPE-AMRT",
    ]

    static func aircraftType(_ code: String) -> RailAirportApronAircraftType? {
        aircraftTypes.first { type in type.code == code }
    }

    static func airport(_ code: String) -> RailAirportApronAirport? {
        airports.first { airport in airport.code == code }
    }

    static func railLink(_ id: String) -> RailAirportApronRailLink? {
        railLinks.first { link in link.id == id }
    }
}
