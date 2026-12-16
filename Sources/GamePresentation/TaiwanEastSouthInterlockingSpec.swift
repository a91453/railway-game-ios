// TAIWAN-EAST-SOUTH-SINGLE-TRACK-INTERLOCKING-SPEC (decision 1510): the
// Taiwan Railway's east coast corridor, the 臺東線 (花蓮–臺東) and the 南迴線
// (臺東–枋寮), as one value-type corridor, and the interlocking, siding,
// priority and meet-shift rules a timetable on it is checked against.
//
// Rules and data only, in whole numbers: seconds, millimetres, percent and
// score points. Nothing here lays track, reads the world or runs a train;
// GameCore's own meets and overtakes (decision 59, ScheduledTraffic.swift)
// and its deadlock rules (Deadlock.swift) are untouched, and decision
// 1387's South-Link validator (TaiwanSouthLinkSpec.swift) keeps its own
// fourteen points. The engine is TaiwanEastSouthInterlockingEngine.swift;
// tools/taiwan-rail/east_south_interlocking_audit.py recomputes the sixteen
// standard cases from this file with the same integer formulas.
//
// Every value carries where it comes from: `exactMath` (a unit or a value
// derived by arithmetic), `publicRailwayFact` (a public fact about the line:
// station order, the 花蓮–吉安 double track, the South-Link's single track)
// or `gameDefault` (a representative value no measurement has tuned yet;
// all of them are listed by the audit's `--pending`).

import Foundation

/// Where a value comes from (decision 1510).
enum EastSouthValueSource: String, Sendable, Equatable, Codable, CaseIterable {
    /// A unit or a value derived by arithmetic.
    case exactMath
    /// A public fact about the line.
    case publicRailwayFact
    /// A representative value still to be tuned.
    case gameDefault
}

/// A named whole-number constant of the rules.
struct EastSouthConstant: Sendable, Equatable, Codable {
    let name: String
    let value: Int
    let unit: String
    let source: EastSouthValueSource
}

/// Which line a node belongs to.
public enum EastSouthLine: String, Sendable, Equatable, Codable, CaseIterable {
    /// 臺東線, 花蓮–臺東.
    case taitungLine
    /// 南迴線, 臺東–枋寮.
    case southLinkLine
}

/// Single or double main track between two neighbouring nodes.
enum EastSouthTrackKind: String, Sendable, Equatable, Codable, CaseIterable {
    case singleTrack
    case doubleTrack
}

/// Where a consist that has ended its service must be cleared to.
enum EastSouthClearanceTarget: String, Sendable, Equatable, Codable, CaseIterable {
    /// Not a clearance point.
    case none
    /// A depot section (機務段或機務分段) next to the station.
    case depotSection
    /// A dedicated stabling siding (專屬留置線).
    case stablingSiding
}

/// A station or signal post of the corridor, in corridor order from 花蓮.
struct EastSouthNode: Sendable, Equatable, Codable {
    /// Position from 花蓮 (0) to 枋寮.
    let index: Int
    let name: String
    let line: EastSouthLine
    /// A signal post or signal station: trains meet, passengers do not
    /// board.
    let isSignalPost: Bool
    /// Main tracks through the node (2 at a double-track end).
    let mainTracks: Int
    /// Side tracks a train can stand on to meet or be overtaken.
    let sidingTracks: Int
    /// Effective standing length of the shortest side track in mm, 0 when
    /// there is none.
    let sidingEffectiveLengthMM: Int
    /// A terminal where ended consists must be cleared off the platform
    /// tracks (花蓮, 玉里, 臺東, 枋寮).
    let isTerminalClearanceStation: Bool
    let clearanceTarget: EastSouthClearanceTarget
    /// The source of the track counts and length.
    let source: EastSouthValueSource

    var totalTracks: Int { mainTracks + sidingTracks }
}

/// The stretch between two neighbouring nodes.
struct EastSouthSegment: Sendable, Equatable, Codable {
    let from: String
    let to: String
    let kind: EastSouthTrackKind
    /// One-way standard running time of a local train, seconds.
    let localRunSec: Int
    let kindSource: EastSouthValueSource
    let runSource: EastSouthValueSource
}

/// The four train classes, highest priority first.
enum EastSouthTier: String, Sendable, Equatable, Codable, CaseIterable {
    /// 普悠瑪、太魯閣、EMU3000 新自強.
    case expressTilt
    /// PP 自強、觀光列車.
    case limitedExpress
    /// 莒光號.
    case semiExpress
    /// 區間車.
    case local
}

/// A class's priority weight and running time.
struct EastSouthTierRule: Sendable, Equatable, Codable {
    let tier: EastSouthTier
    /// Weight in the meet-shift delay score.
    let weight: Int
    /// Running time as a percentage of the local's, rounded up.
    let runPercent: Int
    let source: EastSouthValueSource
}

/// A consist the siding check knows.
struct EastSouthConsist: Sendable, Equatable, Codable {
    let id: String
    let displayName: String
    let tier: EastSouthTier
    /// Vehicles, locomotives included.
    let cars: Int
    /// `cars × nominalCarLengthMM`.
    let lengthMM: Int
    let source: EastSouthValueSource
}

/// Which way a train runs along the corridor.
enum EastSouthDirection: String, Sendable, Equatable, Codable, CaseIterable {
    /// 花蓮 → 臺東 → 枋寮 (index rising, "south").
    case towardFangliao
    /// 枋寮 → 臺東 → 花蓮 (index falling, "north").
    case towardHualien
}

/// Which track a train stands on at a stop.
enum EastSouthTrackUse: String, Sendable, Equatable, Codable, CaseIterable {
    case main
    case siding
}

/// One timetable entry of a run.
struct EastSouthStop: Sendable, Equatable, Codable {
    let node: String
    let arrSec: Int
    let depSec: Int
    let track: EastSouthTrackUse
}

/// A train's run, its stops at neighbouring nodes in running order.
struct EastSouthRun: Sendable, Equatable, Codable {
    let train: String
    let consist: String
    let stops: [EastSouthStop]
    /// The run ends its service at its last stop.
    let isServiceEnded: Bool
    /// An ended consist leaves the platform track to its clearance target
    /// at the last stop's `depSec`; otherwise it stands there for good.
    let clearedToStabling: Bool
}

/// A timetable scenario: runs checked together.
struct EastSouthTimetableScenario: Sendable, Equatable, Codable {
    let id: String
    let title: String
    let runs: [EastSouthRun]
}

/// One of the two trains of a planned meet, with its plan at the meet
/// station.
struct EastSouthMeetTrain: Sendable, Equatable, Codable {
    let train: String
    let consist: String
    let plannedArrivalSec: Int
    let plannedDepartureSec: Int
}

/// A planned meet and the delay one of its trains runs late by.
struct EastSouthMeetShiftScenario: Sendable, Equatable, Codable {
    let id: String
    let title: String
    let originalMeet: String
    let towardFangliao: EastSouthMeetTrain
    let towardHualien: EastSouthMeetTrain
    let delayedTrain: EastSouthDirection
    let delaySec: Int
}

/// One of two same-direction trains leaving the first node of a path.
struct EastSouthOvertakeTrain: Sendable, Equatable, Codable {
    let train: String
    let consist: String
    let departureSec: Int
}

/// A slower leader and a follower over neighbouring nodes.
struct EastSouthOvertakeScenario: Sendable, Equatable, Codable {
    let id: String
    let title: String
    let path: [String]
    let leader: EastSouthOvertakeTrain
    let follower: EastSouthOvertakeTrain
}

/// The kind of input a scenario holds.
enum EastSouthScenarioKind: String, Sendable, Equatable, Codable, CaseIterable {
    case timetable
    case meetShift
    case overtake
}

/// The index of the twelve scenarios.
struct EastSouthScenarioEntry: Sendable, Equatable, Codable {
    let id: String
    let title: String
    let kind: EastSouthScenarioKind
}

/// A standard case: a scenario, small overrides and the exact output.
struct EastSouthStandardCase: Sendable, Equatable, Codable {
    let id: String
    let scenario: String
    /// Meet-shift scenarios: the delay used instead of the scenario's.
    let delaySecOverride: Int?
    /// Timetable scenarios: seconds added to every time of the last run.
    let timeShiftLastRunSec: Int
    /// Timetable scenarios: every ended consist is cleared to stabling.
    let clearIdleTrains: Bool
    let expected: String
}

/// The corridor's nodes and segments, so tests can check a changed copy.
struct EastSouthTopology: Sendable, Equatable, Codable {
    let nodes: [EastSouthNode]
    let segments: [EastSouthSegment]

    static let registry = EastSouthTopology(
        nodes: TaiwanEastSouthInterlockingRegistry.nodes,
        segments: TaiwanEastSouthInterlockingRegistry.segments)

    func node(named name: String) -> EastSouthNode? {
        nodes.first { $0.name == name }
    }

    /// The segment between two neighbouring indices, in either order.
    func segment(between first: Int, and second: Int) -> EastSouthSegment? {
        let low = min(first, second)
        guard abs(first - second) == 1, low >= 0, low < segments.count else { return nil }
        return segments[low]
    }
}

/// The corridor, constants, consists, classes, scenarios and standard cases
/// (decision 1510).
enum TaiwanEastSouthInterlockingRegistry {
    static let decision = 1510
    static let specID = "TAIWAN-EAST-SOUTH-SINGLE-TRACK-INTERLOCKING-SPEC"

    static let constants: [EastSouthConstant] = [
        EastSouthConstant(name: "headwayBufferSec", value: 180, unit: "s", source: .gameDefault),
        EastSouthConstant(name: "opposingClearanceSec", value: 60, unit: "s", source: .gameDefault),
        EastSouthConstant(name: "berthSafetyMarginMM", value: 10_000, unit: "mm", source: .gameDefault),
        EastSouthConstant(name: "meetShiftPenaltyScore", value: 240, unit: "score", source: .gameDefault),
        EastSouthConstant(name: "stationDwellSec", value: 30, unit: "s", source: .gameDefault),
        EastSouthConstant(name: "nominalCarLengthMM", value: 20_000, unit: "mm", source: .gameDefault),
        EastSouthConstant(name: "minimumMeetTracks", value: 2, unit: "tracks", source: .exactMath),
        EastSouthConstant(name: "percentDenominator", value: 100, unit: "percent", source: .exactMath),
    ]

    static func constant(_ name: String) -> Int {
        constants.first { $0.name == name }?.value ?? 0
    }

    static var headwayBufferSec: Int { constant("headwayBufferSec") }
    static var opposingClearanceSec: Int { constant("opposingClearanceSec") }
    static var berthSafetyMarginMM: Int { constant("berthSafetyMarginMM") }
    static var meetShiftPenaltyScore: Int { constant("meetShiftPenaltyScore") }
    static var stationDwellSec: Int { constant("stationDwellSec") }
    static var nominalCarLengthMM: Int { constant("nominalCarLengthMM") }
    static var minimumMeetTracks: Int { constant("minimumMeetTracks") }
    static var percentDenominator: Int { constant("percentDenominator") }

    /// Twenty-three nodes, 花蓮 to 枋寮: thirteen of the 臺東線 and ten of the
    /// 南迴線, the three signal posts of the 枋野 stretch included.
    static let nodes: [EastSouthNode] = [
        EastSouthNode(index: 0, name: "花蓮", line: .taitungLine, isSignalPost: false, mainTracks: 2, sidingTracks: 4, sidingEffectiveLengthMM: 340_000, isTerminalClearanceStation: true, clearanceTarget: .depotSection, source: .gameDefault),
        EastSouthNode(index: 1, name: "吉安", line: .taitungLine, isSignalPost: false, mainTracks: 2, sidingTracks: 1, sidingEffectiveLengthMM: 300_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 2, name: "壽豐", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 1, sidingEffectiveLengthMM: 280_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 3, name: "鳳林", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 2, sidingEffectiveLengthMM: 300_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 4, name: "光復", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 2, sidingEffectiveLengthMM: 300_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 5, name: "瑞穗", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 2, sidingEffectiveLengthMM: 300_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 6, name: "玉里", line: .taitungLine, isSignalPost: false, mainTracks: 2, sidingTracks: 2, sidingEffectiveLengthMM: 340_000, isTerminalClearanceStation: true, clearanceTarget: .depotSection, source: .gameDefault),
        EastSouthNode(index: 7, name: "東竹", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 1, sidingEffectiveLengthMM: 220_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 8, name: "富里", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 1, sidingEffectiveLengthMM: 260_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 9, name: "池上", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 2, sidingEffectiveLengthMM: 300_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 10, name: "關山", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 2, sidingEffectiveLengthMM: 300_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 11, name: "鹿野", line: .taitungLine, isSignalPost: false, mainTracks: 1, sidingTracks: 1, sidingEffectiveLengthMM: 280_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 12, name: "臺東", line: .taitungLine, isSignalPost: false, mainTracks: 2, sidingTracks: 3, sidingEffectiveLengthMM: 340_000, isTerminalClearanceStation: true, clearanceTarget: .depotSection, source: .gameDefault),
        EastSouthNode(index: 13, name: "康樂", line: .southLinkLine, isSignalPost: false, mainTracks: 1, sidingTracks: 1, sidingEffectiveLengthMM: 260_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 14, name: "知本", line: .southLinkLine, isSignalPost: false, mainTracks: 1, sidingTracks: 2, sidingEffectiveLengthMM: 300_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 15, name: "太麻里", line: .southLinkLine, isSignalPost: false, mainTracks: 1, sidingTracks: 1, sidingEffectiveLengthMM: 280_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 16, name: "金崙", line: .southLinkLine, isSignalPost: false, mainTracks: 1, sidingTracks: 1, sidingEffectiveLengthMM: 240_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 17, name: "大武", line: .southLinkLine, isSignalPost: false, mainTracks: 1, sidingTracks: 2, sidingEffectiveLengthMM: 280_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 18, name: "古莊號誌", line: .southLinkLine, isSignalPost: true, mainTracks: 2, sidingTracks: 0, sidingEffectiveLengthMM: 0, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 19, name: "中央號誌", line: .southLinkLine, isSignalPost: true, mainTracks: 2, sidingTracks: 0, sidingEffectiveLengthMM: 0, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 20, name: "枋野", line: .southLinkLine, isSignalPost: true, mainTracks: 1, sidingTracks: 2, sidingEffectiveLengthMM: 300_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 21, name: "枋山", line: .southLinkLine, isSignalPost: false, mainTracks: 1, sidingTracks: 1, sidingEffectiveLengthMM: 280_000, isTerminalClearanceStation: false, clearanceTarget: .none, source: .gameDefault),
        EastSouthNode(index: 22, name: "枋寮", line: .southLinkLine, isSignalPost: false, mainTracks: 2, sidingTracks: 2, sidingEffectiveLengthMM: 320_000, isTerminalClearanceStation: true, clearanceTarget: .stablingSiding, source: .gameDefault),
    ]

    /// Twenty-two segments between neighbouring nodes, 花蓮 to 枋寮.
    static let segments: [EastSouthSegment] = [
        EastSouthSegment(from: "花蓮", to: "吉安", kind: .doubleTrack, localRunSec: 300, kindSource: .publicRailwayFact, runSource: .gameDefault),
        EastSouthSegment(from: "吉安", to: "壽豐", kind: .singleTrack, localRunSec: 1_080, kindSource: .gameDefault, runSource: .gameDefault),
        EastSouthSegment(from: "壽豐", to: "鳳林", kind: .singleTrack, localRunSec: 1_200, kindSource: .gameDefault, runSource: .gameDefault),
        EastSouthSegment(from: "鳳林", to: "光復", kind: .singleTrack, localRunSec: 720, kindSource: .gameDefault, runSource: .gameDefault),
        EastSouthSegment(from: "光復", to: "瑞穗", kind: .singleTrack, localRunSec: 1_320, kindSource: .gameDefault, runSource: .gameDefault),
        EastSouthSegment(from: "瑞穗", to: "玉里", kind: .singleTrack, localRunSec: 1_440, kindSource: .gameDefault, runSource: .gameDefault),
        EastSouthSegment(from: "玉里", to: "東竹", kind: .singleTrack, localRunSec: 900, kindSource: .gameDefault, runSource: .gameDefault),
        EastSouthSegment(from: "東竹", to: "富里", kind: .singleTrack, localRunSec: 540, kindSource: .gameDefault, runSource: .gameDefault),
        EastSouthSegment(from: "富里", to: "池上", kind: .singleTrack, localRunSec: 720, kindSource: .gameDefault, runSource: .gameDefault),
        EastSouthSegment(from: "池上", to: "關山", kind: .singleTrack, localRunSec: 600, kindSource: .gameDefault, runSource: .gameDefault),
        EastSouthSegment(from: "關山", to: "鹿野", kind: .singleTrack, localRunSec: 960, kindSource: .gameDefault, runSource: .gameDefault),
        EastSouthSegment(from: "鹿野", to: "臺東", kind: .singleTrack, localRunSec: 1_080, kindSource: .gameDefault, runSource: .gameDefault),
        EastSouthSegment(from: "臺東", to: "康樂", kind: .singleTrack, localRunSec: 360, kindSource: .publicRailwayFact, runSource: .gameDefault),
        EastSouthSegment(from: "康樂", to: "知本", kind: .singleTrack, localRunSec: 420, kindSource: .publicRailwayFact, runSource: .gameDefault),
        EastSouthSegment(from: "知本", to: "太麻里", kind: .singleTrack, localRunSec: 720, kindSource: .publicRailwayFact, runSource: .gameDefault),
        EastSouthSegment(from: "太麻里", to: "金崙", kind: .singleTrack, localRunSec: 660, kindSource: .publicRailwayFact, runSource: .gameDefault),
        EastSouthSegment(from: "金崙", to: "大武", kind: .singleTrack, localRunSec: 1_200, kindSource: .publicRailwayFact, runSource: .gameDefault),
        EastSouthSegment(from: "大武", to: "古莊號誌", kind: .singleTrack, localRunSec: 300, kindSource: .publicRailwayFact, runSource: .gameDefault),
        EastSouthSegment(from: "古莊號誌", to: "中央號誌", kind: .doubleTrack, localRunSec: 600, kindSource: .gameDefault, runSource: .gameDefault),
        EastSouthSegment(from: "中央號誌", to: "枋野", kind: .singleTrack, localRunSec: 600, kindSource: .publicRailwayFact, runSource: .gameDefault),
        EastSouthSegment(from: "枋野", to: "枋山", kind: .singleTrack, localRunSec: 480, kindSource: .publicRailwayFact, runSource: .gameDefault),
        EastSouthSegment(from: "枋山", to: "枋寮", kind: .singleTrack, localRunSec: 720, kindSource: .publicRailwayFact, runSource: .gameDefault),
    ]

    /// The four classes: weight 4 to 1, running time 80 % to 100 % of a
    /// local's.
    static let tiers: [EastSouthTierRule] = [
        EastSouthTierRule(tier: .expressTilt, weight: 4, runPercent: 80, source: .gameDefault),
        EastSouthTierRule(tier: .limitedExpress, weight: 3, runPercent: 85, source: .gameDefault),
        EastSouthTierRule(tier: .semiExpress, weight: 2, runPercent: 90, source: .gameDefault),
        EastSouthTierRule(tier: .local, weight: 1, runPercent: 100, source: .gameDefault),
    ]

    /// The consists, each `cars × nominalCarLengthMM` long.
    static let consists: [EastSouthConsist] = [
        EastSouthConsist(id: "emu3000x12", displayName: "EMU3000 新自強 12 節", tier: .expressTilt, cars: 12, lengthMM: 240_000, source: .exactMath),
        EastSouthConsist(id: "temu2000x8", displayName: "TEMU2000 普悠瑪 8 節", tier: .expressTilt, cars: 8, lengthMM: 160_000, source: .exactMath),
        EastSouthConsist(id: "temu1000x8", displayName: "TEMU1000 太魯閣 8 節", tier: .expressTilt, cars: 8, lengthMM: 160_000, source: .exactMath),
        EastSouthConsist(id: "pushPullx14", displayName: "PP 自強 14 輛（含兩端機車）", tier: .limitedExpress, cars: 14, lengthMM: 280_000, source: .exactMath),
        EastSouthConsist(id: "chukuangx9", displayName: "莒光號 9 輛（含機車）", tier: .semiExpress, cars: 9, lengthMM: 180_000, source: .exactMath),
        EastSouthConsist(id: "localx5", displayName: "區間車 5 節", tier: .local, cars: 5, lengthMM: 100_000, source: .exactMath),
    ]

    static func consist(id: String) -> EastSouthConsist? {
        consists.first { $0.id == id }
    }

    static func rule(for tier: EastSouthTier) -> EastSouthTierRule? {
        tiers.first { $0.tier == tier }
    }

    /// The twelve scenarios.
    static let scenarios: [EastSouthScenarioEntry] = [
        EastSouthScenarioEntry(id: "S01", title: "玉里–東竹–富里單線正常交會", kind: .timetable),
        EastSouthScenarioEntry(id: "S02", title: "12 節 EMU3000 誤入東竹短股道", kind: .timetable),
        EastSouthScenarioEntry(id: "S03", title: "古莊／中央號誌雙線段對向交會", kind: .timetable),
        EastSouthScenarioEntry(id: "S04", title: "知本–太麻里單線對向區間重疊", kind: .timetable),
        EastSouthScenarioEntry(id: "S05", title: "光復–瑞穗同向追尾閉塞違規", kind: .timetable),
        EastSouthScenarioEntry(id: "S06", title: "太魯閣於瑞穗超越區間車", kind: .overtake),
        EastSouthScenarioEntry(id: "S07", title: "普悠瑪延誤 480 秒交會由關山移至池上", kind: .meetShift),
        EastSouthScenarioEntry(id: "S08", title: "普悠瑪小延誤 60 秒維持關山交會", kind: .meetShift),
        EastSouthScenarioEntry(id: "S09", title: "臺東終到停班車佔進站股道", kind: .timetable),
        EastSouthScenarioEntry(id: "S10", title: "花蓮–吉安雙線對向放行", kind: .timetable),
        EastSouthScenarioEntry(id: "S11", title: "富里股道全滿溢位", kind: .timetable),
        EastSouthScenarioEntry(id: "S12", title: "金崙一帶 PP 自強無可容交會股道", kind: .meetShift),
    ]

    static let timetableScenarios: [EastSouthTimetableScenario] = [
        EastSouthTimetableScenario(id: "S01", title: "玉里–東竹–富里單線正常交會", runs: [
            EastSouthRun(train: "區間車南下", consist: "localx5", stops: [
                EastSouthStop(node: "玉里", arrSec: 30_000, depSec: 30_000, track: .main),
                EastSouthStop(node: "東竹", arrSec: 30_900, depSec: 31_260, track: .siding),
                EastSouthStop(node: "富里", arrSec: 31_800, depSec: 31_800, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
            EastSouthRun(train: "普悠瑪北上", consist: "temu2000x8", stops: [
                EastSouthStop(node: "富里", arrSec: 30_600, depSec: 30_600, track: .main),
                EastSouthStop(node: "東竹", arrSec: 31_032, depSec: 31_032, track: .main),
                EastSouthStop(node: "玉里", arrSec: 31_752, depSec: 31_752, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
        ]),
        EastSouthTimetableScenario(id: "S02", title: "12 節 EMU3000 誤入東竹短股道", runs: [
            EastSouthRun(train: "區間車南下", consist: "localx5", stops: [
                EastSouthStop(node: "玉里", arrSec: 30_300, depSec: 30_300, track: .main),
                EastSouthStop(node: "東竹", arrSec: 31_200, depSec: 31_200, track: .main),
                EastSouthStop(node: "富里", arrSec: 31_740, depSec: 31_740, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
            EastSouthRun(train: "EMU3000北上", consist: "emu3000x12", stops: [
                EastSouthStop(node: "富里", arrSec: 30_600, depSec: 30_600, track: .main),
                EastSouthStop(node: "東竹", arrSec: 31_032, depSec: 31_300, track: .siding),
                EastSouthStop(node: "玉里", arrSec: 32_020, depSec: 32_020, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
        ]),
        EastSouthTimetableScenario(id: "S03", title: "古莊／中央號誌雙線段對向交會", runs: [
            EastSouthRun(train: "EMU3000往枋寮", consist: "emu3000x12", stops: [
                EastSouthStop(node: "大武", arrSec: 50_000, depSec: 50_000, track: .main),
                EastSouthStop(node: "古莊號誌", arrSec: 50_240, depSec: 50_240, track: .main),
                EastSouthStop(node: "中央號誌", arrSec: 50_720, depSec: 50_720, track: .main),
                EastSouthStop(node: "枋野", arrSec: 51_200, depSec: 51_200, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
            EastSouthRun(train: "普悠瑪往臺東", consist: "temu2000x8", stops: [
                EastSouthStop(node: "枋野", arrSec: 50_100, depSec: 50_100, track: .main),
                EastSouthStop(node: "中央號誌", arrSec: 50_580, depSec: 50_580, track: .main),
                EastSouthStop(node: "古莊號誌", arrSec: 51_060, depSec: 51_060, track: .main),
                EastSouthStop(node: "大武", arrSec: 51_300, depSec: 51_300, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
        ]),
        EastSouthTimetableScenario(id: "S04", title: "知本–太麻里單線對向區間重疊", runs: [
            EastSouthRun(train: "區間車往枋寮", consist: "localx5", stops: [
                EastSouthStop(node: "知本", arrSec: 40_000, depSec: 40_000, track: .main),
                EastSouthStop(node: "太麻里", arrSec: 40_720, depSec: 40_720, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
            EastSouthRun(train: "莒光往臺東", consist: "chukuangx9", stops: [
                EastSouthStop(node: "太麻里", arrSec: 40_500, depSec: 40_500, track: .main),
                EastSouthStop(node: "知本", arrSec: 41_148, depSec: 41_148, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
        ]),
        EastSouthTimetableScenario(id: "S05", title: "光復–瑞穗同向追尾閉塞違規", runs: [
            EastSouthRun(train: "區間車南下", consist: "localx5", stops: [
                EastSouthStop(node: "光復", arrSec: 32_400, depSec: 32_400, track: .main),
                EastSouthStop(node: "瑞穗", arrSec: 33_720, depSec: 33_720, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
            EastSouthRun(train: "太魯閣南下", consist: "temu1000x8", stops: [
                EastSouthStop(node: "光復", arrSec: 32_520, depSec: 32_520, track: .main),
                EastSouthStop(node: "瑞穗", arrSec: 33_576, depSec: 33_576, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
        ]),
        EastSouthTimetableScenario(id: "S09", title: "臺東終到停班車佔進站股道", runs: [
            EastSouthRun(train: "區間車終到臺東", consist: "localx5", stops: [
                EastSouthStop(node: "鹿野", arrSec: 60_000, depSec: 60_000, track: .main),
                EastSouthStop(node: "臺東", arrSec: 61_080, depSec: 61_380, track: .main),
            ], isServiceEnded: true, clearedToStabling: false),
            EastSouthRun(train: "自強往枋寮", consist: "emu3000x12", stops: [
                EastSouthStop(node: "鹿野", arrSec: 61_500, depSec: 61_500, track: .main),
                EastSouthStop(node: "臺東", arrSec: 62_364, depSec: 62_424, track: .main),
                EastSouthStop(node: "康樂", arrSec: 62_712, depSec: 62_712, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
        ]),
        EastSouthTimetableScenario(id: "S10", title: "花蓮–吉安雙線對向放行", runs: [
            EastSouthRun(train: "太魯閣南下", consist: "temu1000x8", stops: [
                EastSouthStop(node: "花蓮", arrSec: 20_000, depSec: 20_000, track: .main),
                EastSouthStop(node: "吉安", arrSec: 20_240, depSec: 20_240, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
            EastSouthRun(train: "區間車北上", consist: "localx5", stops: [
                EastSouthStop(node: "吉安", arrSec: 20_100, depSec: 20_100, track: .main),
                EastSouthStop(node: "花蓮", arrSec: 20_400, depSec: 20_400, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
        ]),
        EastSouthTimetableScenario(id: "S11", title: "富里股道全滿溢位", runs: [
            EastSouthRun(train: "區間車南下", consist: "localx5", stops: [
                EastSouthStop(node: "東竹", arrSec: 45_000, depSec: 45_000, track: .main),
                EastSouthStop(node: "富里", arrSec: 45_540, depSec: 46_420, track: .siding),
                EastSouthStop(node: "池上", arrSec: 47_140, depSec: 47_140, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
            EastSouthRun(train: "普悠瑪北上", consist: "temu2000x8", stops: [
                EastSouthStop(node: "池上", arrSec: 45_300, depSec: 45_300, track: .main),
                EastSouthStop(node: "富里", arrSec: 45_876, depSec: 46_380, track: .main),
                EastSouthStop(node: "東竹", arrSec: 46_812, depSec: 46_812, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
            EastSouthRun(train: "莒光北上", consist: "chukuangx9", stops: [
                EastSouthStop(node: "池上", arrSec: 45_700, depSec: 45_700, track: .main),
                EastSouthStop(node: "富里", arrSec: 46_348, depSec: 46_600, track: .main),
                EastSouthStop(node: "東竹", arrSec: 47_086, depSec: 47_086, track: .main),
            ], isServiceEnded: false, clearedToStabling: false),
        ]),
    ]

    static let meetShiftScenarios: [EastSouthMeetShiftScenario] = [
        EastSouthMeetShiftScenario(id: "S07", title: "普悠瑪延誤 480 秒交會由關山移至池上", originalMeet: "關山",
            towardFangliao: EastSouthMeetTrain(train: "普悠瑪南下", consist: "temu2000x8", plannedArrivalSec: 36_000, plannedDepartureSec: 36_030),
            towardHualien: EastSouthMeetTrain(train: "區間車北上", consist: "localx5", plannedArrivalSec: 35_100, plannedDepartureSec: 36_060),
            delayedTrain: .towardFangliao, delaySec: 480),
        EastSouthMeetShiftScenario(id: "S08", title: "普悠瑪小延誤 60 秒維持關山交會", originalMeet: "關山",
            towardFangliao: EastSouthMeetTrain(train: "普悠瑪南下", consist: "temu2000x8", plannedArrivalSec: 36_000, plannedDepartureSec: 36_030),
            towardHualien: EastSouthMeetTrain(train: "區間車北上", consist: "localx5", plannedArrivalSec: 35_100, plannedDepartureSec: 36_060),
            delayedTrain: .towardFangliao, delaySec: 60),
        EastSouthMeetShiftScenario(id: "S12", title: "金崙一帶 PP 自強無可容交會股道", originalMeet: "金崙",
            towardFangliao: EastSouthMeetTrain(train: "EMU3000往枋寮", consist: "emu3000x12", plannedArrivalSec: 70_000, plannedDepartureSec: 70_030),
            towardHualien: EastSouthMeetTrain(train: "PP自強往臺東", consist: "pushPullx14", plannedArrivalSec: 69_800, plannedDepartureSec: 70_090),
            delayedTrain: .towardFangliao, delaySec: 300),
    ]

    static let overtakeScenarios: [EastSouthOvertakeScenario] = [
        EastSouthOvertakeScenario(id: "S06", title: "太魯閣於瑞穗超越區間車", path: ["光復", "瑞穗", "玉里"],
            leader: EastSouthOvertakeTrain(train: "區間車南下", consist: "localx5", departureSec: 32_400),
            follower: EastSouthOvertakeTrain(train: "太魯閣南下", consist: "temu1000x8", departureSec: 32_880)),
    ]

    /// The sixteen standard cases and their exact outputs.
    static let standardCases: [EastSouthStandardCase] = [
        EastSouthStandardCase(id: "C01", scenario: "S01", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "OK"),
        EastSouthStandardCase(id: "C02", scenario: "S02", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "sidingLengthExceeded(東竹,EMU3000北上,need=250000,have=220000)"),
        EastSouthStandardCase(id: "C03", scenario: "S03", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "OK"),
        EastSouthStandardCase(id: "C04", scenario: "S04", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "singleTrackOpposingOverlap(知本-太麻里,區間車往枋寮,莒光往臺東,overlap=280)"),
        EastSouthStandardCase(id: "C05", scenario: "S05", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "sameDirectionHeadwayViolation(光復-瑞穗,區間車南下,太魯閣南下,gap=-144)"),
        EastSouthStandardCase(id: "C06", scenario: "S06", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "overtakeAt station=瑞穗 hold=396"),
        EastSouthStandardCase(id: "C07", scenario: "S07", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "shiftMeetNorth meet=池上 score=2160 keep=2400 north=2160 south=5358"),
        EastSouthStandardCase(id: "C08", scenario: "S08", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "keepOriginalMeet meet=關山 score=300 keep=300 north=1320 south=3258"),
        EastSouthStandardCase(id: "C09", scenario: "S09", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "terminalThroatOccupiedByIdleTrain(臺東,idle=區間車終到臺東,blocked=自強往枋寮,clearTo=depotSection@臺東)"),
        EastSouthStandardCase(id: "C10", scenario: "S10", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "OK"),
        EastSouthStandardCase(id: "C11", scenario: "S11", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "stationCapacityExceeded(富里,at=46348,trains=3,tracks=2)"),
        EastSouthStandardCase(id: "C12", scenario: "S12", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "blockedNoPassingSiding meet=none score=none keep=blocked north=blocked south=blocked"),
        EastSouthStandardCase(id: "C13", scenario: "S07", delaySecOverride: 264, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "keepOriginalMeet meet=關山 score=1320 keep=1320 north=1320 south=4278"),
        EastSouthStandardCase(id: "C14", scenario: "S07", delaySecOverride: 265, timeShiftLastRunSec: 0, clearIdleTrains: false, expected: "shiftMeetNorth meet=池上 score=1320 keep=1325 north=1320 south=4283"),
        EastSouthStandardCase(id: "C15", scenario: "S04", delaySecOverride: nil, timeShiftLastRunSec: 280, clearIdleTrains: false, expected: "OK"),
        EastSouthStandardCase(id: "C16", scenario: "S09", delaySecOverride: nil, timeShiftLastRunSec: 0, clearIdleTrains: true, expected: "OK"),
    ]
}
