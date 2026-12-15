// Decision 1559 (DEGRADED-SIGNAL-SINGLE-TRACK-SHUTTLE-SPEC): a value
// contract for running trains when the signalling or the track fails, in
// four regions (Taiwan, Hong Kong, Japan, Finland):
//
// 1. four degraded working modes, escalating from normal running through
//    restrictive sight running and a substitute block (a dispatcher's
//    written order or token in place of the signals) to a full closure
//    with a rail-replacement bus bridge;
// 2. temporary single-track working on one track of a double-track line,
//    between two stations with crossovers, where one token alone admits
//    trains, all in one direction, at most `maxConvoyCount` in a convoy
//    before the token is handed back and the direction reverses;
// 3. what the dispatcher does with the trains: hold them at a restricted
//    speed, turn some back short of the fault at a crossover (keeping the
//    priority services through), or suspend the section and size a bus
//    bridge;
// 4. twelve scenarios and sixteen pinned audit cases.
//
// Data and checks only: nothing here reads or changes `GameWorld`, a save,
// a golden scenario, a replay or a map pack. Whole numbers only: seconds
// (`Sec`), minutes (`Min`), metres (`M`), km/h (`Kmh`), trains per hour
// (`Tph`), passengers per hour (`Pph`) and permille. The engine is
// `DegradedSignalSingleTrackEngine`; the audit that recomputes every case
// in Python is `tools/real-timetables/degraded_signal_single_track_audit.py`.

import Foundation

// MARK: - Constants

/// Every threshold of the contract. `DegradedSignalSingleTrackSpec.constants`
/// lists each one again with its unit and whether it is exact mathematics
/// or a game default still to be checked against each operator's rules.
enum DegradedSignalSingleTrackConstants {
    /// This many failed track circuits in the section call for a substitute block.
    static let substituteBlockTrackCircuitThreshold = 3
    /// A fault expected to last this long calls for a substitute block.
    static let substituteBlockFaultMin = 20
    /// With at least this much sight distance a substitute block runs at the higher speed.
    static let substituteBlockClearSightM = 400
    /// Substitute block speed with clear sight.
    static let substituteBlockClearSightKmh = 60
    /// Substitute block speed with short sight.
    static let substituteBlockShortSightKmh = 45
    /// Restrictive sight running: stop, call the dispatcher, then proceed.
    static let restrictiveSightMarginSec = 60
    /// Substitute block: the written order or token is checked before departure.
    static let substituteBlockMarginSec = 120
    /// At most this many trains follow one another under one token.
    static let maxConvoyCount = 3
    /// At least this much capacity left: run every train at a restricted speed.
    static let speedRestrictionOnlyPermille = 700
    /// A repair expected within this long: run every train at a restricted speed.
    static let shortRepairMin = 30
    /// One whole in permille.
    static let permilleDenominator = 1_000
    /// Seconds in an hour.
    static let secondsPerHour = 3_600
    /// Minutes in an hour.
    static let minutesPerHour = 60
    /// Metres in a kilometre.
    static let metresPerKilometre = 1_000
    /// Every numeric input lies in `0 ... maximumInputValue`, so no product
    /// in the engine can overflow a 64-bit `Int`.
    static let maximumInputValue = 1_000_000_000
}

/// Whether a value is exact mathematics or a game default.
enum DegradedSignalValueStatus: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Follows from the definition (a unit, a formula's own arithmetic).
    case exactMath
    /// Chosen for the game; not yet checked against the operators' rules
    /// (`--pending` in the audit lists every one).
    case gameDefault
}

/// One row of the constants table.
struct DegradedSignalContractConstant: Sendable, Equatable, Hashable, Codable {
    let name: String
    let value: Int
    let unit: String
    let status: DegradedSignalValueStatus
    let note: String
}

// MARK: - Regions, lines and modes

/// The four regions the contract covers.
enum DegradedSignalRegion: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case taiwan
    case hongKong
    case japan
    case finland
}

/// The kind of line, where a region's sight speed differs by line.
enum DegradedSignalLineClass: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case conventional
    case metro
    case shinkansen
}

/// The four degraded working modes, in escalating order.
enum DegradedSignalMode: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Signals and track circuits work.
    case normal
    /// No aspect or a red one: authorised, the train stops and proceeds at sight.
    case restrictiveSight
    /// A dispatcher's written order or token replaces the block signals.
    case substituteBlock
    /// No track usable: the section closes and buses replace the trains.
    case fullClosureBusBridge

    /// 0 for normal up to 3 for a full closure.
    var level: Int {
        switch self {
        case .normal: 0
        case .restrictiveSight: 1
        case .substituteBlock: 2
        case .fullClosureBusBridge: 3
        }
    }
}

/// One region's restrictive sight speed on one kind of line.
struct DegradedSignalSightCap: Sendable, Equatable, Hashable, Codable {
    let region: DegradedSignalRegion
    let lineClass: DegradedSignalLineClass
    let kmh: Int
    let status: DegradedSignalValueStatus
    let note: String
}

/// How long after a full closure the first replacement bus leaves, by region.
struct DegradedSignalBusActivation: Sendable, Equatable, Hashable, Codable {
    let region: DegradedSignalRegion
    let minutes: Int
    let status: DegradedSignalValueStatus
    let note: String
}

/// Which trains are withdrawn (turned back short) first when capacity falls.
enum DegradedSignalServiceTier: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Stopping services: withdrawn first.
    case local
    /// Main-line limited expresses and airport services: kept through longest.
    case priority
}

/// One exact formula of the contract.
struct DegradedSignalFormula: Sendable, Equatable, Hashable, Codable {
    let id: String
    let expression: String
    let status: DegradedSignalValueStatus
}

/// One item still to be checked against an operator's rules.
struct DegradedSignalPendingAssumption: Sendable, Equatable, Hashable, Codable {
    let name: String
    let value: String
}

// MARK: - Inputs

/// A signalling or track fault in one section.
struct DegradedSignalFault: Sendable, Equatable, Hashable, Codable {
    let region: DegradedSignalRegion
    let lineClass: DegradedSignalLineClass
    /// The section's normal line speed.
    let lineSpeedKmh: Int
    /// Track circuits showing occupied or failed with no train.
    let failedTrackCircuits: Int
    /// How long the fault is expected to last.
    let expectedFaultMin: Int
    /// Tracks still usable in the section (0, 1 or 2).
    let usableTracks: Int
    /// A points heater has failed in frost (an alarm, not a failed track circuit).
    let frozenSwitchAlarm: Bool
    /// The dispatcher has confirmed the substitute block by hand.
    let dispatcherConfirmed: Bool
    /// What the driver can see ahead.
    let sightDistanceM: Int
    /// The section to be run under the degraded mode.
    let sectionLengthM: Int
}

/// The two directions of a temporary single-track section.
enum SingleTrackDirection: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case up
    case down

    var opposite: SingleTrackDirection { self == .up ? .down : .up }
}

/// One track of a double-track line worked in both directions between two
/// stations with crossovers.
struct SingleTrackWorkingSection: Sendable, Equatable, Hashable, Codable {
    let sectionLengthM: Int
    /// The speed through the section.
    let speedKmh: Int
    /// Confirmation before the first train of a convoy leaves.
    let marginSec: Int
    /// Trains sent up under one token (1 ... `maxConvoyCount`).
    let upBatch: Int
    /// Trains sent down under one token (1 ... `maxConvoyCount`).
    let downBatch: Int
    /// The interval at which a convoy's trains follow one another.
    let convoyFollowSec: Int
    /// Handing back the token and confirming the reversal, each time.
    let handoverSec: Int
}

/// A train inside the single-track section.
struct SingleTrackOccupant: Sendable, Equatable, Hashable, Codable {
    let trainID: String
    let direction: SingleTrackDirection
}

/// The token of one single-track section: who holds it, how many trains it
/// has admitted since it was last handed back, and who is inside.
struct SingleTrackTokenState: Sendable, Equatable, Hashable, Codable {
    let holder: SingleTrackDirection?
    let issuedInBatch: Int
    let occupants: [SingleTrackOccupant]

    /// The token at rest: nobody holds it and the section is empty.
    static let idle = SingleTrackTokenState(holder: nil, issuedInBatch: 0, occupants: [])
}

/// One thing that happens to the token.
enum SingleTrackTokenEvent: Sendable, Equatable, Hashable, Codable {
    /// A train asks to enter in a direction.
    case enter(String, SingleTrackDirection)
    /// A train reports it has left the section.
    case clear(String)
    /// The token is handed back, so the other direction may take it.
    case handBack
}

/// What the dispatcher has to decide with when a section loses capacity.
struct DisruptionResponseRequest: Sendable, Equatable, Hashable, Codable {
    let region: DegradedSignalRegion
    /// What the section can still carry, of its timetable.
    let remainingCapacityPermille: Int
    /// How long the repair is expected to take.
    let estimatedRepairMin: Int
    /// A crossover before the fault lets trains turn back there.
    let hasCrossoverBeforeFault: Bool
    /// Main-line limited expresses and airport services per hour.
    let priorityTph: Int
    /// Stopping services per hour.
    let localTph: Int
    /// Passengers per hour who need to cross the section.
    let affectedDemandPph: Int
    /// A bus's round trip across the section.
    let busCycleMin: Int
    /// Passengers one bus carries.
    let busCapacity: Int
}

// MARK: - Scenarios and audit cases

/// One case's input.
enum DegradedSignalAuditInput: Sendable, Equatable, Hashable, Codable {
    case escalation(DegradedSignalFault)
    case singleTrack(SingleTrackWorkingSection)
    case token([SingleTrackTokenEvent])
    case response(DisruptionResponseRequest)
}

/// One of the twelve unplanned-failure scenarios.
struct DegradedSignalScenario: Sendable, Equatable, Hashable, Codable {
    let id: String
    let region: DegradedSignalRegion
    let caseIDs: [String]
    let title: String
}

/// One of the sixteen pinned audit cases and the line it must print.
struct DegradedSignalAuditCase: Sendable, Equatable, Hashable, Codable {
    let id: String
    let scenarioID: String
    let input: DegradedSignalAuditInput
    let expected: String
}

// MARK: - The contract

/// Decision 1559's registry: constants, tables, formulas, scenarios and cases.
enum DegradedSignalSingleTrackSpec {
    static let decision = 1559
    static let specID = "DEGRADED-SIGNAL-SINGLE-TRACK-SHUTTLE-SPEC"

    static let constants: [DegradedSignalContractConstant] = [
        DegradedSignalContractConstant(name: "substituteBlockTrackCircuitThreshold", value: 3, unit: "count", status: .gameDefault, note: "failed track circuits that call for a substitute block"),
        DegradedSignalContractConstant(name: "substituteBlockFaultMin", value: 20, unit: "min", status: .gameDefault, note: "expected fault length that calls for a substitute block"),
        DegradedSignalContractConstant(name: "substituteBlockClearSightM", value: 400, unit: "m", status: .gameDefault, note: "sight distance for the higher substitute block speed"),
        DegradedSignalContractConstant(name: "substituteBlockClearSightKmh", value: 60, unit: "km/h", status: .gameDefault, note: "substitute block speed with clear sight"),
        DegradedSignalContractConstant(name: "substituteBlockShortSightKmh", value: 45, unit: "km/h", status: .gameDefault, note: "substitute block speed with short sight"),
        DegradedSignalContractConstant(name: "restrictiveSightMarginSec", value: 60, unit: "s", status: .gameDefault, note: "stop, call and proceed"),
        DegradedSignalContractConstant(name: "substituteBlockMarginSec", value: 120, unit: "s", status: .gameDefault, note: "order or token checked before departure"),
        DegradedSignalContractConstant(name: "maxConvoyCount", value: 3, unit: "count", status: .gameDefault, note: "trains under one token before it is handed back"),
        DegradedSignalContractConstant(name: "speedRestrictionOnlyPermille", value: 700, unit: "permille", status: .gameDefault, note: "capacity left for running every train"),
        DegradedSignalContractConstant(name: "shortRepairMin", value: 30, unit: "min", status: .gameDefault, note: "repair short enough for running every train"),
        DegradedSignalContractConstant(name: "permilleDenominator", value: 1_000, unit: "permille", status: .exactMath, note: "one whole"),
        DegradedSignalContractConstant(name: "secondsPerHour", value: 3_600, unit: "s", status: .exactMath, note: "unit"),
        DegradedSignalContractConstant(name: "minutesPerHour", value: 60, unit: "min", status: .exactMath, note: "unit"),
        DegradedSignalContractConstant(name: "metresPerKilometre", value: 1_000, unit: "m", status: .exactMath, note: "unit"),
        DegradedSignalContractConstant(name: "maximumInputValue", value: 1_000_000_000, unit: "any", status: .exactMath, note: "overflow guard, not an operating threshold"),
    ]

    static let sightCaps: [DegradedSignalSightCap] = [
        DegradedSignalSightCap(region: .taiwan, lineClass: .conventional, kmh: 25, status: .gameDefault, note: "TRA sight running after authorisation"),
        DegradedSignalSightCap(region: .hongKong, lineClass: .metro, kmh: 22, status: .gameDefault, note: "MTR restricted manual"),
        DegradedSignalSightCap(region: .japan, lineClass: .conventional, kmh: 25, status: .gameDefault, note: "conventional line sight running"),
        DegradedSignalSightCap(region: .japan, lineClass: .shinkansen, kmh: 30, status: .gameDefault, note: "shinkansen running on the controller's order"),
        DegradedSignalSightCap(region: .finland, lineClass: .conventional, kmh: 35, status: .gameDefault, note: "frozen points alarm"),
    ]

    static let busActivations: [DegradedSignalBusActivation] = [
        DegradedSignalBusActivation(region: .taiwan, minutes: 60, status: .gameDefault, note: "first replacement bus after a full closure"),
        DegradedSignalBusActivation(region: .hongKong, minutes: 30, status: .gameDefault, note: "first replacement bus after a full closure"),
        DegradedSignalBusActivation(region: .japan, minutes: 45, status: .gameDefault, note: "first replacement bus after a full closure"),
        DegradedSignalBusActivation(region: .finland, minutes: 60, status: .gameDefault, note: "first replacement bus after a full closure"),
    ]

    /// Withdrawn first to last (a game default).
    static let withdrawalOrder: [DegradedSignalServiceTier] = [.local, .priority]

    static let formulas: [DegradedSignalFormula] = [
        DegradedSignalFormula(id: "tokenUniqueness", expression: "occupants never hold both directions; occupants.count <= issuedInBatch <= maxConvoyCount; holder == nil implies no occupants", status: .exactMath),
        DegradedSignalFormula(id: "traverseSec", expression: "ceil(distanceM * 3600 / (speedKmh * 1000)) + marginSec", status: .exactMath),
        DegradedSignalFormula(id: "phaseClearSec", expression: "traverseSec + (batch - 1) * convoyFollowSec", status: .exactMath),
        DegradedSignalFormula(id: "cycleSec", expression: "upClearSec + downClearSec + 2 * handoverSec", status: .exactMath),
        DegradedSignalFormula(id: "pairsPerHour", expression: "floor(min(upBatch, downBatch) * 3600 / cycleSec)", status: .exactMath),
        DegradedSignalFormula(id: "capacityTph", expression: "floor((priorityTph + localTph) * remainingCapacityPermille / 1000)", status: .exactMath),
        DegradedSignalFormula(id: "busFleet", expression: "ceil(affectedDemandPph * busCycleMin / (60 * busCapacity))", status: .exactMath),
    ]

    /// Every game default, as `--pending` in the audit prints it.
    static var pendingAssumptions: [DegradedSignalPendingAssumption] {
        constants.filter { row in row.status == .gameDefault }.map { row in DegradedSignalPendingAssumption(name: "constant." + row.name, value: String(row.value) + " " + row.unit) }
            + sightCaps.map { row in DegradedSignalPendingAssumption(name: "sightCap." + row.region.rawValue + "." + row.lineClass.rawValue, value: String(row.kmh) + " km/h") }
            + busActivations.map { row in DegradedSignalPendingAssumption(name: "busActivation." + row.region.rawValue, value: String(row.minutes) + " min") }
            + [DegradedSignalPendingAssumption(name: "withdrawalOrder", value: withdrawalOrder.map(\.rawValue).joined(separator: ">"))]
    }

    static let standardScenarios: [DegradedSignalScenario] = [
        DegradedSignalScenario(id: "S01", region: .taiwan, caseIDs: ["C01", "C02"], title: "台鐵海線無號誌區間：指導通信式代用閉塞，未經人工確認退回目視"),
        DegradedSignalScenario(id: "S02", region: .taiwan, caseIDs: ["C03", "C04"], title: "台鐵複線一線土石滑落：暫改單線，3 列編隊續行後交還路籤換向"),
        DegradedSignalScenario(id: "S03", region: .japan, caseIDs: ["C05"], title: "在來線單線運轉：對向列車搶占路籤立即拒絕"),
        DegradedSignalScenario(id: "S04", region: .hongKong, caseIDs: ["C06", "C07"], title: "港鐵東涌綫／機場快綫：故障前橫渡線折返，保留機場快綫，區間目視 22 km/h"),
        DegradedSignalScenario(id: "S05", region: .taiwan, caseIDs: ["C08"], title: "台北捷運：故障前橫渡線區間折返減班"),
        DegradedSignalScenario(id: "S06", region: .finland, caseIDs: ["C09"], title: "芬蘭冬季道岔加熱失靈：降速 35 km/h 保護"),
        DegradedSignalScenario(id: "S07", region: .japan, caseIDs: ["C10"], title: "東海道線全線封鎖：接駁巴士車隊數估算"),
        DegradedSignalScenario(id: "S08", region: .japan, caseIDs: ["C11"], title: "關西無橫渡線區間：不能折返，改站間接駁巴士"),
        DegradedSignalScenario(id: "S09", region: .japan, caseIDs: ["C12"], title: "東海道新幹線軌道電路故障：指令調車 30 km/h"),
        DegradedSignalScenario(id: "S10", region: .finland, caseIDs: ["C13"], title: "芬蘭幹線一線封鎖：上行 2 列續行、下行 1 列的不對稱單線"),
        DegradedSignalScenario(id: "S11", region: .hongKong, caseIDs: ["C14"], title: "港鐵東鐵綫短時故障：全數限速放行"),
        DegradedSignalScenario(id: "S12", region: .taiwan, caseIDs: ["C15", "C16"], title: "台鐵宜蘭線雙線中斷：全線搶修封鎖與接駁巴士"),
    ]

    static let standardAuditCases: [DegradedSignalAuditCase] = [
        DegradedSignalAuditCase(
            id: "C01", scenarioID: "S01",
            input: .escalation(DegradedSignalFault(region: .taiwan, lineClass: .conventional, lineSpeedKmh: 110, failedTrackCircuits: 4, expectedFaultMin: 90, usableTracks: 2, frozenSwitchAlarm: false, dispatcherConfirmed: true, sightDistanceM: 450, sectionLengthM: 5_400)),
            expected: "C01 escalation region=taiwan line=conventional mode=substituteBlock cap=60km/h run=324s margin=120s traverse=444s"
        ),
        DegradedSignalAuditCase(
            id: "C02", scenarioID: "S01",
            input: .escalation(DegradedSignalFault(region: .taiwan, lineClass: .conventional, lineSpeedKmh: 110, failedTrackCircuits: 4, expectedFaultMin: 90, usableTracks: 2, frozenSwitchAlarm: false, dispatcherConfirmed: false, sightDistanceM: 450, sectionLengthM: 5_400)),
            expected: "C02 escalation region=taiwan line=conventional mode=restrictiveSight cap=25km/h run=778s margin=60s traverse=838s"
        ),
        DegradedSignalAuditCase(
            id: "C03", scenarioID: "S02",
            input: .singleTrack(SingleTrackWorkingSection(sectionLengthM: 3_200, speedKmh: 45, marginSec: 120, upBatch: 3, downBatch: 3, convoyFollowSec: 180, handoverSec: 240)),
            expected: "C03 singleTrack length=3200m speed=45km/h up=3 down=3 traverse=376s upClear=736s downClear=736s handover=240s cycle=1952s pairsPerHour=5 upPerHour=5 downPerHour=5"
        ),
        DegradedSignalAuditCase(
            id: "C04", scenarioID: "S02",
            input: .token([.enter("T1", .up), .enter("T2", .up), .enter("T3", .up), .enter("T4", .up), .enter("T5", .down), .clear("T1"), .clear("T2"), .handBack, .clear("T3"), .handBack, .enter("T5", .down)]),
            expected: "C04 token max=3 trace=[enter up T1 granted; enter up T2 granted; enter up T3 granted; enter up T4 rejected=convoyLimitReached; enter down T5 rejected=opposingTokenConflict; clear T1; clear T2; handBack rejected=sectionOccupied; clear T3; handBack; enter down T5 granted] final=holder:down issued:1 occupants:[T5]"
        ),
        DegradedSignalAuditCase(
            id: "C05", scenarioID: "S03",
            input: .token([.enter("A1", .up), .enter("B1", .down), .clear("A1"), .enter("B1", .down), .handBack, .enter("B1", .down), .clear("B9"), .enter("B1", .down)]),
            expected: "C05 token max=3 trace=[enter up A1 granted; enter down B1 rejected=opposingTokenConflict; clear A1; enter down B1 rejected=opposingTokenConflict; handBack; enter down B1 granted; clear B9 rejected=unknownTrain; enter down B1 rejected=duplicateTrain] final=holder:down issued:1 occupants:[B1]"
        ),
        DegradedSignalAuditCase(
            id: "C06", scenarioID: "S04",
            input: .response(DisruptionResponseRequest(region: .hongKong, remainingCapacityPermille: 500, estimatedRepairMin: 120, hasCrossoverBeforeFault: true, priorityTph: 4, localTph: 10, affectedDemandPph: 18_000, busCycleMin: 50, busCapacity: 120)),
            expected: "C06 response region=hongKong decision=shortTurn capacity=500‰ repair=120min capacityTph=7 kept=priority:4 local:3 withdrawn=7 buses=0 activation=-"
        ),
        DegradedSignalAuditCase(
            id: "C07", scenarioID: "S04",
            input: .escalation(DegradedSignalFault(region: .hongKong, lineClass: .metro, lineSpeedKmh: 80, failedTrackCircuits: 1, expectedFaultMin: 10, usableTracks: 2, frozenSwitchAlarm: false, dispatcherConfirmed: false, sightDistanceM: 150, sectionLengthM: 1_800)),
            expected: "C07 escalation region=hongKong line=metro mode=restrictiveSight cap=22km/h run=295s margin=60s traverse=355s"
        ),
        DegradedSignalAuditCase(
            id: "C08", scenarioID: "S05",
            input: .response(DisruptionResponseRequest(region: .taiwan, remainingCapacityPermille: 400, estimatedRepairMin: 90, hasCrossoverBeforeFault: true, priorityTph: 0, localTph: 20, affectedDemandPph: 22_000, busCycleMin: 40, busCapacity: 70)),
            expected: "C08 response region=taiwan decision=shortTurn capacity=400‰ repair=90min capacityTph=8 kept=priority:0 local:8 withdrawn=12 buses=0 activation=-"
        ),
        DegradedSignalAuditCase(
            id: "C09", scenarioID: "S06",
            input: .escalation(DegradedSignalFault(region: .finland, lineClass: .conventional, lineSpeedKmh: 160, failedTrackCircuits: 0, expectedFaultMin: 45, usableTracks: 2, frozenSwitchAlarm: true, dispatcherConfirmed: false, sightDistanceM: 300, sectionLengthM: 2_500)),
            expected: "C09 escalation region=finland line=conventional mode=restrictiveSight cap=35km/h run=258s margin=60s traverse=318s"
        ),
        DegradedSignalAuditCase(
            id: "C10", scenarioID: "S07",
            input: .response(DisruptionResponseRequest(region: .japan, remainingCapacityPermille: 0, estimatedRepairMin: 480, hasCrossoverBeforeFault: true, priorityTph: 6, localTph: 8, affectedDemandPph: 9_000, busCycleMin: 70, busCapacity: 80)),
            expected: "C10 response region=japan decision=busBridge capacity=0‰ repair=480min capacityTph=- kept=priority:0 local:0 withdrawn=14 buses=132 activation=45min"
        ),
        DegradedSignalAuditCase(
            id: "C11", scenarioID: "S08",
            input: .response(DisruptionResponseRequest(region: .japan, remainingCapacityPermille: 300, estimatedRepairMin: 240, hasCrossoverBeforeFault: false, priorityTph: 4, localTph: 8, affectedDemandPph: 4_200, busCycleMin: 55, busCapacity: 75)),
            expected: "C11 response region=japan decision=busBridge capacity=300‰ repair=240min capacityTph=- kept=priority:0 local:0 withdrawn=12 buses=52 activation=45min"
        ),
        DegradedSignalAuditCase(
            id: "C12", scenarioID: "S09",
            input: .escalation(DegradedSignalFault(region: .japan, lineClass: .shinkansen, lineSpeedKmh: 285, failedTrackCircuits: 2, expectedFaultMin: 15, usableTracks: 2, frozenSwitchAlarm: false, dispatcherConfirmed: true, sightDistanceM: 600, sectionLengthM: 3_000)),
            expected: "C12 escalation region=japan line=shinkansen mode=restrictiveSight cap=30km/h run=360s margin=60s traverse=420s"
        ),
        DegradedSignalAuditCase(
            id: "C13", scenarioID: "S10",
            input: .singleTrack(SingleTrackWorkingSection(sectionLengthM: 6_000, speedKmh: 60, marginSec: 120, upBatch: 2, downBatch: 1, convoyFollowSec: 240, handoverSec: 300)),
            expected: "C13 singleTrack length=6000m speed=60km/h up=2 down=1 traverse=480s upClear=720s downClear=480s handover=300s cycle=1800s pairsPerHour=2 upPerHour=4 downPerHour=2"
        ),
        DegradedSignalAuditCase(
            id: "C14", scenarioID: "S11",
            input: .response(DisruptionResponseRequest(region: .hongKong, remainingCapacityPermille: 600, estimatedRepairMin: 25, hasCrossoverBeforeFault: true, priorityTph: 0, localTph: 24, affectedDemandPph: 30_000, busCycleMin: 45, busCapacity: 120)),
            expected: "C14 response region=hongKong decision=speedRestrictionOnly capacity=600‰ repair=25min capacityTph=- kept=priority:0 local:24 withdrawn=0 buses=0 activation=-"
        ),
        DegradedSignalAuditCase(
            id: "C15", scenarioID: "S12",
            input: .escalation(DegradedSignalFault(region: .taiwan, lineClass: .conventional, lineSpeedKmh: 110, failedTrackCircuits: 6, expectedFaultMin: 720, usableTracks: 0, frozenSwitchAlarm: false, dispatcherConfirmed: true, sightDistanceM: 500, sectionLengthM: 7_200)),
            expected: "C15 escalation region=taiwan line=conventional mode=fullClosureBusBridge cap=0km/h run=- margin=- traverse=closed"
        ),
        DegradedSignalAuditCase(
            id: "C16", scenarioID: "S12",
            input: .response(DisruptionResponseRequest(region: .taiwan, remainingCapacityPermille: 0, estimatedRepairMin: 720, hasCrossoverBeforeFault: true, priorityTph: 3, localTph: 4, affectedDemandPph: 2_400, busCycleMin: 80, busCapacity: 45)),
            expected: "C16 response region=taiwan decision=busBridge capacity=0‰ repair=720min capacityTph=- kept=priority:0 local:0 withdrawn=7 buses=72 activation=60min"
        ),
    ]
}
