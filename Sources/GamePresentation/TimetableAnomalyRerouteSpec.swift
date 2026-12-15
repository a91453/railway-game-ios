// Decision 1521 (TIMETABLE-ANOMALY-REROUTE-COMPENSATION-SPEC): a value
// contract for three things a dispatcher and a passenger meet when a real
// timetable goes wrong, in four regions (Taiwan, Japan, Hong Kong,
// Finland):
//
// 1. four timetable and live-operation anomalies (bunching, a short
//    terminal turnaround, a missed transfer, a train standing between
//    stations) and a four-step severity;
// 2. alternative detour routes ranked by generalized minutes, with the
//    unviable ones (too many transfers, too long) set aside;
// 3. delay refunds and the reputation points one late run costs, by region
//    and service category.
//
// Data and checks only: nothing here reads or changes `GameWorld`, a save,
// a golden scenario, a replay or a map pack. Whole numbers only: seconds
// (`Sec`), minutes (`Min`), permille, and money in each currency's smallest
// unit (TWD yuan, JPY yen, HKD cents, EUR cents). The engine is
// `TimetableAnomalyRerouteEngine`; the audit that recomputes every pinned
// case in Python is `tools/timetable-checks/timetable_anomaly_reroute_audit.py`.

import Foundation

// MARK: - Constants

/// Every threshold and weight of the contract. `TimetableAnomalyRerouteRegistry.constants`
/// lists each one again with its unit and whether it is exact mathematics
/// or a game default still to be checked against each operator's terms.
enum TimetableAnomalyRerouteConstants {
    /// Bunching: the measured headway is below this share of the timetabled one.
    static let bunchingHeadwayPermille = 400
    /// Bunching is only looked for when the timetabled headway is at least this.
    static let bunchingMinimumScheduledHeadwaySec = 180
    /// A train standing outside a station this long raises a stall warning.
    static let stallWarningSec = 360
    /// The contract's own red line: a stall this long is critical.
    static let deadlockRedLineSec = 600
    /// Severity: the largest single impact that makes a report a warning.
    static let warningImpactSec = 300
    /// Severity: the largest single impact that makes a report critical.
    static let criticalImpactSec = 900
    /// Severity: this many anomalies at once make a report a warning.
    static let warningAnomalyCount = 2
    /// Severity: this many anomalies at once make a report critical.
    static let criticalAnomalyCount = 3
    /// A delay this long (or an interruption) asks for detour routes.
    static let rerouteTriggerDelaySec = 600
    /// Generalized minutes: each waiting minute counts this many times.
    static let waitMinuteWeight = 2
    /// Generalized minutes: each transfer adds this many minutes.
    static let transferPenaltyMin = 6
    /// Generalized minutes: an extra fare equal to the whole original fare
    /// (100%) adds this many minutes, pro rata, rounded down.
    static let fareExcessPenaltyMinPerFullFare = 30
    /// A detour with more transfers than this is unviable.
    static let maxTransfers = 3
    /// A detour whose wait plus ride exceeds this share of the original trip is unviable.
    static let maxDurationPermille = 2_500
    /// One late run never costs more reputation points than this.
    static let maxPenaltyPerIncident = 25
    /// One whole in permille.
    static let permilleDenominator = 1_000
    /// Every numeric input lies in `0 ... maximumInputValue`, so no product
    /// in the engine can overflow a 64-bit `Int`.
    static let maximumInputValue = 1_000_000_000
}

/// Whether a value is exact mathematics or a game default.
enum TimetableAnomalyValueStatus: String, Sendable, Equatable, Codable, CaseIterable {
    /// Follows from the definition (a unit, a formula's own arithmetic).
    case exactMath
    /// Chosen for the game; not yet checked against the operators' terms
    /// (`--pending` in the audit lists every one).
    case gameDefault
}

/// One row of the constants table.
struct TimetableAnomalyContractConstant: Sendable, Equatable, Codable {
    let name: String
    let value: Int
    let unit: String
    let status: TimetableAnomalyValueStatus
    let note: String
}

/// One exact formula of the contract, written as the engine computes it.
struct TimetableAnomalyContractFormula: Sendable, Equatable, Codable {
    let id: String
    let expression: String
    let status: TimetableAnomalyValueStatus
}

// MARK: - Anomalies

/// The four anomalies the detector knows.
enum TimetableAnomalyKind: String, Sendable, Equatable, Codable, CaseIterable {
    case headwayBunching
    case terminalTurnaroundShortfall
    case missedTransferCascade
    case prolongedSectionStall
}

/// The four severities of a report, mildest first.
enum TimetableAnomalySeverity: String, Sendable, Equatable, Codable, CaseIterable {
    case normal
    case advisory
    case warning
    case critical
}

/// One observation handed to the detector. Only the fields of its kind are
/// read (the others stay 0); build one with the four factories.
struct TimetableAnomalyObservation: Sendable, Equatable, Codable {
    let kind: TimetableAnomalyKind
    let subjectID: String
    var scheduledHeadwaySec = 0
    var measuredHeadwaySec = 0
    var arrivalSec = 0
    var minimumTurnaroundSec = 0
    var nextDepartureSec = 0
    var feederArrivalSec = 0
    var minimumWalkSec = 0
    var connectingDepartureSec = 0
    var maximumWaitGraceSec = 0
    var stallSec = 0
    var isInStation = false

    /// Two same-direction trains: the timetabled and the measured gap.
    static func bunching(_ subjectID: String, scheduledHeadwaySec: Int, measuredHeadwaySec: Int) -> Self {
        Self(kind: .headwayBunching, subjectID: subjectID, scheduledHeadwaySec: scheduledHeadwaySec, measuredHeadwaySec: measuredHeadwaySec)
    }

    /// A train reaching a terminal, its minimum turnaround and the next
    /// timetabled departure it works (clock seconds).
    static func turnaround(_ subjectID: String, arrivalSec: Int, minimumTurnaroundSec: Int, nextDepartureSec: Int) -> Self {
        Self(kind: .terminalTurnaroundShortfall, subjectID: subjectID, arrivalSec: arrivalSec, minimumTurnaroundSec: minimumTurnaroundSec, nextDepartureSec: nextDepartureSec)
    }

    /// A feeder's measured arrival, the walk to the connection, the
    /// connection's departure and how long it may be held (clock seconds).
    static func transfer(_ subjectID: String, feederArrivalSec: Int, minimumWalkSec: Int, connectingDepartureSec: Int, maximumWaitGraceSec: Int) -> Self {
        Self(kind: .missedTransferCascade, subjectID: subjectID, feederArrivalSec: feederArrivalSec, minimumWalkSec: minimumWalkSec, connectingDepartureSec: connectingDepartureSec, maximumWaitGraceSec: maximumWaitGraceSec)
    }

    /// A train standing still this long, between stations or at one.
    static func stall(_ subjectID: String, stallSec: Int, isInStation: Bool) -> Self {
        Self(kind: .prolongedSectionStall, subjectID: subjectID, stallSec: stallSec, isInStation: isInStation)
    }
}

// MARK: - Detours

/// What kind of way round a candidate is.
enum TimetableDetourKind: String, Sendable, Equatable, Codable, CaseIterable {
    case waitOriginal
    case parallelRail
    case metroOrPrivate
    case shuttleBus
}

/// One candidate way to the destination. Route ids are lower-case ASCII
/// letters, digits and hyphens, so their order is the same byte order in
/// Swift and Python.
struct TimetableDetourCandidate: Sendable, Equatable, Codable {
    let routeID: String
    let kind: TimetableDetourKind
    let inVehicleMin: Int
    let waitMin: Int
    let transferCount: Int
    /// Fare on top of the original ticket, in the currency's smallest unit.
    let extraFareMinor: Int
}

/// The trip that went wrong and the candidates to rank.
struct TimetableRerouteRequest: Sendable, Equatable, Codable {
    /// The original trip's timetabled ride, minutes (> 0).
    let originalTripMin: Int
    /// The original ticket, in the currency's smallest unit (> 0).
    let originalFareMinor: Int
    /// The delay expected on the original route.
    let delaySec: Int
    /// The original route is cut (no train runs through).
    let isInterrupted: Bool
    let candidates: [TimetableDetourCandidate]
}

// MARK: - Compensation

/// The four regions, each with its own currency.
enum TimetableDelayRegion: String, Sendable, Equatable, Codable, CaseIterable {
    case taiwan
    case japan
    case hongKong
    case finland

    /// The smallest unit amounts are counted in.
    var currencyUnit: String {
        switch self {
        case .taiwan: "TWD"
        case .japan: "JPY"
        case .hongKong: "HKD-cent"
        case .finland: "EUR-cent"
        }
    }
}

/// The service categories refunds are set by.
enum TimetableDelayServiceCategory: String, Sendable, Equatable, Codable, CaseIterable {
    /// Taiwan High Speed Rail and reserved-seat Taiwan Railway trains.
    case taiwanIntercity
    /// Shinkansen and limited expresses in Japan.
    case japanExpress
    /// Urban and commuter lines in Japan, Hong Kong and Taiwan.
    case urbanMetro
    /// VR long-distance and commuter trains in Finland.
    case finlandRail

    /// The regions a category may be used in.
    var regions: [TimetableDelayRegion] {
        switch self {
        case .taiwanIntercity: [.taiwan]
        case .japanExpress: [.japan]
        case .urbanMetro: [.taiwan, .japan, .hongKong]
        case .finlandRail: [.finland]
        }
    }
}

/// What a refund share is taken of.
enum TimetableRefundBase: String, Sendable, Equatable, Codable, CaseIterable {
    case none
    case wholeFare
    case expressSurcharge
}

/// One delay band of a category: `lowerMin ..< upperMinExclusive` minutes
/// (no upper bound when `nil`).
struct TimetableRefundTier: Sendable, Equatable, Codable {
    let category: TimetableDelayServiceCategory
    let lowerMin: Int
    let upperMinExclusive: Int?
    let refundPermille: Int
    let base: TimetableRefundBase
    let issuesCertificate: Bool
    let reputationBonusPoints: Int
    let status: TimetableAnomalyValueStatus
    let source: String

    func contains(_ delayMin: Int) -> Bool {
        delayMin >= lowerMin && (upperMinExclusive.map { delayMin < $0 } ?? true)
    }
}

/// Reputation points a category's late run costs: one per
/// `minutesPerPoint` whole minutes of delay, plus its tier's bonus.
struct TimetableReputationRule: Sendable, Equatable, Codable {
    let category: TimetableDelayServiceCategory
    let minutesPerPoint: Int
    let status: TimetableAnomalyValueStatus
    let source: String
}

/// One late run to compensate.
struct TimetableDelayIncident: Sendable, Equatable, Codable {
    let region: TimetableDelayRegion
    let category: TimetableDelayServiceCategory
    let delayMin: Int
    /// The whole ticket (fare plus any surcharge), smallest unit.
    let wholeFareMinor: Int
    /// The express (limited-express) surcharge alone, smallest unit.
    let expressSurchargeMinor: Int
}

// MARK: - Scenarios and cases

/// One of the twelve regional dispatch and compensation scenarios.
struct TimetableAnomalyScenario: Sendable, Equatable, Codable {
    let id: String
    let region: TimetableDelayRegion
    let title: String
    let caseIDs: [String]
}

/// What a pinned case computes.
enum TimetableAnomalyCaseInput: Sendable, Equatable, Codable {
    case anomaly([TimetableAnomalyObservation])
    case reroute(TimetableRerouteRequest)
    case refund(TimetableDelayIncident)
}

/// One of the sixteen pinned verification cases and its exact output line.
struct TimetableAnomalyVerificationCase: Sendable, Equatable, Codable {
    let id: String
    let scenarioID: String
    let input: TimetableAnomalyCaseInput
    let expected: String
}

// MARK: - Registry

enum TimetableAnomalyRerouteRegistry {
    private typealias C = TimetableAnomalyRerouteConstants

    static let decision = 1521
    static let contractID = "TIMETABLE-ANOMALY-REROUTE-COMPENSATION-SPEC"

    static let constants: [TimetableAnomalyContractConstant] = [
        TimetableAnomalyContractConstant(name: "bunchingHeadwayPermille", value: C.bunchingHeadwayPermille, unit: "permille", status: .gameDefault, note: "measured < 400 permille of timetabled"),
        TimetableAnomalyContractConstant(name: "bunchingMinimumScheduledHeadwaySec", value: C.bunchingMinimumScheduledHeadwaySec, unit: "s", status: .gameDefault, note: "dense lines only"),
        TimetableAnomalyContractConstant(name: "stallWarningSec", value: C.stallWarningSec, unit: "s", status: .gameDefault, note: "early warning, 6 min"),
        TimetableAnomalyContractConstant(name: "deadlockRedLineSec", value: C.deadlockRedLineSec, unit: "s", status: .gameDefault, note: "the contract's own 10 min red line"),
        TimetableAnomalyContractConstant(name: "warningImpactSec", value: C.warningImpactSec, unit: "s", status: .gameDefault, note: "severity ladder"),
        TimetableAnomalyContractConstant(name: "criticalImpactSec", value: C.criticalImpactSec, unit: "s", status: .gameDefault, note: "severity ladder"),
        TimetableAnomalyContractConstant(name: "warningAnomalyCount", value: C.warningAnomalyCount, unit: "count", status: .gameDefault, note: "severity ladder"),
        TimetableAnomalyContractConstant(name: "criticalAnomalyCount", value: C.criticalAnomalyCount, unit: "count", status: .gameDefault, note: "severity ladder"),
        TimetableAnomalyContractConstant(name: "rerouteTriggerDelaySec", value: C.rerouteTriggerDelaySec, unit: "s", status: .gameDefault, note: "10 min or an interruption"),
        TimetableAnomalyContractConstant(name: "waitMinuteWeight", value: C.waitMinuteWeight, unit: "factor", status: .gameDefault, note: "waiting counts double"),
        TimetableAnomalyContractConstant(name: "transferPenaltyMin", value: C.transferPenaltyMin, unit: "min", status: .gameDefault, note: "per transfer"),
        TimetableAnomalyContractConstant(name: "fareExcessPenaltyMinPerFullFare", value: C.fareExcessPenaltyMinPerFullFare, unit: "min", status: .gameDefault, note: "per 100 percent extra fare, pro rata"),
        TimetableAnomalyContractConstant(name: "maxTransfers", value: C.maxTransfers, unit: "count", status: .gameDefault, note: "4 transfers are unviable"),
        TimetableAnomalyContractConstant(name: "maxDurationPermille", value: C.maxDurationPermille, unit: "permille", status: .gameDefault, note: "of the original trip"),
        TimetableAnomalyContractConstant(name: "maxPenaltyPerIncident", value: C.maxPenaltyPerIncident, unit: "points", status: .gameDefault, note: "reputation cap per late run"),
        TimetableAnomalyContractConstant(name: "permilleDenominator", value: C.permilleDenominator, unit: "permille", status: .exactMath, note: "one whole"),
        TimetableAnomalyContractConstant(name: "maximumInputValue", value: C.maximumInputValue, unit: "any", status: .exactMath, note: "overflow guard, not an operating threshold"),
    ]

    static let formulas: [TimetableAnomalyContractFormula] = [
        TimetableAnomalyContractFormula(id: "headwayPermille", expression: "measuredHeadwaySec * 1000 / scheduledHeadwaySec (floor)", status: .exactMath),
        TimetableAnomalyContractFormula(id: "bunching", expression: "scheduledHeadwaySec >= 180 && measuredHeadwaySec * 1000 < 400 * scheduledHeadwaySec", status: .exactMath),
        TimetableAnomalyContractFormula(id: "turnaroundShortfall", expression: "arrivalSec + minimumTurnaroundSec - nextDepartureSec > 0", status: .exactMath),
        TimetableAnomalyContractFormula(id: "missedTransfer", expression: "feederArrivalSec + minimumWalkSec - (connectingDepartureSec + maximumWaitGraceSec) > 0", status: .exactMath),
        TimetableAnomalyContractFormula(id: "stallLead", expression: "max(0, deadlockRedLineSec - stallSec)", status: .exactMath),
        TimetableAnomalyContractFormula(id: "extraFarePenaltyMin", expression: "extraFareMinor * 30 / originalFareMinor (floor)", status: .exactMath),
        TimetableAnomalyContractFormula(id: "generalizedMinutes", expression: "inVehicleMin + waitMin * 2 + transferCount * 6 + extraFarePenaltyMin", status: .exactMath),
        TimetableAnomalyContractFormula(id: "durationUnviable", expression: "(inVehicleMin + waitMin) * 1000 > originalTripMin * 2500", status: .exactMath),
        TimetableAnomalyContractFormula(id: "ranking", expression: "generalizedMinutes asc, transferCount asc, routeID asc", status: .exactMath),
        TimetableAnomalyContractFormula(id: "refundAmount", expression: "base * refundPermille / 1000 (floor to the smallest unit)", status: .exactMath),
        TimetableAnomalyContractFormula(id: "reputation", expression: "min(25, delayMin / minutesPerPoint + tier bonus)", status: .exactMath),
    ]

    static let refundTiers: [TimetableRefundTier] = [
        TimetableRefundTier(category: .taiwanIntercity, lowerMin: 30, upperMinExclusive: 60, refundPermille: 500, base: .wholeFare, issuesCertificate: false, reputationBonusPoints: 3, status: .gameDefault, source: "game default after THSR and TRA reserved-train refund practice"),
        TimetableRefundTier(category: .taiwanIntercity, lowerMin: 60, upperMinExclusive: nil, refundPermille: 1_000, base: .wholeFare, issuesCertificate: false, reputationBonusPoints: 6, status: .gameDefault, source: "game default after THSR and TRA reserved-train refund practice"),
        TimetableRefundTier(category: .japanExpress, lowerMin: 120, upperMinExclusive: nil, refundPermille: 1_000, base: .expressSurcharge, issuesCertificate: false, reputationBonusPoints: 8, status: .gameDefault, source: "game default after the JR express surcharge refund at two hours late"),
        TimetableRefundTier(category: .urbanMetro, lowerMin: 20, upperMinExclusive: nil, refundPermille: 0, base: .none, issuesCertificate: true, reputationBonusPoints: 5, status: .gameDefault, source: "game default after urban delay certificates"),
        TimetableRefundTier(category: .finlandRail, lowerMin: 60, upperMinExclusive: 120, refundPermille: 250, base: .wholeFare, issuesCertificate: false, reputationBonusPoints: 2, status: .gameDefault, source: "EU Regulation 2021/782 Art. 19 principle, 25 percent"),
        TimetableRefundTier(category: .finlandRail, lowerMin: 120, upperMinExclusive: nil, refundPermille: 500, base: .wholeFare, issuesCertificate: false, reputationBonusPoints: 4, status: .gameDefault, source: "EU Regulation 2021/782 Art. 19 principle, 50 percent"),
    ]

    static let reputationRules: [TimetableReputationRule] = [
        TimetableReputationRule(category: .taiwanIntercity, minutesPerPoint: 5, status: .gameDefault, source: "game default"),
        TimetableReputationRule(category: .japanExpress, minutesPerPoint: 10, status: .gameDefault, source: "game default"),
        TimetableReputationRule(category: .urbanMetro, minutesPerPoint: 2, status: .gameDefault, source: "game default"),
        TimetableReputationRule(category: .finlandRail, minutesPerPoint: 10, status: .gameDefault, source: "game default"),
    ]

    static let scenarios: [TimetableAnomalyScenario] = [
        TimetableAnomalyScenario(id: "S01", region: .japan, title: "Tokyo JR Yamanote outer loop bunching, 399 vs 400 permille", caseIDs: ["C01", "C02"]),
        TimetableAnomalyScenario(id: "S02", region: .taiwan, title: "TRA Taitung Line single-track stall, early warning at 360 s", caseIDs: ["C03"]),
        TimetableAnomalyScenario(id: "S03", region: .japan, title: "Kansai JR Kobe Line suspended, Hankyu and Hanshin detours", caseIDs: ["C04"]),
        TimetableAnomalyScenario(id: "S04", region: .taiwan, title: "Taiwan High Speed Rail delay refund at 30 and 60 min", caseIDs: ["C05", "C06"]),
        TimetableAnomalyScenario(id: "S05", region: .japan, title: "Shinkansen express surcharge refund at 119 vs 120 min", caseIDs: ["C07", "C08"]),
        TimetableAnomalyScenario(id: "S06", region: .hongKong, title: "Hong Kong MTR 20 min delay certificate, no refund", caseIDs: ["C09"]),
        TimetableAnomalyScenario(id: "S07", region: .finland, title: "Helsinki VR long-distance refund at 60 and 120 min", caseIDs: ["C10", "C11"]),
        TimetableAnomalyScenario(id: "S08", region: .japan, title: "Tokyo JR Chuo Line suspended, 3 vs 4 transfers and 2500 permille", caseIDs: ["C12"]),
        TimetableAnomalyScenario(id: "S09", region: .taiwan, title: "TRA South-Link Line cut, no viable detour, hold", caseIDs: ["C13"]),
        TimetableAnomalyScenario(id: "S10", region: .taiwan, title: "Taipei Metro Xiangshan terminal turnaround shortfall", caseIDs: ["C14"]),
        TimetableAnomalyScenario(id: "S11", region: .hongKong, title: "Hong Kong MTR Tsing Yi missed Airport Express transfer", caseIDs: ["C15"]),
        TimetableAnomalyScenario(id: "S12", region: .finland, title: "Helsinki commuter ring stall, bunching and missed transfer", caseIDs: ["C16"]),
    ]

    static let cases: [TimetableAnomalyVerificationCase] = [
        TimetableAnomalyVerificationCase(
            id: "C01", scenarioID: "S01",
            input: .anomaly([
                .bunching("jr-yamanote-outer-0812", scheduledHeadwaySec: 238, measuredHeadwaySec: 95),
            ]),
            expected: "C01 anomaly severity=advisory count=1 maxImpact=143s [headwayBunching jr-yamanote-outer-0812 headway=399‰ impact=143s]"
        ),
        TimetableAnomalyVerificationCase(
            id: "C02", scenarioID: "S01",
            input: .anomaly([
                .bunching("jr-yamanote-outer-0816", scheduledHeadwaySec: 240, measuredHeadwaySec: 96),
            ]),
            expected: "C02 anomaly severity=normal count=0 maxImpact=0s []"
        ),
        TimetableAnomalyVerificationCase(
            id: "C03", scenarioID: "S02",
            input: .anomaly([
                .stall("tra-taitung-guanshan-chishang-0631", stallSec: 360, isInStation: false),
            ]),
            expected: "C03 anomaly severity=warning count=1 maxImpact=360s [prolongedSectionStall tra-taitung-guanshan-chishang-0631 impact=360s lead=240s]"
        ),
        TimetableAnomalyVerificationCase(
            id: "C04", scenarioID: "S03",
            input: .reroute(TimetableRerouteRequest(
                originalTripMin: 21, originalFareMinor: 420, delaySec: 3_600, isInterrupted: true,
                candidates: [
                    TimetableDetourCandidate(routeID: "jr-kobe-wait-original", kind: .waitOriginal, inVehicleMin: 21, waitMin: 60, transferCount: 0, extraFareMinor: 0),
                    TimetableDetourCandidate(routeID: "hankyu-kobe-limited", kind: .metroOrPrivate, inVehicleMin: 27, waitMin: 3, transferCount: 1, extraFareMinor: 330),
                    TimetableDetourCandidate(routeID: "hanshin-main-limited", kind: .metroOrPrivate, inVehicleMin: 31, waitMin: 4, transferCount: 1, extraFareMinor: 330),
                    TimetableDetourCandidate(routeID: "kobe-shuttle-bus", kind: .shuttleBus, inVehicleMin: 55, waitMin: 15, transferCount: 1, extraFareMinor: 0),
                ]
            )),
            expected: "C04 reroute delay=3600s interrupted=yes decision=recommend route=hankyu-kobe-limited gen=62min transfers=1 ranked=[hankyu-kobe-limited:62, hanshin-main-limited:68] unviable=[jr-kobe-wait-original:duration, kobe-shuttle-bus:duration]"
        ),
        TimetableAnomalyVerificationCase(
            id: "C05", scenarioID: "S04",
            input: .refund(TimetableDelayIncident(region: .taiwan, category: .taiwanIntercity, delayMin: 30, wholeFareMinor: 1_495, expressSurchargeMinor: 0)),
            expected: "C05 refund region=taiwan category=taiwanIntercity delay=30min tier=500‰ base=wholeFare amount=747 TWD certificate=no reputation=-9"
        ),
        TimetableAnomalyVerificationCase(
            id: "C06", scenarioID: "S04",
            input: .refund(TimetableDelayIncident(region: .taiwan, category: .taiwanIntercity, delayMin: 60, wholeFareMinor: 1_495, expressSurchargeMinor: 0)),
            expected: "C06 refund region=taiwan category=taiwanIntercity delay=60min tier=1000‰ base=wholeFare amount=1495 TWD certificate=no reputation=-18"
        ),
        TimetableAnomalyVerificationCase(
            id: "C07", scenarioID: "S05",
            input: .refund(TimetableDelayIncident(region: .japan, category: .japanExpress, delayMin: 119, wholeFareMinor: 14_720, expressSurchargeMinor: 5_810)),
            expected: "C07 refund region=japan category=japanExpress delay=119min tier=0‰ base=none amount=0 JPY certificate=no reputation=-11"
        ),
        TimetableAnomalyVerificationCase(
            id: "C08", scenarioID: "S05",
            input: .refund(TimetableDelayIncident(region: .japan, category: .japanExpress, delayMin: 120, wholeFareMinor: 14_720, expressSurchargeMinor: 5_810)),
            expected: "C08 refund region=japan category=japanExpress delay=120min tier=1000‰ base=expressSurcharge amount=5810 JPY certificate=no reputation=-20"
        ),
        TimetableAnomalyVerificationCase(
            id: "C09", scenarioID: "S06",
            input: .refund(TimetableDelayIncident(region: .hongKong, category: .urbanMetro, delayMin: 20, wholeFareMinor: 1_260, expressSurchargeMinor: 0)),
            expected: "C09 refund region=hongKong category=urbanMetro delay=20min tier=0‰ base=none amount=0 HKD-cent certificate=yes reputation=-15"
        ),
        TimetableAnomalyVerificationCase(
            id: "C10", scenarioID: "S07",
            input: .refund(TimetableDelayIncident(region: .finland, category: .finlandRail, delayMin: 60, wholeFareMinor: 8_390, expressSurchargeMinor: 0)),
            expected: "C10 refund region=finland category=finlandRail delay=60min tier=250‰ base=wholeFare amount=2097 EUR-cent certificate=no reputation=-8"
        ),
        TimetableAnomalyVerificationCase(
            id: "C11", scenarioID: "S07",
            input: .refund(TimetableDelayIncident(region: .finland, category: .finlandRail, delayMin: 120, wholeFareMinor: 8_390, expressSurchargeMinor: 0)),
            expected: "C11 refund region=finland category=finlandRail delay=120min tier=500‰ base=wholeFare amount=4195 EUR-cent certificate=no reputation=-16"
        ),
        TimetableAnomalyVerificationCase(
            id: "C12", scenarioID: "S08",
            input: .reroute(TimetableRerouteRequest(
                originalTripMin: 28, originalFareMinor: 480, delaySec: 1_800, isInterrupted: true,
                candidates: [
                    TimetableDetourCandidate(routeID: "jr-chuo-wait-original", kind: .waitOriginal, inVehicleMin: 28, waitMin: 45, transferCount: 0, extraFareMinor: 0),
                    TimetableDetourCandidate(routeID: "keio-nambu-bubaigawara", kind: .metroOrPrivate, inVehicleMin: 58, waitMin: 12, transferCount: 1, extraFareMinor: 200),
                    TimetableDetourCandidate(routeID: "seibu-haijima-over-limit", kind: .metroOrPrivate, inVehicleMin: 60, waitMin: 11, transferCount: 1, extraFareMinor: 0),
                    TimetableDetourCandidate(routeID: "metro-seibu-monorail-three-transfers", kind: .metroOrPrivate, inVehicleMin: 48, waitMin: 8, transferCount: 3, extraFareMinor: 520),
                    TimetableDetourCandidate(routeID: "bus-hop-four-transfers", kind: .shuttleBus, inVehicleMin: 40, waitMin: 5, transferCount: 4, extraFareMinor: 300),
                ]
            )),
            expected: "C12 reroute delay=1800s interrupted=yes decision=recommend route=keio-nambu-bubaigawara gen=100min transfers=1 ranked=[keio-nambu-bubaigawara:100, metro-seibu-monorail-three-transfers:114] unviable=[jr-chuo-wait-original:duration, seibu-haijima-over-limit:duration, bus-hop-four-transfers:transfers]"
        ),
        TimetableAnomalyVerificationCase(
            id: "C13", scenarioID: "S09",
            input: .reroute(TimetableRerouteRequest(
                originalTripMin: 95, originalFareMinor: 364, delaySec: 7_200, isInterrupted: true,
                candidates: [
                    TimetableDetourCandidate(routeID: "south-link-highway-bus", kind: .shuttleBus, inVehicleMin: 150, waitMin: 90, transferCount: 2, extraFareMinor: 0),
                    TimetableDetourCandidate(routeID: "north-link-detour-via-taipei", kind: .parallelRail, inVehicleMin: 420, waitMin: 30, transferCount: 2, extraFareMinor: 1_000),
                    TimetableDetourCandidate(routeID: "south-link-wait-original", kind: .waitOriginal, inVehicleMin: 95, waitMin: 180, transferCount: 0, extraFareMinor: 0),
                ]
            )),
            expected: "C13 reroute delay=7200s interrupted=yes decision=holdAndWaitOriginal ranked=[] unviable=[south-link-highway-bus:duration, north-link-detour-via-taipei:duration, south-link-wait-original:duration]"
        ),
        TimetableAnomalyVerificationCase(
            id: "C14", scenarioID: "S10",
            input: .anomaly([
                .turnaround("trtc-r-xiangshan-0812", arrivalSec: 29_550, minimumTurnaroundSec: 150, nextDepartureSec: 29_640),
            ]),
            expected: "C14 anomaly severity=advisory count=1 maxImpact=60s [terminalTurnaroundShortfall trtc-r-xiangshan-0812 impact=60s]"
        ),
        TimetableAnomalyVerificationCase(
            id: "C15", scenarioID: "S11",
            input: .anomaly([
                .transfer("mtr-tsing-yi-tcl-ael-0820", feederArrivalSec: 30_300, minimumWalkSec: 60, connectingDepartureSec: 30_030, maximumWaitGraceSec: 20),
            ]),
            expected: "C15 anomaly severity=warning count=1 maxImpact=310s [missedTransferCascade mtr-tsing-yi-tcl-ael-0820 impact=310s]"
        ),
        TimetableAnomalyVerificationCase(
            id: "C16", scenarioID: "S12",
            input: .anomaly([
                .stall("vr-commuter-p-0745", stallSec: 600, isInStation: false),
                .bunching("vr-commuter-p-0752", scheduledHeadwaySec: 600, measuredHeadwaySec: 180),
                .transfer("vr-pasila-p-to-ic-0738", feederArrivalSec: 27_400, minimumWalkSec: 240, connectingDepartureSec: 27_300, maximumWaitGraceSec: 60),
                .stall("vr-commuter-i-0748-platform", stallSec: 900, isInStation: true),
            ]),
            expected: "C16 anomaly severity=critical count=3 maxImpact=600s [prolongedSectionStall vr-commuter-p-0745 impact=600s lead=0s; headwayBunching vr-commuter-p-0752 headway=300‰ impact=420s; missedTransferCascade vr-pasila-p-to-ic-0738 impact=280s]"
        ),
    ]
}
