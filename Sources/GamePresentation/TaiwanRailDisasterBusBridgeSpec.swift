// Decision 1564 (TW-RAIL-DISASTER-BUS-BRIDGE-SPEC): a value contract for
// a Taiwan Railway (TRA) or Taiwan High Speed Rail (THSR) section cut by an
// earthquake, a washout, a slope failure or a power fault, and bridged by
// road:
//
// 1. the replacement coach fleet: one coach's round trip
//    (`cycleSec = outboundSec + turnLoadSec + returnSec + turnUnloadSec`),
//    the coaches a target headway needs (`ceil(cycleSec / targetHeadwaySec)`),
//    what the reserve fleet actually allows and the seats an hour it carries,
//    seated only (no standing on freeways and mountain roads);
// 2. the queue of stranded passengers: whether it drains or grows, how long
//    it takes, and what passengers are told (bus bridge only, reroute by the
//    other trunk line, stop selling tickets into the cut, or evacuate with a
//    full refund); and the turnback shuttles on both sides of the cut, with
//    the trainsets shared between them, never running into the closure;
// 3. what the railway pays the coach companies (dispatch fee, mileage and
//    drivers' overtime, in whole New Taiwan dollars), with no extra fare for
//    a passenger holding a ticket for the cut section;
// 4. twelve real-place scenarios and sixteen pinned audit cases.
//
// Data and checks only: nothing here reads or changes `GameWorld`, a save,
// a golden scenario, a replay or a map pack. Whole numbers only: seconds
// (`Sec`), minutes (`Min`), meters (`Meters`), passengers (`Pax`), coaches
// (`Buses`), trips, trainsets, permille and New Taiwan dollars (`Ntd`). The
// engine is `TaiwanRailDisasterBusBridgeEngine`; the audit that recomputes
// every case in Python is
// `tools/taiwan-rail/taiwan_rail_disaster_bus_bridge_audit.py`.

import Foundation

// MARK: - Constants

/// Every threshold of the contract. `TaiwanRailDisasterBusBridgeSpec.constants`
/// lists each one again with its unit and whether it is exact mathematics
/// or a game default still to be checked against the operators' practice.
enum TaiwanRailDisasterBusBridgeConstants {
    /// Seats of one highway coach (a game default: a 42-seat coach).
    static let defaultBusCapacityPax = 42
    /// Standing passengers allowed on a bridge coach: none on freeways and mountain roads.
    static let standingPaxAllowed = 0
    /// The most seats a coach in the bridge may declare.
    static let maxBusSeatsPax = 60
    /// Loading at the far end before the coach turns back.
    static let defaultTurnLoadSec = 600
    /// Unloading at the near end before the coach loads again.
    static let defaultTurnUnloadSec = 300
    /// A queue the bridge alone drains within this long needs no other guidance.
    static let bridgeOnlyMaxDrainMin = 90
    /// Stopping ticket sales into the cut removes this share of new arrivals.
    static let suspendTicketingCutPermille = 700
    /// What a coach company is paid per coach called out.
    static let baseDispatchFeeNtd = 6_000
    /// What a coach company is paid per coach kilometre.
    static let perKmFeeNtd = 40
    /// A driver's shift; time in service beyond it is overtime.
    static let driverShiftSec = 28_800
    /// Overtime pay per driver hour.
    static let overtimeNtdPerHour = 300
    /// An emergency callout (night, typhoon, holiday) scales the dispatch fee.
    static let emergencyCalloutPermille = 1_500
    /// Seconds in an hour.
    static let secondsPerHour = 3_600
    /// Seconds in a minute.
    static let secondsPerMinute = 60
    /// Meters in a kilometre.
    static let metersPerKilometer = 1_000
    /// One whole in permille.
    static let permilleDenominator = 1_000
    /// A disaster refund keeps no handling fee.
    static let disasterRefundFeeNtd = 0
    /// A disaster refund costs the company no reputation.
    static let disasterReputationPenalty = 0
    /// A passenger with a ticket for the cut section pays nothing more for the coach.
    static let passengerExtraFareNtd = 0
    /// Every count, length, time and amount input lies in `0 ... maximumInputValue`.
    static let maximumInputValue = 1_000_000
    /// Every coach or trainset count lies in `0 ... maximumBuses`, so no
    /// product in the engine can overflow a 64-bit `Int`.
    static let maximumBuses = 10_000
}

/// Whether a value is exact mathematics or a game default.
enum DisasterBusBridgeValueStatus: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Follows from the definition (a unit, a formula's own arithmetic, a zero the contract fixes).
    case exactMath
    /// Chosen for the game; not yet checked against the operators' practice
    /// (`--pending` in the audit lists every one).
    case gameDefault
}

/// One row of the constants table.
struct DisasterBusBridgeContractConstant: Sendable, Equatable, Hashable, Codable {
    let name: String
    let value: Int
    let unit: String
    let status: DisasterBusBridgeValueStatus
    let note: String
}

// MARK: - Operators, alternates and guidance

/// The railway whose section is cut.
enum DisasterBusBridgeRailOperator: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Taiwan Railway.
    case tra
    /// Taiwan High Speed Rail.
    case thsr
}

/// Another trunk line passengers can be sent round by.
enum DisasterBusBridgeAlternateTrunk: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// No other line reaches the far side.
    case noAlternate
    /// TRA's coast line (竹南–追分–彰化).
    case coastLine
    /// TRA's mountain line (竹南–苗栗–臺中–彰化).
    case mountainLine
    /// TRA's western trunk limited expresses, for THSR passengers.
    case traWestTrunk
    /// THSR, for TRA passengers.
    case thsr
}

/// The spare seats an hour another trunk must offer before passengers are sent round by it.
struct DisasterBusBridgeAlternateRule: Sendable, Equatable, Hashable, Codable {
    let alternate: DisasterBusBridgeAlternateTrunk
    let minSparePaxPerHour: Int
    let status: DisasterBusBridgeValueStatus
    let note: String
}

/// What stranded and arriving passengers are told.
enum DisasterBusBridgeGuidance: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// The coaches clear the queue soon enough on their own.
    case busBridgeOnly
    /// Send passengers round by another trunk line as well.
    case rerouteViaOtherTrunk
    /// Stop selling tickets into the cut so fewer arrive.
    case suspendOriginTicketing
    /// No coach and no other line: evacuate and refund every ticket in full.
    case emergencyEvacWithRefund
}

/// One exact formula of the contract.
struct DisasterBusBridgeFormula: Sendable, Equatable, Hashable, Codable {
    let id: String
    let expression: String
    let status: DisasterBusBridgeValueStatus
}

/// One item still to be checked against the operators' practice.
struct DisasterBusBridgePendingAssumption: Sendable, Equatable, Hashable, Codable {
    let name: String
    let value: String
}

// MARK: - Inputs

/// The coach bridge over a cut section and the queue waiting for it.
struct DisasterBusBridgeRequest: Sendable, Equatable, Hashable, Codable {
    /// Lower-case ASCII letters, digits and hyphens.
    let corridorID: String
    let railOperator: DisasterBusBridgeRailOperator
    /// The road beside the cut is open to coaches.
    let roadOpen: Bool
    /// Near end to far end, by road.
    let outboundSec: Int
    /// Loading at the far end.
    let turnLoadSec: Int
    /// Far end back to near end.
    let returnSec: Int
    /// Unloading at the near end.
    let turnUnloadSec: Int
    /// The interval the bridge aims for between coaches.
    let targetHeadwaySec: Int
    /// Coaches the reserve fleet can send.
    let availableBuses: Int
    /// Seats of one coach.
    let busCapacityPax: Int
    /// Standing passengers asked for (must be `standingPaxAllowed`).
    let standingPax: Int
    /// Passengers already waiting at the near end.
    let strandedPax: Int
    /// Passengers arriving each hour who need to cross.
    let arrivalRatePerHour: Int
    /// The other trunk line that reaches the far side, if any.
    let alternate: DisasterBusBridgeAlternateTrunk
    /// Its spare seats an hour (0 when `alternate` is `.noAlternate`).
    let alternateSparePaxPerHour: Int
}

/// One side of the cut where the remaining trains turn back.
struct DisasterBusBridgeTurnbackSide: Sendable, Equatable, Hashable, Codable {
    /// The station the shuttle turns back at.
    let station: String
    /// Its distance along the line.
    let chainageMeters: Int
    /// Tracks there a train can reverse on.
    let turnbackTracks: Int
    /// One way from the shuttle's other end to this station.
    let runSec: Int
    /// Reversing at each end.
    let turnaroundSec: Int
}

/// The turnback shuttles on both sides of a closed corridor.
struct DisasterBusBridgeTurnbackRequest: Sendable, Equatable, Hashable, Codable {
    let corridorID: String
    /// The closed corridor, along the same chainage as the sides.
    let blockedFromMeters: Int
    let blockedToMeters: Int
    /// The side at lower chainage.
    let north: DisasterBusBridgeTurnbackSide
    /// The side at higher chainage; nil when the closure reaches the line's end.
    let south: DisasterBusBridgeTurnbackSide?
    /// Train pairs an hour the timetable ran through the corridor.
    let scheduledPairsPerHour: Int
    /// Trainsets to share between the sides.
    let availableTrainsets: Int
}

/// One coach company and the coaches it sends.
struct DisasterBusBridgeOperatorShare: Sendable, Equatable, Hashable, Codable {
    /// Lower-case ASCII letters, digits and hyphens.
    let operatorID: String
    let buses: Int
}

/// What the railway owes the coach companies for one bridge.
struct DisasterBusBridgeSettlementRequest: Sendable, Equatable, Hashable, Codable {
    let corridorID: String
    /// In the order the remainder of the split goes to (the first company).
    let operators: [DisasterBusBridgeOperatorShare]
    /// One-way coach runs over the whole event, empty returns included.
    let tripsOperated: Int
    /// One run's length by road.
    let tripMeters: Int
    /// How long each coach and its driver stayed in service.
    let serviceSecPerBus: Int
    /// Called out at night, in a typhoon or on a holiday.
    let emergencyCallout: Bool
    /// An extra fare someone asked passengers to pay (must be 0).
    let requestedPassengerExtraFareNtd: Int
}

// MARK: - Scenarios and audit cases

/// One case's input.
enum DisasterBusBridgeAuditInput: Sendable, Equatable, Hashable, Codable {
    case bridge(DisasterBusBridgeRequest)
    case turnback(DisasterBusBridgeTurnbackRequest)
    case settlement(DisasterBusBridgeSettlementRequest)
}

/// One of the twelve real-place disruption scenarios.
struct DisasterBusBridgeScenario: Sendable, Equatable, Hashable, Codable {
    let id: String
    let railOperator: DisasterBusBridgeRailOperator
    let caseIDs: [String]
    let title: String
}

/// One of the sixteen pinned audit cases and the line it must print.
struct DisasterBusBridgeAuditCase: Sendable, Equatable, Hashable, Codable {
    let id: String
    let scenarioID: String
    let input: DisasterBusBridgeAuditInput
    let expected: String
}

// MARK: - The contract

/// Decision 1564's registry: constants, tables, formulas, scenarios and cases.
enum TaiwanRailDisasterBusBridgeSpec {
    static let decision = 1564
    static let specID = "TW-RAIL-DISASTER-BUS-BRIDGE-SPEC"
    static let formulaVersion = "tw-rail-disaster-bus-bridge-v1"

    static let constants: [DisasterBusBridgeContractConstant] = [
        DisasterBusBridgeContractConstant(name: "defaultBusCapacityPax", value: 42, unit: "passengers", status: .gameDefault, note: "seats of one highway coach"),
        DisasterBusBridgeContractConstant(name: "standingPaxAllowed", value: 0, unit: "passengers", status: .gameDefault, note: "no standing on freeways and mountain roads"),
        DisasterBusBridgeContractConstant(name: "maxBusSeatsPax", value: 60, unit: "passengers", status: .gameDefault, note: "most seats a bridge coach may declare"),
        DisasterBusBridgeContractConstant(name: "defaultTurnLoadSec", value: 600, unit: "seconds", status: .gameDefault, note: "loading at the far end"),
        DisasterBusBridgeContractConstant(name: "defaultTurnUnloadSec", value: 300, unit: "seconds", status: .gameDefault, note: "unloading at the near end"),
        DisasterBusBridgeContractConstant(name: "bridgeOnlyMaxDrainMin", value: 90, unit: "minutes", status: .gameDefault, note: "a queue drained this soon needs no other guidance"),
        DisasterBusBridgeContractConstant(name: "suspendTicketingCutPermille", value: 700, unit: "permille", status: .gameDefault, note: "arrivals removed by stopping ticket sales"),
        DisasterBusBridgeContractConstant(name: "baseDispatchFeeNtd", value: 6_000, unit: "ntd", status: .gameDefault, note: "paid per coach called out"),
        DisasterBusBridgeContractConstant(name: "perKmFeeNtd", value: 40, unit: "ntd", status: .gameDefault, note: "paid per coach kilometre"),
        DisasterBusBridgeContractConstant(name: "driverShiftSec", value: 28_800, unit: "seconds", status: .gameDefault, note: "service beyond it is overtime"),
        DisasterBusBridgeContractConstant(name: "overtimeNtdPerHour", value: 300, unit: "ntd", status: .gameDefault, note: "overtime per driver hour"),
        DisasterBusBridgeContractConstant(name: "emergencyCalloutPermille", value: 1_500, unit: "permille", status: .gameDefault, note: "dispatch fee scale for an emergency callout"),
        DisasterBusBridgeContractConstant(name: "secondsPerHour", value: 3_600, unit: "seconds", status: .exactMath, note: "unit"),
        DisasterBusBridgeContractConstant(name: "secondsPerMinute", value: 60, unit: "seconds", status: .exactMath, note: "unit"),
        DisasterBusBridgeContractConstant(name: "metersPerKilometer", value: 1_000, unit: "meters", status: .exactMath, note: "unit"),
        DisasterBusBridgeContractConstant(name: "permilleDenominator", value: 1_000, unit: "permille", status: .exactMath, note: "one whole"),
        DisasterBusBridgeContractConstant(name: "disasterRefundFeeNtd", value: 0, unit: "ntd", status: .exactMath, note: "a disaster refund keeps no fee"),
        DisasterBusBridgeContractConstant(name: "disasterReputationPenalty", value: 0, unit: "points", status: .exactMath, note: "a disaster refund costs no reputation"),
        DisasterBusBridgeContractConstant(name: "passengerExtraFareNtd", value: 0, unit: "ntd", status: .exactMath, note: "no extra fare on the coach"),
        DisasterBusBridgeContractConstant(name: "maximumInputValue", value: 1_000_000, unit: "any", status: .exactMath, note: "overflow guard, not an operating threshold"),
        DisasterBusBridgeContractConstant(name: "maximumBuses", value: 10_000, unit: "buses", status: .exactMath, note: "overflow guard for coach and trainset counts"),
    ]

    /// The spare seats each other trunk must offer (game defaults).
    static let alternateRules: [DisasterBusBridgeAlternateRule] = [
        DisasterBusBridgeAlternateRule(alternate: .coastLine, minSparePaxPerHour: 200, status: .gameDefault, note: "mountain line passengers round by the coast line"),
        DisasterBusBridgeAlternateRule(alternate: .mountainLine, minSparePaxPerHour: 200, status: .gameDefault, note: "coast line passengers round by the mountain line"),
        DisasterBusBridgeAlternateRule(alternate: .traWestTrunk, minSparePaxPerHour: 300, status: .gameDefault, note: "THSR passengers on TRA limited expresses"),
        DisasterBusBridgeAlternateRule(alternate: .thsr, minSparePaxPerHour: 300, status: .gameDefault, note: "TRA passengers on THSR"),
    ]

    /// The order the guidance is tried in, first that applies wins (a game default).
    static let guidanceOrder: [DisasterBusBridgeGuidance] = [.busBridgeOnly, .rerouteViaOtherTrunk, .suspendOriginTicketing, .emergencyEvacWithRefund]

    static let formulas: [DisasterBusBridgeFormula] = [
        DisasterBusBridgeFormula(id: "cycleSec", expression: "outboundSec + turnLoadSec + returnSec + turnUnloadSec", status: .exactMath),
        DisasterBusBridgeFormula(id: "requiredBuses", expression: "ceil(cycleSec / targetHeadwaySec)", status: .exactMath),
        DisasterBusBridgeFormula(id: "dispatchedBuses", expression: "roadOpen ? min(requiredBuses, availableBuses) : 0", status: .exactMath),
        DisasterBusBridgeFormula(id: "headwaySec", expression: "max(targetHeadwaySec, ceil(cycleSec / dispatchedBuses))", status: .exactMath),
        DisasterBusBridgeFormula(id: "hourlyCapacityPax", expression: "floor(3600 / headwaySec) * busCapacityPax", status: .exactMath),
        DisasterBusBridgeFormula(id: "netDrainPerHour", expression: "hourlyCapacityPax - arrivalRatePerHour", status: .exactMath),
        DisasterBusBridgeFormula(id: "drainMin", expression: "ceil(strandedPax * 60 / netDrainPerHour) when netDrainPerHour > 0", status: .exactMath),
        DisasterBusBridgeFormula(id: "sideCycleSec", expression: "2 * (runSec + turnaroundSec)", status: .exactMath),
        DisasterBusBridgeFormula(id: "trainsetsNeeded", expression: "ceil(sideCycleSec * scheduledPairsPerHour / 3600)", status: .exactMath),
        DisasterBusBridgeFormula(id: "sidePairsPerHour", expression: "min(scheduledPairsPerHour, floor(trainsets * 3600 / sideCycleSec))", status: .exactMath),
        DisasterBusBridgeFormula(id: "blockedCorridorGuard", expression: "north.chainageMeters <= blockedFromMeters && south.chainageMeters >= blockedToMeters", status: .exactMath),
        DisasterBusBridgeFormula(id: "payableNtd", expression: "ceil(base) + ceil(trips * tripMeters * perKmFeeNtd / 1000) + ceil(overtimeSec * buses * overtimeNtdPerHour / 3600)", status: .exactMath),
        DisasterBusBridgeFormula(id: "zeroPassengerCharge", expression: "passengerExtraFareNtd == 0 && disasterRefundFeeNtd == 0 && disasterReputationPenalty == 0", status: .exactMath),
    ]

    /// Every game default, as `--pending` in the audit prints it.
    static var pendingAssumptions: [DisasterBusBridgePendingAssumption] {
        constants.filter { row in row.status == .gameDefault }.map { row in DisasterBusBridgePendingAssumption(name: "constant." + row.name, value: String(row.value) + " " + row.unit) }
            + alternateRules.map { row in DisasterBusBridgePendingAssumption(name: "alternate." + row.alternate.rawValue, value: String(row.minSparePaxPerHour) + " passengers/hour") }
            + [DisasterBusBridgePendingAssumption(name: "guidanceOrder", value: guidanceOrder.map(\.rawValue).joined(separator: ">"))]
    }

    static let standardScenarios: [DisasterBusBridgeScenario] = [
        DisasterBusBridgeScenario(id: "S01", railOperator: .tra, caseIDs: ["C01", "C02"], title: "北迴線蘇澳新↔花蓮強震中斷：蘇花公路接駁跟不上，停售進入斷區間的車票，兩端折返"),
        DisasterBusBridgeScenario(id: "S02", railOperator: .tra, caseIDs: ["C03", "C04"], title: "臺東線鳳林↔玉里單線路基淘空：台9線接駁可自行消化，花蓮與臺東兩端折返"),
        DisasterBusBridgeScenario(id: "S03", railOperator: .tra, caseIDs: ["C05", "C06"], title: "集集支線濁水↔車埕邊坡阻斷：公路同斷、無替代路網，全額退票，二水↔濁水單端折返"),
        DisasterBusBridgeScenario(id: "S04", railOperator: .thsr, caseIDs: ["C07", "C08"], title: "高鐵苗栗↔台中供電設備故障雙線暫停：國道接駁加臺鐵自強號替代，南港與左營兩端折返"),
        DisasterBusBridgeScenario(id: "S05", railOperator: .tra, caseIDs: ["C09"], title: "山線三義↔豐原豪雨：接駁加海線互轉"),
        DisasterBusBridgeScenario(id: "S06", railOperator: .tra, caseIDs: ["C10"], title: "南迴線枋寮↔大武豪雨：兩家客運緊急包車拆帳"),
        DisasterBusBridgeScenario(id: "S07", railOperator: .tra, caseIDs: ["C11"], title: "宜蘭線牡丹↔大里落石：儲備車隊不足仍可自行消化"),
        DisasterBusBridgeScenario(id: "S08", railOperator: .tra, caseIDs: ["C12"], title: "平溪線十分↔菁桐邊坡：山路接駁要求站立載客，拒絕"),
        DisasterBusBridgeScenario(id: "S09", railOperator: .tra, caseIDs: ["C13"], title: "內灣線竹東↔內灣豪雨：滯留人數為負的輸入，拒絕"),
        DisasterBusBridgeScenario(id: "S10", railOperator: .thsr, caseIDs: ["C14"], title: "高鐵嘉義↔台南強震：折返站落在封鎖區間內，拒絕"),
        DisasterBusBridgeScenario(id: "S11", railOperator: .tra, caseIDs: ["C15"], title: "海線大甲↔日南豪雨：向持票旅客加收接駁差額，拒絕"),
        DisasterBusBridgeScenario(id: "S12", railOperator: .thsr, caseIDs: ["C16"], title: "高鐵新竹↔苗栗雙線暫停：單一客運國道接駁結算"),
    ]

    static let standardAuditCases: [DisasterBusBridgeAuditCase] = [
        DisasterBusBridgeAuditCase(
            id: "C01", scenarioID: "S01",
            input: .bridge(DisasterBusBridgeRequest(corridorID: "suao-hualien", railOperator: .tra, roadOpen: true, outboundSec: 5_700, turnLoadSec: 600, returnSec: 5_400, turnUnloadSec: 300, targetHeadwaySec: 600, availableBuses: 18, busCapacityPax: 42, standingPax: 0, strandedPax: 1_200, arrivalRatePerHour: 480, alternate: .noAlternate, alternateSparePaxPerHour: 0)),
            expected: "C01 bridge corridor=suao-hualien operator=tra road=open cycle=12000s required=20 available=18 dispatched=18 shortfall=2 headway=667s tripsPerHour=5 capacity=210pph stranded=1200 arrival=480pph net=-270pph drain=diverging guidance=suspendOriginTicketing alternate=noAlternate spare=0pph afterNet=66pph after=1091min refund=onRequest fee=0ntd reputation=0 extraFare=0ntd"
        ),
        DisasterBusBridgeAuditCase(
            id: "C02", scenarioID: "S01",
            input: .turnback(DisasterBusBridgeTurnbackRequest(corridorID: "suao-hualien", blockedFromMeters: 0, blockedToMeters: 79_200, north: DisasterBusBridgeTurnbackSide(station: "蘇澳新", chainageMeters: 0, turnbackTracks: 2, runSec: 7_200, turnaroundSec: 900), south: DisasterBusBridgeTurnbackSide(station: "花蓮", chainageMeters: 79_200, turnbackTracks: 3, runSec: 9_000, turnaroundSec: 900), scheduledPairsPerHour: 3, availableTrainsets: 24)),
            expected: "C02 turnback corridor=suao-hualien blocked=0m..79200m scheduled=3 available=24 north=蘇澳新@0m cycle=16200s need=14 got=10 pairs=2 south=花蓮@79200m cycle=19800s need=17 got=14 pairs=2 spare=0 guard=true"
        ),
        DisasterBusBridgeAuditCase(
            id: "C03", scenarioID: "S02",
            input: .bridge(DisasterBusBridgeRequest(corridorID: "fenglin-yuli", railOperator: .tra, roadOpen: true, outboundSec: 3_000, turnLoadSec: 600, returnSec: 2_700, turnUnloadSec: 300, targetHeadwaySec: 900, availableBuses: 10, busCapacityPax: 42, standingPax: 0, strandedPax: 100, arrivalRatePerHour: 90, alternate: .noAlternate, alternateSparePaxPerHour: 0)),
            expected: "C03 bridge corridor=fenglin-yuli operator=tra road=open cycle=6600s required=8 available=10 dispatched=8 shortfall=0 headway=900s tripsPerHour=4 capacity=168pph stranded=100 arrival=90pph net=78pph drain=77min guidance=busBridgeOnly alternate=noAlternate spare=0pph afterNet=78pph after=77min refund=onRequest fee=0ntd reputation=0 extraFare=0ntd"
        ),
        DisasterBusBridgeAuditCase(
            id: "C04", scenarioID: "S02",
            input: .turnback(DisasterBusBridgeTurnbackRequest(corridorID: "fenglin-yuli", blockedFromMeters: 39_200, blockedToMeters: 87_600, north: DisasterBusBridgeTurnbackSide(station: "鳳林", chainageMeters: 39_200, turnbackTracks: 1, runSec: 2_400, turnaroundSec: 600), south: DisasterBusBridgeTurnbackSide(station: "玉里", chainageMeters: 87_600, turnbackTracks: 2, runSec: 4_800, turnaroundSec: 600), scheduledPairsPerHour: 2, availableTrainsets: 12)),
            expected: "C04 turnback corridor=fenglin-yuli blocked=39200m..87600m scheduled=2 available=12 north=鳳林@39200m cycle=6000s need=4 got=4 pairs=2 south=玉里@87600m cycle=10800s need=6 got=6 pairs=2 spare=2 guard=true"
        ),
        DisasterBusBridgeAuditCase(
            id: "C05", scenarioID: "S03",
            input: .bridge(DisasterBusBridgeRequest(corridorID: "zhuoshui-checheng", railOperator: .tra, roadOpen: false, outboundSec: 1_500, turnLoadSec: 600, returnSec: 1_500, turnUnloadSec: 300, targetHeadwaySec: 1_800, availableBuses: 6, busCapacityPax: 42, standingPax: 0, strandedPax: 80, arrivalRatePerHour: 40, alternate: .noAlternate, alternateSparePaxPerHour: 0)),
            expected: "C05 bridge corridor=zhuoshui-checheng operator=tra road=closed cycle=3900s required=3 available=6 dispatched=0 shortfall=3 headway=- tripsPerHour=0 capacity=0pph stranded=80 arrival=40pph net=-40pph drain=diverging guidance=emergencyEvacWithRefund alternate=noAlternate spare=0pph afterNet=- after=- refund=all fee=0ntd reputation=0 extraFare=0ntd"
        ),
        DisasterBusBridgeAuditCase(
            id: "C06", scenarioID: "S03",
            input: .turnback(DisasterBusBridgeTurnbackRequest(corridorID: "zhuoshui-checheng", blockedFromMeters: 10_500, blockedToMeters: 29_700, north: DisasterBusBridgeTurnbackSide(station: "濁水", chainageMeters: 10_500, turnbackTracks: 1, runSec: 900, turnaroundSec: 300), south: nil, scheduledPairsPerHour: 1, availableTrainsets: 1)),
            expected: "C06 turnback corridor=zhuoshui-checheng blocked=10500m..29700m scheduled=1 available=1 north=濁水@10500m cycle=2400s need=1 got=1 pairs=1 south=none spare=0 guard=true"
        ),
        DisasterBusBridgeAuditCase(
            id: "C07", scenarioID: "S04",
            input: .bridge(DisasterBusBridgeRequest(corridorID: "thsr-miaoli-taichung", railOperator: .thsr, roadOpen: true, outboundSec: 3_000, turnLoadSec: 600, returnSec: 2_700, turnUnloadSec: 300, targetHeadwaySec: 300, availableBuses: 12, busCapacityPax: 42, standingPax: 0, strandedPax: 3_000, arrivalRatePerHour: 2_400, alternate: .traWestTrunk, alternateSparePaxPerHour: 2_600)),
            expected: "C07 bridge corridor=thsr-miaoli-taichung operator=thsr road=open cycle=6600s required=22 available=12 dispatched=12 shortfall=10 headway=550s tripsPerHour=6 capacity=252pph stranded=3000 arrival=2400pph net=-2148pph drain=diverging guidance=rerouteViaOtherTrunk alternate=traWestTrunk spare=2600pph afterNet=452pph after=399min refund=onRequest fee=0ntd reputation=0 extraFare=0ntd"
        ),
        DisasterBusBridgeAuditCase(
            id: "C08", scenarioID: "S04",
            input: .turnback(DisasterBusBridgeTurnbackRequest(corridorID: "thsr-miaoli-taichung", blockedFromMeters: 104_900, blockedToMeters: 165_700, north: DisasterBusBridgeTurnbackSide(station: "苗栗", chainageMeters: 104_900, turnbackTracks: 2, runSec: 2_700, turnaroundSec: 900), south: DisasterBusBridgeTurnbackSide(station: "台中", chainageMeters: 165_700, turnbackTracks: 4, runSec: 3_600, turnaroundSec: 900), scheduledPairsPerHour: 6, availableTrainsets: 22)),
            expected: "C08 turnback corridor=thsr-miaoli-taichung blocked=104900m..165700m scheduled=6 available=22 north=苗栗@104900m cycle=7200s need=12 got=9 pairs=4 south=台中@165700m cycle=9000s need=15 got=13 pairs=5 spare=0 guard=true"
        ),
        DisasterBusBridgeAuditCase(
            id: "C09", scenarioID: "S05",
            input: .bridge(DisasterBusBridgeRequest(corridorID: "sanyi-fengyuan", railOperator: .tra, roadOpen: true, outboundSec: 2_400, turnLoadSec: 600, returnSec: 2_100, turnUnloadSec: 300, targetHeadwaySec: 600, availableBuses: 9, busCapacityPax: 42, standingPax: 0, strandedPax: 400, arrivalRatePerHour: 360, alternate: .coastLine, alternateSparePaxPerHour: 500)),
            expected: "C09 bridge corridor=sanyi-fengyuan operator=tra road=open cycle=5400s required=9 available=9 dispatched=9 shortfall=0 headway=600s tripsPerHour=6 capacity=252pph stranded=400 arrival=360pph net=-108pph drain=diverging guidance=rerouteViaOtherTrunk alternate=coastLine spare=500pph afterNet=392pph after=62min refund=onRequest fee=0ntd reputation=0 extraFare=0ntd"
        ),
        DisasterBusBridgeAuditCase(
            id: "C10", scenarioID: "S06",
            input: .settlement(DisasterBusBridgeSettlementRequest(corridorID: "fangliao-dawu", operators: [DisasterBusBridgeOperatorShare(operatorID: "pingtung-bus", buses: 8), DisasterBusBridgeOperatorShare(operatorID: "dingdong-bus", buses: 6)], tripsOperated: 170, tripMeters: 52_000, serviceSecPerBus: 36_000, emergencyCallout: true, requestedPassengerExtraFareNtd: 0)),
            expected: "C10 settlement corridor=fangliao-dawu buses=14 trips=170 tripMeters=52000 callout=emergency base=126000ntd mileage=353600ntd overtimeSec=7200s overtime=8400ntd payable=488000ntd split=[pingtung-bus:278858,dingdong-bus:209142] extraFare=0ntd"
        ),
        DisasterBusBridgeAuditCase(
            id: "C11", scenarioID: "S07",
            input: .bridge(DisasterBusBridgeRequest(corridorID: "mudan-dali", railOperator: .tra, roadOpen: true, outboundSec: 1_800, turnLoadSec: 600, returnSec: 1_800, turnUnloadSec: 300, targetHeadwaySec: 600, availableBuses: 5, busCapacityPax: 42, standingPax: 0, strandedPax: 60, arrivalRatePerHour: 100, alternate: .noAlternate, alternateSparePaxPerHour: 0)),
            expected: "C11 bridge corridor=mudan-dali operator=tra road=open cycle=4500s required=8 available=5 dispatched=5 shortfall=3 headway=900s tripsPerHour=4 capacity=168pph stranded=60 arrival=100pph net=68pph drain=53min guidance=busBridgeOnly alternate=noAlternate spare=0pph afterNet=68pph after=53min refund=onRequest fee=0ntd reputation=0 extraFare=0ntd"
        ),
        DisasterBusBridgeAuditCase(
            id: "C12", scenarioID: "S08",
            input: .bridge(DisasterBusBridgeRequest(corridorID: "shifen-jingtong", railOperator: .tra, roadOpen: true, outboundSec: 1_200, turnLoadSec: 600, returnSec: 1_200, turnUnloadSec: 300, targetHeadwaySec: 900, availableBuses: 4, busCapacityPax: 42, standingPax: 8, strandedPax: 150, arrivalRatePerHour: 120, alternate: .noAlternate, alternateSparePaxPerHour: 0)),
            expected: "C12 bridge corridor=shifen-jingtong rejected=standingNotAllowed"
        ),
        DisasterBusBridgeAuditCase(
            id: "C13", scenarioID: "S09",
            input: .bridge(DisasterBusBridgeRequest(corridorID: "zhudong-neiwan", railOperator: .tra, roadOpen: true, outboundSec: 1_500, turnLoadSec: 600, returnSec: 1_500, turnUnloadSec: 300, targetHeadwaySec: 1_200, availableBuses: 4, busCapacityPax: 42, standingPax: 0, strandedPax: -30, arrivalRatePerHour: 60, alternate: .noAlternate, alternateSparePaxPerHour: 0)),
            expected: "C13 bridge corridor=zhudong-neiwan rejected=outOfRange field=strandedPax"
        ),
        DisasterBusBridgeAuditCase(
            id: "C14", scenarioID: "S10",
            input: .turnback(DisasterBusBridgeTurnbackRequest(corridorID: "thsr-chiayi-tainan", blockedFromMeters: 251_600, blockedToMeters: 314_000, north: DisasterBusBridgeTurnbackSide(station: "嘉義", chainageMeters: 251_600, turnbackTracks: 2, runSec: 4_800, turnaroundSec: 900), south: DisasterBusBridgeTurnbackSide(station: "台南", chainageMeters: 299_000, turnbackTracks: 2, runSec: 900, turnaroundSec: 900), scheduledPairsPerHour: 6, availableTrainsets: 20)),
            expected: "C14 turnback corridor=thsr-chiayi-tainan rejected=turnbackInsideBlockedCorridor station=台南"
        ),
        DisasterBusBridgeAuditCase(
            id: "C15", scenarioID: "S11",
            input: .settlement(DisasterBusBridgeSettlementRequest(corridorID: "dajia-rinan", operators: [DisasterBusBridgeOperatorShare(operatorID: "fengyuan-bus", buses: 5)], tripsOperated: 80, tripMeters: 9_000, serviceSecPerBus: 18_000, emergencyCallout: false, requestedPassengerExtraFareNtd: 50)),
            expected: "C15 settlement corridor=dajia-rinan rejected=passengerExtraFareForbidden"
        ),
        DisasterBusBridgeAuditCase(
            id: "C16", scenarioID: "S12",
            input: .settlement(DisasterBusBridgeSettlementRequest(corridorID: "thsr-hsinchu-miaoli", operators: [DisasterBusBridgeOperatorShare(operatorID: "kuo-kuang", buses: 10)], tripsOperated: 60, tripMeters: 38_000, serviceSecPerBus: 21_600, emergencyCallout: false, requestedPassengerExtraFareNtd: 0)),
            expected: "C16 settlement corridor=thsr-hsinchu-miaoli buses=10 trips=60 tripMeters=38000 callout=normal base=60000ntd mileage=91200ntd overtimeSec=0s overtime=0ntd payable=151200ntd split=[kuo-kuang:151200] extraFare=0ntd"
        ),
    ]
}
