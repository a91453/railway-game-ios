// Decision 1545 (OVERTAKE-LOOP-PRIORITY-SPEC): deterministic integer contract
// for mixed-traffic overtake loop priority, cross-platform timed transfers
// (緩急接續), escape-vs-refuge kinematics (逃げるか待避するか), freight train
// length vs siding effective length guards, and anti-deadlock pocket-siding
// lockout rules.
//
// Pure value types and static tables only (`Sendable`, `Equatable`, `Hashable`,
// `Codable`), using only `Foundation` and whole-number `Int` units: metres (`m`),
// seconds (`s`), kilometres per hour (`km/h`), track counts (`tracks`), and
// permille (`permille`). No floating point, no clock, no randomness, no UI.
//
// ``OvertakeLoopPriorityEngine`` evaluates these rules deterministically;
// `Tests/GamePresentationTests/OvertakeLoopPriorityTests.swift` verifies all
// 12 scenarios, 16 audit cases, and edge invariants; and
// `tools/real-timetables/overtake_loop_priority_audit.py` independently parses
// this file and recomputes every audit case with identical integer formulas.

import Foundation

/// Provenance tag for every numeric constant or rule assumption in Decision 1545.
public enum OvertakeAssumptionProvenance: String, CaseIterable, Codable, Hashable, Sendable {
    /// Exact integer arithmetic, physical unit conversion, or strict inequality.
    case exactMath
    /// Game balancing default awaiting calibration; surfaced by audit `--pending`.
    case gameDefault
    /// Publicly documented railway operational practice (Japan / Taiwan).
    case publicRailwayFact
}

/// One documented numeric constant or modeling assumption of the overtake contract.
public struct OvertakeAssumption: Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let value: Int
    public let unit: String
    public let provenance: OvertakeAssumptionProvenance
    public let rationale: String

    public init(
        id: String,
        name: String,
        value: Int,
        unit: String,
        provenance: OvertakeAssumptionProvenance,
        rationale: String
    ) {
        self.id = id
        self.name = name
        self.value = value
        self.unit = unit
        self.provenance = provenance
        self.rationale = rationale
    }
}

/// Train service tier participating in mixed-traffic overtake planning.
public enum TrainServiceClass: String, CaseIterable, Codable, Hashable, Sendable {
    case local
    case freightLight
    case freightHeavy
    case rapid
    case express
    case limitedExpress

    public var isFreight: Bool {
        self == .freightLight || self == .freightHeavy
    }
}

/// Track layout, siding effective length, and live occupancy at a refuge station.
public struct StationRefugeProfile: Codable, Hashable, Sendable {
    public let stationID: String
    public let stationName: String
    /// Total station tracks (`mainTracks + sidingTracks`).
    public let totalTracks: Int
    /// Through main tracks (`>= 1`).
    public let mainTracks: Int
    /// Main tracks currently occupied (`0...mainTracks`).
    public let occupiedMainTracks: Int
    /// Refuge siding tracks (`>= 0`).
    public let sidingTracks: Int
    /// Refuge siding tracks currently occupied (`0...sidingTracks`).
    public let occupiedSidingTracks: Int
    /// Clear standing length of the refuge siding in metres (`m`).
    public let sidingEffectiveLengthM: Int
    /// Whether the station has a 4+ track double-island layout allowing
    /// same-direction cross-platform timed transfer.
    public let isDoubleIslandPlatform: Bool
    /// Whether the refuge siding is a pocket / single-throat loop vulnerable to
    /// deadlock when filled to capacity.
    public let isPocketSiding: Bool

    public init(
        stationID: String,
        stationName: String,
        totalTracks: Int,
        mainTracks: Int,
        occupiedMainTracks: Int,
        sidingTracks: Int,
        occupiedSidingTracks: Int,
        sidingEffectiveLengthM: Int,
        isDoubleIslandPlatform: Bool,
        isPocketSiding: Bool
    ) {
        self.stationID = stationID
        self.stationName = stationName
        self.totalTracks = totalTracks
        self.mainTracks = mainTracks
        self.occupiedMainTracks = occupiedMainTracks
        self.sidingTracks = sidingTracks
        self.occupiedSidingTracks = occupiedSidingTracks
        self.sidingEffectiveLengthM = sidingEffectiveLengthM
        self.isDoubleIslandPlatform = isDoubleIslandPlatform
        self.isPocketSiding = isPocketSiding
    }
}

/// Pure integer input snapshot for one overtake / refuge decision.
public struct OvertakeEvaluationInput: Codable, Hashable, Sendable {
    public let caseID: String
    public let corridorName: String
    public let slowTrainClass: TrainServiceClass
    public let expressTrainClass: TrainServiceClass
    /// Consist length of the slow or freight train in metres (`m`).
    public let slowTrainLengthM: Int
    /// Distance from current station to the next refuge station in metres (`m`).
    public let distanceToNextRefugeM: Int
    /// Slow train running time to the next refuge station (`s`); `0` derives
    /// it via exact integer ceiling division from `distanceToNextRefugeM` and
    /// `slowAvgSpeedKmh`.
    public let slowRunToNextRefugeSec: Int
    /// Express train running time to the next refuge station (`s`); `0` derives
    /// it via exact integer ceiling division from `distanceToNextRefugeM` and
    /// `expressAvgSpeedKmh`.
    public let expressRunToNextRefugeSec: Int
    /// Slow train average speed (`km/h`).
    public let slowAvgSpeedKmh: Int
    /// Express train average speed (`km/h`).
    public let expressAvgSpeedKmh: Int
    /// Lead time (`s`) of the slow train's scheduled departure ahead of the
    /// express train's arrival/pass at the current station. Negative means the
    /// slow train arrived late after the express.
    public let currentLeadSec: Int
    /// Minimum signalling block headway (`s`).
    public let minHeadwaySec: Int
    /// Required clearance margin (`s`) to permit escaping ahead.
    public let passAheadMarginSec: Int
    /// Turnout throw and signal release clearance (`s`) at the next refuge.
    public let switchClearanceSec: Int
    /// Slow train's baseline dwell at the current station (`s`).
    public let slowScheduledDwellSec: Int
    /// Whether the trailing express makes a commercial stop at the current station.
    public let expressStopsAtCurrentStation: Bool
    /// Express train's dwell time at the current station (`s`), `0` if passing.
    public let expressDwellAtCurrentStationSec: Int
    /// Whether the timetable requests a cross-platform timed transfer here.
    public let requestTimedTransfer: Bool
    /// Maximum continuous ruling climb grade ahead (`permille`).
    public let climbGradePermille: Int
    /// Length of the continuous ruling climb ahead (`m`).
    public let climbLengthM: Int
    /// Track and occupancy profile of the current station.
    public let currentStation: StationRefugeProfile
    /// Optional track and occupancy profile of the next refuge station.
    public let nextRefugeStation: StationRefugeProfile?

    public init(
        caseID: String,
        corridorName: String,
        slowTrainClass: TrainServiceClass,
        expressTrainClass: TrainServiceClass,
        slowTrainLengthM: Int,
        distanceToNextRefugeM: Int,
        slowRunToNextRefugeSec: Int,
        expressRunToNextRefugeSec: Int,
        slowAvgSpeedKmh: Int,
        expressAvgSpeedKmh: Int,
        currentLeadSec: Int,
        minHeadwaySec: Int,
        passAheadMarginSec: Int,
        switchClearanceSec: Int,
        slowScheduledDwellSec: Int,
        expressStopsAtCurrentStation: Bool,
        expressDwellAtCurrentStationSec: Int,
        requestTimedTransfer: Bool,
        climbGradePermille: Int,
        climbLengthM: Int,
        currentStation: StationRefugeProfile,
        nextRefugeStation: StationRefugeProfile?
    ) {
        self.caseID = caseID
        self.corridorName = corridorName
        self.slowTrainClass = slowTrainClass
        self.expressTrainClass = expressTrainClass
        self.slowTrainLengthM = slowTrainLengthM
        self.distanceToNextRefugeM = distanceToNextRefugeM
        self.slowRunToNextRefugeSec = slowRunToNextRefugeSec
        self.expressRunToNextRefugeSec = expressRunToNextRefugeSec
        self.slowAvgSpeedKmh = slowAvgSpeedKmh
        self.expressAvgSpeedKmh = expressAvgSpeedKmh
        self.currentLeadSec = currentLeadSec
        self.minHeadwaySec = minHeadwaySec
        self.passAheadMarginSec = passAheadMarginSec
        self.switchClearanceSec = switchClearanceSec
        self.slowScheduledDwellSec = slowScheduledDwellSec
        self.expressStopsAtCurrentStation = expressStopsAtCurrentStation
        self.expressDwellAtCurrentStationSec = expressDwellAtCurrentStationSec
        self.requestTimedTransfer = requestTimedTransfer
        self.climbGradePermille = climbGradePermille
        self.climbLengthM = climbLengthM
        self.currentStation = currentStation
        self.nextRefugeStation = nextRefugeStation
    }
}

/// High-level deterministic verdict code.
public enum OvertakeStatusCode: String, CaseIterable, Codable, Hashable, Sendable {
    case okEscapeAhead
    case okTimedTransferRefuge
    case okPassThroughRefuge
    case okSkipShortSidingToNext
    case okUpstreamHoldDeadlockGuard
    case degradedTransferBrokenToPassRefuge
    case rejectedNoEmergencyMainTrack
    case rejectedAllSidingsExceededLength
    case rejectedInvalidInput
}

/// Dispatch action selected for the slow or freight train.
public enum OvertakeAction: String, CaseIterable, Codable, Hashable, Sendable {
    case escapeToNextRefuge
    case timedTransferRefuge
    case passThroughRefuge
    case skipToNextLongSiding
    case holdAtUpstreamStation
    case rejectInput
}

/// Diagnostic and rule-trigger flags emitted in fixed deterministic order.
public enum OvertakeDecisionFlag: String, CaseIterable, Codable, Hashable, Sendable {
    case invalidTrainLength
    case invalidDistance
    case invalidSpeedOrRunTime
    case invalidTimingParameter
    case invalidGradeParameter
    case invalidStationTopology
    case heavyFreightClimbPriorityApplied
    case emergencyMainTrackViolated
    case crossPlatformTransferGuaranteed
    case timedTransferBroken
    case noSidingAvailable
    case sidingLengthExceeded
    case sidingFullLockout
    case pocketSidingBlocked
    case skipShortSidingToFarStation
    case expressCautionedBehindFreight
    case excessiveHoldWarning
}

/// Pure deterministic result of ``OvertakeLoopPriorityEngine/evaluate(_:)``.
public struct OvertakeDecisionResult: Codable, Hashable, Sendable {
    public let statusCode: OvertakeStatusCode
    public let selectedAction: OvertakeAction
    /// Extra holding seconds added to the slow train beyond its baseline dwell (`s`).
    public let slowExtraHoldSec: Int
    /// Signed clearance margin (`s`) of the trailing express at the next refuge
    /// approach block if the slow train were to depart ahead.
    public let expressClearMarginSec: Int
    public let flags: [OvertakeDecisionFlag]

    public init(
        statusCode: OvertakeStatusCode,
        selectedAction: OvertakeAction,
        slowExtraHoldSec: Int,
        expressClearMarginSec: Int,
        flags: [OvertakeDecisionFlag]
    ) {
        self.statusCode = statusCode
        self.selectedAction = selectedAction
        self.slowExtraHoldSec = slowExtraHoldSec
        self.expressClearMarginSec = expressClearMarginSec
        self.flags = flags
    }
}

/// One of the 12 real-world Japan / Taiwan operational overtake scenarios.
public struct OvertakeScenarioDescriptor: Codable, Hashable, Sendable {
    public let id: String
    public let region: String
    public let corridor: String
    public let title: String
    public let caseIDs: [String]
    public let ruleFocus: String

    public init(
        id: String,
        region: String,
        corridor: String,
        title: String,
        caseIDs: [String],
        ruleFocus: String
    ) {
        self.id = id
        self.region = region
        self.corridor = corridor
        self.title = title
        self.caseIDs = caseIDs
        self.ruleFocus = ruleFocus
    }
}

/// One of the 16 canonical audit cases with exact expected canonical summary.
public struct OvertakeAuditCase: Codable, Hashable, Sendable {
    public let id: String
    public let scenarioID: String
    public let description: String
    public let input: OvertakeEvaluationInput
    public let expectedSummary: String

    public init(
        id: String,
        scenarioID: String,
        description: String,
        input: OvertakeEvaluationInput,
        expectedSummary: String
    ) {
        self.id = id
        self.scenarioID = scenarioID
        self.description = description
        self.input = input
        self.expectedSummary = expectedSummary
    }
}

/// Static registry of Decision 1545 constants, assumptions, scenarios, and cases.
public enum OvertakeLoopPrioritySpec {
    public static let decisionNumber: Int = 1545
    public static let formulaVersion: String = "overtake-loop-priority-v1"

    // MARK: - Exact Math Constants

    public static let metersPerKilometer: Int = 1_000
    public static let secondsPerHour: Int = 3_600
    public static let permilleDenominator: Int = 1_000
    public static let doubleIslandMinTracks: Int = 4
    public static let sidingLengthOverflowToleranceM: Int = 0

    // MARK: - Game Default Constants (surfaced by `--pending`)

    public static let defaultPassAheadMarginSec: Int = 45
    public static let refugeSwitchClearanceSec: Int = 30
    public static let timedTransferWindowSec: Int = 90
    public static let refugeReentryHeadwaySec: Int = 60
    public static let heavyFreightMinClimbGradePermille: Int = 15
    public static let heavyFreightMinClimbLengthM: Int = 3_000
    public static let heavyFreightClimbPriorityBonusSec: Int = 40
    public static let minEmergencyMainTracks: Int = 1
    public static let pocketSidingLockoutThresholdPermille: Int = 1_000
    public static let maxUpstreamHoldSec: Int = 600

    // MARK: - Provenance & Pending Assumptions

    public static let pendingAssumptions: [OvertakeAssumption] = [
        OvertakeAssumption(
            id: "math.metersPerKilometer",
            name: "metersPerKilometer",
            value: 1_000,
            unit: "m",
            provenance: .exactMath,
            rationale: "SI unit conversion for integer speed-to-runtime ceiling division."
        ),
        OvertakeAssumption(
            id: "math.secondsPerHour",
            name: "secondsPerHour",
            value: 3_600,
            unit: "s",
            provenance: .exactMath,
            rationale: "SI unit conversion: runSec = ceil(distanceM * 3600 / (speedKmh * 1000))."
        ),
        OvertakeAssumption(
            id: "math.permilleDenominator",
            name: "permilleDenominator",
            value: 1_000,
            unit: "permille",
            provenance: .exactMath,
            rationale: "Exact denominator for ruling grade and siding occupancy ratios in permille."
        ),
        OvertakeAssumption(
            id: "math.doubleIslandMinTracks",
            name: "doubleIslandMinTracks",
            value: 4,
            unit: "tracks",
            provenance: .exactMath,
            rationale: "Minimum 2 main + 2 siding tracks required for bidirectional double-island cross-platform transfer."
        ),
        OvertakeAssumption(
            id: "math.sidingLengthGuard",
            name: "sidingLengthOverflowToleranceM",
            value: 0,
            unit: "m",
            provenance: .exactMath,
            rationale: "Strict clearance inequality slowTrainLengthM <= sidingEffectiveLengthM so consist tail never fouls mainline points."
        ),
        OvertakeAssumption(
            id: "default.passAheadMarginSec",
            name: "defaultPassAheadMarginSec",
            value: 45,
            unit: "s",
            provenance: .gameDefault,
            rationale: "Minimum express clearance margin at next refuge approach block to permit slow train escape."
        ),
        OvertakeAssumption(
            id: "default.refugeSwitchClearanceSec",
            name: "refugeSwitchClearanceSec",
            value: 30,
            unit: "s",
            provenance: .gameDefault,
            rationale: "Turnout throw and signal aspect release time after slow train clears mainline into siding."
        ),
        OvertakeAssumption(
            id: "default.timedTransferWindowSec",
            name: "timedTransferWindowSec",
            value: 90,
            unit: "s",
            provenance: .gameDefault,
            rationale: "Minimum cross-platform timed transfer dwell buffer after express arrival before slow train departs."
        ),
        OvertakeAssumption(
            id: "default.refugeReentryHeadwaySec",
            name: "refugeReentryHeadwaySec",
            value: 60,
            unit: "s",
            provenance: .gameDefault,
            rationale: "Minimum block clearance delay after express passes/departs before refuged slow train re-enters mainline."
        ),
        OvertakeAssumption(
            id: "default.heavyFreightMinClimbGradePermille",
            name: "heavyFreightMinClimbGradePermille",
            value: 15,
            unit: "permille",
            provenance: .gameDefault,
            rationale: "Minimum continuous ruling gradient to grant heavy freight climb-momentum priority bonus."
        ),
        OvertakeAssumption(
            id: "default.heavyFreightMinClimbLengthM",
            name: "heavyFreightMinClimbLengthM",
            value: 3_000,
            unit: "m",
            provenance: .gameDefault,
            rationale: "Minimum continuous climb length to grant heavy freight climb-momentum priority bonus."
        ),
        OvertakeAssumption(
            id: "default.heavyFreightClimbPriorityBonusSec",
            name: "heavyFreightClimbPriorityBonusSec",
            value: 40,
            unit: "s",
            provenance: .gameDefault,
            rationale: "Escape threshold reduction for heavy freight ahead of a steep continuous climb while keeping margin >= 0."
        ),
        OvertakeAssumption(
            id: "default.minEmergencyMainTracks",
            name: "minEmergencyMainTracks",
            value: 1,
            unit: "tracks",
            provenance: .gameDefault,
            rationale: "At least one unobstructed emergency main track must remain free at the refuge station."
        ),
        OvertakeAssumption(
            id: "default.pocketSidingLockoutThresholdPermille",
            name: "pocketSidingLockoutThresholdPermille",
            value: 1_000,
            unit: "permille",
            provenance: .gameDefault,
            rationale: "Siding occupancy threshold (1000 permille = full) rejecting further slow trains into pocket loops to prevent deadlock."
        ),
        OvertakeAssumption(
            id: "default.maxUpstreamHoldSec",
            name: "maxUpstreamHoldSec",
            value: 600,
            unit: "s",
            provenance: .gameDefault,
            rationale: "Maximum nominal hold before emitting excessiveHoldWarning for dispatcher escalation."
        ),
    ]

    // MARK: - 12 Standard Scenarios (Japan & Taiwan)

    public static let standardScenarios: [OvertakeScenarioDescriptor] = [
        OvertakeScenarioDescriptor(
            id: "S01",
            region: "JP-Kansai",
            corridor: "JR東海道本線（京都線・高槻）",
            title: "新快速與普通車雙島 4 股緩急對面轉乘（達標與晚到破局）",
            caseIDs: ["C01", "C02"],
            ruleFocus: "Cross-platform timed transfer synchronization and late-arrival degradation"
        ),
        OvertakeScenarioDescriptor(
            id: "S02",
            region: "JP-Kansai",
            corridor: "JR東海道本線（神戶線・蘆屋）",
            title: "普通車領先餘裕充足，先跑至下一待避站不拖慢新快速",
            caseIDs: ["C03"],
            ruleFocus: "Escape-vs-refuge kinematics with positive pass-ahead margin"
        ),
        OvertakeScenarioDescriptor(
            id: "S03",
            region: "JP-Chubu",
            corridor: "近鐵名古屋線（蟹江）",
            title: "急行超越普通車之先跑門檻邊界（30 s 強制待避 vs 45 s 先跑）",
            caseIDs: ["C04", "C05"],
            ruleFocus: "Exact passAheadMarginSec boundary discrimination"
        ),
        OvertakeScenarioDescriptor(
            id: "S04",
            region: "TW-North",
            corridor: "台鐵北部三線（汐止—七堵）",
            title: "EMU3000 新自強通過超越 EMU900 區間車副線純待避",
            caseIDs: ["C06"],
            ruleFocus: "High-speed nonstop limited express overtaking 200 m commuter consist"
        ),
        OvertakeScenarioDescriptor(
            id: "S05",
            region: "TW-West",
            corridor: "台鐵西部幹線（樹林雙島站）",
            title: "EMU900 與停站自強號同島緩急接續，保底 90 s 轉乘窗生效",
            caseIDs: ["C07"],
            ruleFocus: "timedTransferWindowSec binding over short express dwell"
        ),
        OvertakeScenarioDescriptor(
            id: "S06",
            region: "TW-East",
            corridor: "台鐵北迴線（崇德—和平）",
            title: "380 m 長編貨物列車因 260 m 短側線超限跳站改至 460 m 大站待避",
            caseIDs: ["C08"],
            ruleFocus: "Train length vs siding effective length guard with skip-to-far-station fallback"
        ),
        OvertakeScenarioDescriptor(
            id: "S07",
            region: "TW-East",
            corridor: "台鐵北迴線（花蓮北段）",
            title: "420 m 超長貨列遭遇雙站側線有效長皆不足，拒絕進副線前站扣車",
            caseIDs: ["C09"],
            ruleFocus: "No eligible siding length anywhere ahead -> upstream hold rejection"
        ),
        OvertakeScenarioDescriptor(
            id: "S08",
            region: "TW-Central",
            corridor: "台鐵山線／北迴連續長坡",
            title: "18‰・4,200 m 連續爬坡段重貨列獲 +40 s 加成先跑 vs 普通車強制待避",
            caseIDs: ["C10", "C11"],
            ruleFocus: "Heavy freight continuous climb priority bonus while preserving margin >= 0"
        ),
        OvertakeScenarioDescriptor(
            id: "S09",
            region: "JP-Kansai",
            corridor: "阪急京都線（袋狀待避站）",
            title: "2 股袋狀待避線 1000‰ 滿線拒絕再收慢車，前站扣車防死鎖",
            caseIDs: ["C12"],
            ruleFocus: "Pocket-siding full lockout deadlock prevention"
        ),
        OvertakeScenarioDescriptor(
            id: "S10",
            region: "TW-West",
            corridor: "台鐵西部幹線（3 股中型站）",
            title: "非雙島 3 股車站誤設緩急對面轉乘，降級為純待避並告警轉乘破局",
            caseIDs: ["C13"],
            ruleFocus: "Two-island >= 4 tracks requirement for timed transfer"
        ),
        OvertakeScenarioDescriptor(
            id: "S11",
            region: "JP-Kanto",
            corridor: "首都圈複線樞紐（正線全佔用）",
            title: "雙正線皆遭佔用違反至少 1 股緊急逃生正線規則，拒絕進站待避",
            caseIDs: ["C14"],
            ruleFocus: "Emergency main track preservation guard"
        ),
        OvertakeScenarioDescriptor(
            id: "S12",
            region: "TW-West",
            corridor: "標準速度推算與非法輸入防護",
            title: "非整除距離均速整數上取整推算先跑，與負距離非法輸入拒絕",
            caseIDs: ["C15", "C16"],
            ruleFocus: "Exact integer ceiling speed-to-runtime derivation and strict input validation"
        ),
    ]

    // MARK: - 16 Standard Audit Cases

    public static let standardAuditCases: [OvertakeAuditCase] = [
        OvertakeAuditCase(
            id: "C01",
            scenarioID: "S01",
            description: "JR Tokaido Takatsuki: 321 local & 225 Special Rapid synchronized cross-platform timed transfer",
            input: OvertakeEvaluationInput(
                caseID: "C01",
                corridorName: "JR-Tokaido-Kyoto",
                slowTrainClass: .local,
                expressTrainClass: .express,
                slowTrainLengthM: 140,
                distanceToNextRefugeM: 7_500,
                slowRunToNextRefugeSec: 420,
                expressRunToNextRefugeSec: 270,
                slowAvgSpeedKmh: 65,
                expressAvgSpeedKmh: 100,
                currentLeadSec: 40,
                minHeadwaySec: 120,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 30,
                expressStopsAtCurrentStation: true,
                expressDwellAtCurrentStationSec: 45,
                requestTimedTransfer: true,
                climbGradePermille: 0,
                climbLengthM: 0,
                currentStation: StationRefugeProfile(
                    stationID: "JP-JRW-TAKATSUKI",
                    stationName: "高槻",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 2,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 260,
                    isDoubleIslandPlatform: true,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=okTimedTransferRefuge|action=timedTransferRefuge|hold=145|margin=-215|flags=crossPlatformTransferGuaranteed"
        ),
        OvertakeAuditCase(
            id: "C02",
            scenarioID: "S01",
            description: "JR Tokaido Takatsuki: local arrives 20 s after Special Rapid -> timed transfer broken, degraded to pass-through refuge",
            input: OvertakeEvaluationInput(
                caseID: "C02",
                corridorName: "JR-Tokaido-Kyoto",
                slowTrainClass: .local,
                expressTrainClass: .express,
                slowTrainLengthM: 140,
                distanceToNextRefugeM: 7_500,
                slowRunToNextRefugeSec: 420,
                expressRunToNextRefugeSec: 270,
                slowAvgSpeedKmh: 65,
                expressAvgSpeedKmh: 100,
                currentLeadSec: -20,
                minHeadwaySec: 120,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 30,
                expressStopsAtCurrentStation: true,
                expressDwellAtCurrentStationSec: 45,
                requestTimedTransfer: true,
                climbGradePermille: 0,
                climbLengthM: 0,
                currentStation: StationRefugeProfile(
                    stationID: "JP-JRW-TAKATSUKI",
                    stationName: "高槻",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 2,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 260,
                    isDoubleIslandPlatform: true,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=degradedTransferBrokenToPassRefuge|action=passThroughRefuge|hold=85|margin=-275|flags=timedTransferBroken"
        ),
        OvertakeAuditCase(
            id: "C03",
            scenarioID: "S02",
            description: "JR Tokaido Ashiya: local holds +60 s margin over Special Rapid -> escapes to next refuge",
            input: OvertakeEvaluationInput(
                caseID: "C03",
                corridorName: "JR-Tokaido-Kobe",
                slowTrainClass: .local,
                expressTrainClass: .express,
                slowTrainLengthM: 140,
                distanceToNextRefugeM: 6_000,
                slowRunToNextRefugeSec: 360,
                expressRunToNextRefugeSec: 240,
                slowAvgSpeedKmh: 60,
                expressAvgSpeedKmh: 90,
                currentLeadSec: 330,
                minHeadwaySec: 120,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 30,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 0,
                climbLengthM: 0,
                currentStation: StationRefugeProfile(
                    stationID: "JP-JRW-ASHIYA",
                    stationName: "蘆屋",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 2,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 260,
                    isDoubleIslandPlatform: true,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=okEscapeAhead|action=escapeToNextRefuge|hold=0|margin=60|flags=none"
        ),
        OvertakeAuditCase(
            id: "C04",
            scenarioID: "S03",
            description: "Kintetsu Nagoya Kanie: express behind local with +30 s margin (< 45 s threshold) -> mandatory refuge",
            input: OvertakeEvaluationInput(
                caseID: "C04",
                corridorName: "Kintetsu-Nagoya",
                slowTrainClass: .local,
                expressTrainClass: .express,
                slowTrainLengthM: 84,
                distanceToNextRefugeM: 8_200,
                slowRunToNextRefugeSec: 510,
                expressRunToNextRefugeSec: 330,
                slowAvgSpeedKmh: 58,
                expressAvgSpeedKmh: 90,
                currentLeadSec: 360,
                minHeadwaySec: 120,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 30,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 0,
                climbLengthM: 0,
                currentStation: StationRefugeProfile(
                    stationID: "JP-KINTETSU-KANIE",
                    stationName: "蟹江",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 2,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 180,
                    isDoubleIslandPlatform: true,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=okPassThroughRefuge|action=passThroughRefuge|hold=420|margin=30|flags=none"
        ),
        OvertakeAuditCase(
            id: "C05",
            scenarioID: "S03",
            description: "Kintetsu Nagoya Kanie: exact +45 s margin boundary -> local permitted to escape ahead",
            input: OvertakeEvaluationInput(
                caseID: "C05",
                corridorName: "Kintetsu-Nagoya",
                slowTrainClass: .local,
                expressTrainClass: .express,
                slowTrainLengthM: 84,
                distanceToNextRefugeM: 8_200,
                slowRunToNextRefugeSec: 510,
                expressRunToNextRefugeSec: 330,
                slowAvgSpeedKmh: 58,
                expressAvgSpeedKmh: 90,
                currentLeadSec: 375,
                minHeadwaySec: 120,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 30,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 0,
                climbLengthM: 0,
                currentStation: StationRefugeProfile(
                    stationID: "JP-KINTETSU-KANIE",
                    stationName: "蟹江",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 2,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 180,
                    isDoubleIslandPlatform: true,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=okEscapeAhead|action=escapeToNextRefuge|hold=0|margin=45|flags=none"
        ),
        OvertakeAuditCase(
            id: "C06",
            scenarioID: "S04",
            description: "TRA Northern 3-Track Xizhi: nonstop EMU3000 overtakes 200 m EMU900 local in siding",
            input: OvertakeEvaluationInput(
                caseID: "C06",
                corridorName: "TRA-North-ThreeTrack",
                slowTrainClass: .local,
                expressTrainClass: .limitedExpress,
                slowTrainLengthM: 200,
                distanceToNextRefugeM: 6_400,
                slowRunToNextRefugeSec: 390,
                expressRunToNextRefugeSec: 210,
                slowAvgSpeedKmh: 60,
                expressAvgSpeedKmh: 110,
                currentLeadSec: 240,
                minHeadwaySec: 150,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 40,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 4,
                climbLengthM: 1_200,
                currentStation: StationRefugeProfile(
                    stationID: "TW-TRA-XIZHI",
                    stationName: "汐止",
                    totalTracks: 3,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 1,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 260,
                    isDoubleIslandPlatform: false,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=okPassThroughRefuge|action=passThroughRefuge|hold=300|margin=-120|flags=none"
        ),
        OvertakeAuditCase(
            id: "C07",
            scenarioID: "S05",
            description: "TRA Western Trunk Shulin: EMU900 & stopping limited express timed transfer with 90 s window actively binding",
            input: OvertakeEvaluationInput(
                caseID: "C07",
                corridorName: "TRA-Western-Trunk",
                slowTrainClass: .local,
                expressTrainClass: .limitedExpress,
                slowTrainLengthM: 200,
                distanceToNextRefugeM: 9_000,
                slowRunToNextRefugeSec: 540,
                expressRunToNextRefugeSec: 330,
                slowAvgSpeedKmh: 60,
                expressAvgSpeedKmh: 98,
                currentLeadSec: 50,
                minHeadwaySec: 150,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 40,
                expressStopsAtCurrentStation: true,
                expressDwellAtCurrentStationSec: 20,
                requestTimedTransfer: true,
                climbGradePermille: 0,
                climbLengthM: 0,
                currentStation: StationRefugeProfile(
                    stationID: "TW-TRA-SHULIN",
                    stationName: "樹林",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 2,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 320,
                    isDoubleIslandPlatform: true,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=okTimedTransferRefuge|action=timedTransferRefuge|hold=140|margin=-320|flags=crossPlatformTransferGuaranteed"
        ),
        OvertakeAuditCase(
            id: "C08",
            scenarioID: "S06",
            description: "TRA North-Link Chongde->Heping: 380 m freight exceeds 260 m short siding, skips to 460 m Heping loop",
            input: OvertakeEvaluationInput(
                caseID: "C08",
                corridorName: "TRA-North-Link",
                slowTrainClass: .freightHeavy,
                expressTrainClass: .limitedExpress,
                slowTrainLengthM: 380,
                distanceToNextRefugeM: 11_000,
                slowRunToNextRefugeSec: 720,
                expressRunToNextRefugeSec: 420,
                slowAvgSpeedKmh: 55,
                expressAvgSpeedKmh: 95,
                currentLeadSec: 360,
                minHeadwaySec: 150,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 0,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 8,
                climbLengthM: 1_500,
                currentStation: StationRefugeProfile(
                    stationID: "TW-TRA-CHONGDE",
                    stationName: "崇德",
                    totalTracks: 3,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 1,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 260,
                    isDoubleIslandPlatform: false,
                    isPocketSiding: false
                ),
                nextRefugeStation: StationRefugeProfile(
                    stationID: "TW-TRA-HEPING",
                    stationName: "和平",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 2,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 460,
                    isDoubleIslandPlatform: false,
                    isPocketSiding: false
                )
            ),
            expectedSummary: "status=okSkipShortSidingToNext|action=skipToNextLongSiding|hold=0|margin=-120|flags=sidingLengthExceeded,skipShortSidingToFarStation,expressCautionedBehindFreight"
        ),
        OvertakeAuditCase(
            id: "C09",
            scenarioID: "S07",
            description: "TRA North-Link: 420 m freight exceeds both current 280 m and next 360 m sidings -> rejected, hold upstream",
            input: OvertakeEvaluationInput(
                caseID: "C09",
                corridorName: "TRA-North-Link",
                slowTrainClass: .freightHeavy,
                expressTrainClass: .limitedExpress,
                slowTrainLengthM: 420,
                distanceToNextRefugeM: 10_000,
                slowRunToNextRefugeSec: 660,
                expressRunToNextRefugeSec: 380,
                slowAvgSpeedKmh: 55,
                expressAvgSpeedKmh: 95,
                currentLeadSec: 240,
                minHeadwaySec: 150,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 0,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 5,
                climbLengthM: 1_000,
                currentStation: StationRefugeProfile(
                    stationID: "TW-TRA-XINBO",
                    stationName: "新城短側線",
                    totalTracks: 3,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 1,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 280,
                    isDoubleIslandPlatform: false,
                    isPocketSiding: false
                ),
                nextRefugeStation: StationRefugeProfile(
                    stationID: "TW-TRA-JINGMEI",
                    stationName: "景美側線",
                    totalTracks: 3,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 1,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 360,
                    isDoubleIslandPlatform: false,
                    isPocketSiding: false
                )
            ),
            expectedSummary: "status=rejectedAllSidingsExceededLength|action=holdAtUpstreamStation|hold=300|margin=-220|flags=sidingLengthExceeded"
        ),
        OvertakeAuditCase(
            id: "C10",
            scenarioID: "S08",
            description: "TRA Mountain Line 18 permille 4200 m climb: 340 m heavy freight gets +40 s bonus at +18 s margin -> escapes",
            input: OvertakeEvaluationInput(
                caseID: "C10",
                corridorName: "TRA-Mountain-Line",
                slowTrainClass: .freightHeavy,
                expressTrainClass: .limitedExpress,
                slowTrainLengthM: 340,
                distanceToNextRefugeM: 8_000,
                slowRunToNextRefugeSec: 540,
                expressRunToNextRefugeSec: 340,
                slowAvgSpeedKmh: 54,
                expressAvgSpeedKmh: 85,
                currentLeadSec: 398,
                minHeadwaySec: 150,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 0,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 18,
                climbLengthM: 4_200,
                currentStation: StationRefugeProfile(
                    stationID: "TW-TRA-MIAOLI",
                    stationName: "苗栗",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 2,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 420,
                    isDoubleIslandPlatform: false,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=okEscapeAhead|action=escapeToNextRefuge|hold=0|margin=18|flags=heavyFreightClimbPriorityApplied"
        ),
        OvertakeAuditCase(
            id: "C11",
            scenarioID: "S08",
            description: "TRA Mountain Line 18 permille 4200 m climb: passenger local gets no freight bonus at +18 s margin -> mandatory refuge",
            input: OvertakeEvaluationInput(
                caseID: "C11",
                corridorName: "TRA-Mountain-Line",
                slowTrainClass: .local,
                expressTrainClass: .limitedExpress,
                slowTrainLengthM: 160,
                distanceToNextRefugeM: 8_000,
                slowRunToNextRefugeSec: 540,
                expressRunToNextRefugeSec: 340,
                slowAvgSpeedKmh: 54,
                expressAvgSpeedKmh: 85,
                currentLeadSec: 398,
                minHeadwaySec: 150,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 0,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 18,
                climbLengthM: 4_200,
                currentStation: StationRefugeProfile(
                    stationID: "TW-TRA-MIAOLI",
                    stationName: "苗栗",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 2,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 420,
                    isDoubleIslandPlatform: false,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=okPassThroughRefuge|action=passThroughRefuge|hold=458|margin=18|flags=none"
        ),
        OvertakeAuditCase(
            id: "C12",
            scenarioID: "S09",
            description: "Hankyu Kyoto pocket siding 2/2 full (1000 permille) -> lockout triggers upstream hold to prevent deadlock",
            input: OvertakeEvaluationInput(
                caseID: "C12",
                corridorName: "Hankyu-Kyoto",
                slowTrainClass: .local,
                expressTrainClass: .limitedExpress,
                slowTrainLengthM: 160,
                distanceToNextRefugeM: 7_000,
                slowRunToNextRefugeSec: 450,
                expressRunToNextRefugeSec: 270,
                slowAvgSpeedKmh: 56,
                expressAvgSpeedKmh: 94,
                currentLeadSec: 180,
                minHeadwaySec: 120,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 30,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 0,
                climbLengthM: 0,
                currentStation: StationRefugeProfile(
                    stationID: "JP-HANKYU-SOJIJI-POCKET",
                    stationName: "袋狀待避站",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 2,
                    occupiedSidingTracks: 2,
                    sidingEffectiveLengthM: 220,
                    isDoubleIslandPlatform: false,
                    isPocketSiding: true
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=okUpstreamHoldDeadlockGuard|action=holdAtUpstreamStation|hold=240|margin=-150|flags=sidingFullLockout,pocketSidingBlocked"
        ),
        OvertakeAuditCase(
            id: "C13",
            scenarioID: "S10",
            description: "TRA 3-track station requested timed transfer -> lacks double-island 4 tracks, degrades to pass-through refuge",
            input: OvertakeEvaluationInput(
                caseID: "C13",
                corridorName: "TRA-Western-Trunk",
                slowTrainClass: .local,
                expressTrainClass: .limitedExpress,
                slowTrainLengthM: 200,
                distanceToNextRefugeM: 7_200,
                slowRunToNextRefugeSec: 440,
                expressRunToNextRefugeSec: 260,
                slowAvgSpeedKmh: 59,
                expressAvgSpeedKmh: 100,
                currentLeadSec: 90,
                minHeadwaySec: 150,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 35,
                expressStopsAtCurrentStation: true,
                expressDwellAtCurrentStationSec: 30,
                requestTimedTransfer: true,
                climbGradePermille: 0,
                climbLengthM: 0,
                currentStation: StationRefugeProfile(
                    stationID: "TW-TRA-YANGMEI",
                    stationName: "楊梅",
                    totalTracks: 3,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 1,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 260,
                    isDoubleIslandPlatform: false,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=degradedTransferBrokenToPassRefuge|action=passThroughRefuge|hold=180|margin=-240|flags=timedTransferBroken"
        ),
        OvertakeAuditCase(
            id: "C14",
            scenarioID: "S11",
            description: "Metro double-track hub with both main tracks occupied -> violates minEmergencyMainTracks = 1",
            input: OvertakeEvaluationInput(
                caseID: "C14",
                corridorName: "JP-Kanto-Trunk",
                slowTrainClass: .local,
                expressTrainClass: .express,
                slowTrainLengthM: 160,
                distanceToNextRefugeM: 6_000,
                slowRunToNextRefugeSec: 360,
                expressRunToNextRefugeSec: 240,
                slowAvgSpeedKmh: 60,
                expressAvgSpeedKmh: 90,
                currentLeadSec: 120,
                minHeadwaySec: 120,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 30,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 0,
                climbLengthM: 0,
                currentStation: StationRefugeProfile(
                    stationID: "JP-KANTO-CONGESTED",
                    stationName: "正線佔滿樞紐",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 2,
                    sidingTracks: 2,
                    occupiedSidingTracks: 1,
                    sidingEffectiveLengthM: 260,
                    isDoubleIslandPlatform: true,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=rejectedNoEmergencyMainTrack|action=holdAtUpstreamStation|hold=0|margin=-150|flags=emergencyMainTrackViolated"
        ),
        OvertakeAuditCase(
            id: "C15",
            scenarioID: "S12",
            description: "Exact integer ceiling speed-to-runtime derivation (5500 m at 64 vs 95 km/h -> 310 s vs 209 s) -> escapes with +59 s margin",
            input: OvertakeEvaluationInput(
                caseID: "C15",
                corridorName: "TRA-Western-Derived",
                slowTrainClass: .local,
                expressTrainClass: .rapid,
                slowTrainLengthM: 160,
                distanceToNextRefugeM: 5_500,
                slowRunToNextRefugeSec: 0,
                expressRunToNextRefugeSec: 0,
                slowAvgSpeedKmh: 64,
                expressAvgSpeedKmh: 95,
                currentLeadSec: 310,
                minHeadwaySec: 120,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 30,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 0,
                climbLengthM: 0,
                currentStation: StationRefugeProfile(
                    stationID: "TW-TRA-TAOYUAN",
                    stationName: "桃園",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 2,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 260,
                    isDoubleIslandPlatform: true,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=okEscapeAhead|action=escapeToNextRefuge|hold=0|margin=59|flags=none"
        ),
        OvertakeAuditCase(
            id: "C16",
            scenarioID: "S12",
            description: "Invalid negative distanceToNextRefugeM (-500 m) -> rejected deterministically",
            input: OvertakeEvaluationInput(
                caseID: "C16",
                corridorName: "Validation-Guard",
                slowTrainClass: .local,
                expressTrainClass: .express,
                slowTrainLengthM: 160,
                distanceToNextRefugeM: -500,
                slowRunToNextRefugeSec: 300,
                expressRunToNextRefugeSec: 200,
                slowAvgSpeedKmh: 60,
                expressAvgSpeedKmh: 90,
                currentLeadSec: 180,
                minHeadwaySec: 120,
                passAheadMarginSec: 45,
                switchClearanceSec: 30,
                slowScheduledDwellSec: 30,
                expressStopsAtCurrentStation: false,
                expressDwellAtCurrentStationSec: 0,
                requestTimedTransfer: false,
                climbGradePermille: 0,
                climbLengthM: 0,
                currentStation: StationRefugeProfile(
                    stationID: "TW-TRA-TAOYUAN",
                    stationName: "桃園",
                    totalTracks: 4,
                    mainTracks: 2,
                    occupiedMainTracks: 0,
                    sidingTracks: 2,
                    occupiedSidingTracks: 0,
                    sidingEffectiveLengthM: 260,
                    isDoubleIslandPlatform: true,
                    isPocketSiding: false
                ),
                nextRefugeStation: nil
            ),
            expectedSummary: "status=rejectedInvalidInput|action=rejectInput|hold=0|margin=0|flags=invalidDistance"
        ),
    ]
}
