// TAIWAN-EAST-SOUTH-SINGLE-TRACK-INTERLOCKING-SPEC (decision 1510): the
// integer engine over TaiwanEastSouthInterlockingSpec.swift's corridor.
//
// Four parts, every one deterministic and in whole numbers:
//  1. ``EastSouthInterlockingValidator``: single-track opposing overlap,
//     same-direction headway, siding length, station capacity and ended
//     consists left standing in a terminal throat or on the only meet track.
//  2. ``EastSouthPriorityJudge``: whether a faster, higher-priority follower
//     overtakes a slower leader, and where.
//  3. ``EastSouthMeetShiftEvaluator``: keep a meet or move it one node north
//     or south when one of the two trains runs late, by weighted delay.
//  4. ``EastSouthStandardCaseRunner``: the sixteen standard cases, rendered
//     as the exact strings the registry and the audit tool hold.
//
// The audit tool (tools/taiwan-rail/east_south_interlocking_audit.py)
// repeats these formulas line for line; a change here changes
// `formulaVersion` and the decision's case table together.

import Foundation

/// The rules a timetable can break.
enum EastSouthIssueKind: String, Sendable, Equatable, Codable, CaseIterable {
    case unknownConsist
    case tooFewStops
    case unknownNode
    case nonAdjacentStops
    case timeRunsBackwards
    case singleTrackOpposingOverlap
    case sameDirectionHeadwayViolation
    case sidingLengthExceeded
    case stationCapacityExceeded
    case terminalThroatOccupiedByIdleTrain
}

/// A broken rule and its details.
struct EastSouthIssue: Sendable, Equatable, Codable {
    let kind: EastSouthIssueKind
    let detail: String

    var rendered: String { "\(kind.rawValue)(\(detail))" }
}

/// Shared integer helpers.
enum EastSouthInterlockingMath {
    /// Bumped whenever a formula below changes.
    static let formulaVersion = "east-south-interlocking-v1"

    /// A class's running time over a local's `localRunSec`, rounded up.
    static func runSec(localRunSec: Int, tier: EastSouthTier) -> Int {
        let denominator = TaiwanEastSouthInterlockingRegistry.percentDenominator
        let percent = TaiwanEastSouthInterlockingRegistry.rule(for: tier)?.runPercent ?? denominator
        return (localRunSec * percent + denominator - 1) / denominator
    }

    static func weight(of tier: EastSouthTier) -> Int {
        TaiwanEastSouthInterlockingRegistry.rule(for: tier)?.weight ?? 0
    }

    /// The direction of a move from one index to the next.
    static func direction(from first: Int, to second: Int) -> EastSouthDirection {
        second > first ? .towardFangliao : .towardHualien
    }

    /// Whole timetable result: "OK" or the issues joined by "; ".
    static func render(_ issues: [EastSouthIssue]) -> String {
        issues.isEmpty ? "OK" : issues.map(\.rendered).joined(separator: "; ")
    }
}

/// The interlocking and berth rules over a set of runs (decision 1510 §2).
enum EastSouthInterlockingValidator {
    /// One train's hold on one segment: from leaving one node to reaching
    /// the next.
    struct Occupancy: Sendable, Equatable {
        let order: Int
        let train: String
        let direction: EastSouthDirection
        let segment: Int
        let enterSec: Int
        let exitSec: Int
    }

    static func validate(runs: [EastSouthRun], topology: EastSouthTopology = .registry) -> [EastSouthIssue] {
        var issues: [EastSouthIssue] = []
        var wellFormed: [EastSouthRun] = []
        for run in runs {
            let own = structuralIssues(of: run, topology: topology)
            issues += own
            if own.isEmpty { wellFormed.append(run) }
        }
        issues += blockIssues(of: wellFormed, topology: topology)
        issues += sidingIssues(of: wellFormed, topology: topology)
        issues += capacityIssues(of: wellFormed, topology: topology)
        issues += throatIssues(of: wellFormed, topology: topology)
        return issues
    }

    /// Known consist and nodes, neighbouring nodes in one direction, times
    /// that never run backwards.
    static func structuralIssues(of run: EastSouthRun, topology: EastSouthTopology) -> [EastSouthIssue] {
        guard TaiwanEastSouthInterlockingRegistry.consist(id: run.consist) != nil else {
            return [EastSouthIssue(kind: .unknownConsist, detail: "\(run.train),\(run.consist)")]
        }
        guard run.stops.count >= 2 else {
            return [EastSouthIssue(kind: .tooFewStops, detail: run.train)]
        }
        var indices: [Int] = []
        for stop in run.stops {
            guard let node = topology.node(named: stop.node) else {
                return [EastSouthIssue(kind: .unknownNode, detail: "\(run.train),\(stop.node)")]
            }
            indices.append(node.index)
        }
        let step = indices[1] - indices[0]
        var issues: [EastSouthIssue] = []
        for position in 1..<indices.count where abs(step) != 1 || indices[position] - indices[position - 1] != step {
            issues.append(EastSouthIssue(
                kind: .nonAdjacentStops,
                detail: "\(run.train),\(run.stops[position - 1].node)-\(run.stops[position].node)"))
        }
        for (position, stop) in run.stops.enumerated() {
            let late = position > 0 && stop.arrSec < run.stops[position - 1].depSec
            if stop.depSec < stop.arrSec || late {
                issues.append(EastSouthIssue(kind: .timeRunsBackwards, detail: "\(run.train),\(stop.node)"))
            }
        }
        return issues
    }

    static func occupancies(of runs: [EastSouthRun], topology: EastSouthTopology) -> [Occupancy] {
        var result: [Occupancy] = []
        for run in runs {
            for position in 1..<run.stops.count {
                let previous = run.stops[position - 1]
                let next = run.stops[position]
                guard let first = topology.node(named: previous.node)?.index,
                      let second = topology.node(named: next.node)?.index else { continue }
                result.append(Occupancy(
                    order: result.count, train: run.train,
                    direction: EastSouthInterlockingMath.direction(from: first, to: second),
                    segment: min(first, second), enterSec: previous.depSec, exitSec: next.arrSec))
            }
        }
        return result
    }

    /// Opposing overlap on single track (`[enter, exit + clearance)`) and
    /// same-direction headway on any track, segment by segment.
    static func blockIssues(of runs: [EastSouthRun], topology: EastSouthTopology) -> [EastSouthIssue] {
        let clearance = TaiwanEastSouthInterlockingRegistry.opposingClearanceSec
        let headway = TaiwanEastSouthInterlockingRegistry.headwayBufferSec
        let all = occupancies(of: runs, topology: topology)
        var issues: [EastSouthIssue] = []
        for (index, segment) in topology.segments.enumerated() {
            let here = all.filter { $0.segment == index }
            let name = "\(segment.from)-\(segment.to)"
            for i in 0..<here.count {
                for j in (i + 1)..<max(i + 1, here.count) {
                    let a = here[i]
                    let b = here[j]
                    if a.direction != b.direction {
                        guard segment.kind == .singleTrack else { continue }
                        let overlaps = a.enterSec < b.exitSec + clearance && b.enterSec < a.exitSec + clearance
                        guard overlaps else { continue }
                        let overlap = min(a.exitSec, b.exitSec) + clearance - max(a.enterSec, b.enterSec)
                        let south = a.direction == .towardFangliao ? a : b
                        let north = a.direction == .towardFangliao ? b : a
                        issues.append(EastSouthIssue(
                            kind: .singleTrackOpposingOverlap,
                            detail: "\(name),\(south.train),\(north.train),overlap=\(overlap)"))
                    } else {
                        let aLeads = (a.enterSec, a.exitSec, a.order) < (b.enterSec, b.exitSec, b.order)
                        let leader = aLeads ? a : b
                        let follower = aLeads ? b : a
                        let gap = min(follower.enterSec - leader.enterSec, follower.exitSec - leader.exitSec)
                        guard gap < headway else { continue }
                        issues.append(EastSouthIssue(
                            kind: .sameDirectionHeadwayViolation,
                            detail: "\(name),\(leader.train),\(follower.train),gap=\(gap)"))
                    }
                }
            }
        }
        return issues
    }

    /// A consist on a side track must fit its effective length less the
    /// berth safety margin.
    static func sidingIssues(of runs: [EastSouthRun], topology: EastSouthTopology) -> [EastSouthIssue] {
        let margin = TaiwanEastSouthInterlockingRegistry.berthSafetyMarginMM
        var issues: [EastSouthIssue] = []
        for run in runs {
            guard let consist = TaiwanEastSouthInterlockingRegistry.consist(id: run.consist) else { continue }
            for stop in run.stops where stop.track == .siding {
                guard let node = topology.node(named: stop.node) else { continue }
                let need = consist.lengthMM + margin
                let have = node.sidingTracks > 0 ? node.sidingEffectiveLengthMM : 0
                if need > have {
                    issues.append(EastSouthIssue(
                        kind: .sidingLengthExceeded,
                        detail: "\(node.name),\(run.train),need=\(need),have=\(have)"))
                }
            }
        }
        return issues
    }

    /// Whether a run's last stop leaves an ended consist standing for good.
    static func standsForGood(_ run: EastSouthRun) -> Bool {
        run.isServiceEnded && !run.clearedToStabling
    }

    /// No more trains standing at a node at once than it has tracks. A
    /// stand is `[arr, dep)`, a pass `[arr, arr + 1)`, an ended consist
    /// that is not cleared `[arr, ∞)`.
    static func capacityIssues(of runs: [EastSouthRun], topology: EastSouthTopology) -> [EastSouthIssue] {
        var issues: [EastSouthIssue] = []
        for node in topology.nodes {
            var events: [(time: Int, delta: Int)] = []
            for run in runs {
                for (position, stop) in run.stops.enumerated() where stop.node == node.name {
                    let last = position == run.stops.count - 1
                    events.append((stop.arrSec, 1))
                    if last && standsForGood(run) { continue }
                    events.append((max(stop.depSec, stop.arrSec + 1), -1))
                }
            }
            events.sort { ($0.time, $0.delta) < ($1.time, $1.delta) }
            var count = 0
            for event in events {
                count += event.delta
                if count > node.totalTracks {
                    issues.append(EastSouthIssue(
                        kind: .stationCapacityExceeded,
                        detail: "\(node.name),at=\(event.time),trains=\(count),tracks=\(node.totalTracks)"))
                    break
                }
            }
        }
        return issues
    }

    /// The clearance point an ended consist at `node` must go to: its own,
    /// or the nearest terminal's (the lower index on a tie).
    static func clearanceTarget(for node: EastSouthNode, topology: EastSouthTopology) -> String {
        if node.isTerminalClearanceStation {
            return "\(node.clearanceTarget.rawValue)@\(node.name)"
        }
        let terminals = topology.nodes.filter { $0.isTerminalClearanceStation }
        guard let nearest = terminals.min(by: {
            (abs($0.index - node.index), $0.index) < (abs($1.index - node.index), $1.index)
        }) else { return "none" }
        return "\(nearest.clearanceTarget.rawValue)@\(nearest.name)"
    }

    /// An ended consist left on a track blocks a later arrival when the
    /// node is a terminal clearance station, or when the tracks left free
    /// are fewer than a meet needs.
    static func throatIssues(of runs: [EastSouthRun], topology: EastSouthTopology) -> [EastSouthIssue] {
        let minimum = TaiwanEastSouthInterlockingRegistry.minimumMeetTracks
        var issues: [EastSouthIssue] = []
        for (idleOrder, idle) in runs.enumerated() where standsForGood(idle) {
            guard let lastStop = idle.stops.last, let node = topology.node(named: lastStop.node) else { continue }
            let idleSince = lastStop.arrSec
            search: for (order, other) in runs.enumerated() where order != idleOrder {
                for stop in other.stops where stop.node == node.name && stop.arrSec >= idleSince {
                    let idleCount = runs.filter {
                        standsForGood($0) && $0.stops.last?.node == node.name && ($0.stops.last?.arrSec ?? Int.max) <= stop.arrSec
                    }.count
                    if node.isTerminalClearanceStation || node.totalTracks - idleCount < minimum {
                        issues.append(EastSouthIssue(
                            kind: .terminalThroatOccupiedByIdleTrain,
                            detail: "\(node.name),idle=\(idle.train),blocked=\(other.train),clearTo=\(clearanceTarget(for: node, topology: topology))"))
                        break search
                    }
                    break
                }
            }
        }
        return issues
    }
}

/// What a faster follower does behind a slower leader (decision 1510 §3).
enum EastSouthOvertakeDecision: String, Sendable, Equatable, Codable, CaseIterable {
    case noConflict
    case overtakeAt
    case followBehind
    case noSidingAvailable
    case invalidStartHeadway
    case invalidPath
}

struct EastSouthOvertakeResult: Sendable, Equatable, Codable {
    let decision: EastSouthOvertakeDecision
    let station: String?
    /// Overtake: seconds the leader waits; follow: seconds the follower
    /// is held back.
    let seconds: Int

    var rendered: String {
        switch decision {
        case .overtakeAt: "overtakeAt station=\(station ?? "none") hold=\(seconds)"
        case .followBehind, .noSidingAvailable: "\(decision.rawValue) delay=\(seconds)"
        case .noConflict, .invalidStartHeadway, .invalidPath: decision.rawValue
        }
    }
}

/// Priority overtakes on a path of neighbouring nodes.
enum EastSouthPriorityJudge {
    /// Arrival and departure at each node of the path, running free.
    static func freeSchedule(
        path: [EastSouthNode], departureSec: Int, tier: EastSouthTier, topology: EastSouthTopology
    ) -> (arr: [Int], dep: [Int]) {
        let dwell = TaiwanEastSouthInterlockingRegistry.stationDwellSec
        var arr = [departureSec]
        var dep = [departureSec]
        for position in 1..<path.count {
            let local = topology.segment(between: path[position - 1].index, and: path[position].index)?.localRunSec ?? 0
            let arrival = dep[position - 1] + EastSouthInterlockingMath.runSec(localRunSec: local, tier: tier)
            arr.append(arrival)
            dep.append(arrival + dwell)
        }
        return (arr, dep)
    }

    static func judge(_ scenario: EastSouthOvertakeScenario, topology: EastSouthTopology = .registry) -> EastSouthOvertakeResult {
        let nodes = scenario.path.compactMap { topology.node(named: $0) }
        let registry = TaiwanEastSouthInterlockingRegistry.self
        guard nodes.count == scenario.path.count, nodes.count >= 2,
              let leaderConsist = registry.consist(id: scenario.leader.consist),
              let followerConsist = registry.consist(id: scenario.follower.consist)
        else { return EastSouthOvertakeResult(decision: .invalidPath, station: nil, seconds: 0) }
        let step = nodes[1].index - nodes[0].index
        for position in 1..<nodes.count where abs(step) != 1 || nodes[position].index - nodes[position - 1].index != step {
            return EastSouthOvertakeResult(decision: .invalidPath, station: nil, seconds: 0)
        }
        let headway = registry.headwayBufferSec
        if scenario.follower.departureSec - scenario.leader.departureSec < headway {
            return EastSouthOvertakeResult(decision: .invalidStartHeadway, station: nil, seconds: 0)
        }
        let leader = freeSchedule(
            path: nodes, departureSec: scenario.leader.departureSec, tier: leaderConsist.tier, topology: topology)
        let follower = freeSchedule(
            path: nodes, departureSec: scenario.follower.departureSec, tier: followerConsist.tier, topology: topology)
        var conflict: Int?
        var followDelay = 0
        for position in 1..<nodes.count {
            let shortfall = leader.arr[position] + headway - follower.arr[position]
            if shortfall > 0 {
                if conflict == nil { conflict = position - 1 }
                followDelay = max(followDelay, shortfall)
            }
        }
        guard let block = conflict else {
            return EastSouthOvertakeResult(decision: .noConflict, station: nil, seconds: 0)
        }
        let leaderWeight = EastSouthInterlockingMath.weight(of: leaderConsist.tier)
        let followerWeight = EastSouthInterlockingMath.weight(of: followerConsist.tier)
        guard followerWeight > leaderWeight else {
            return EastSouthOvertakeResult(decision: .followBehind, station: nil, seconds: followDelay)
        }
        let need = leaderConsist.lengthMM + registry.berthSafetyMarginMM
        for position in stride(from: block, through: 0, by: -1) {
            let node = nodes[position]
            guard node.sidingTracks > 0, need <= node.sidingEffectiveLengthMM else { continue }
            let hold = follower.dep[position] + headway - leader.dep[position]
            return EastSouthOvertakeResult(decision: .overtakeAt, station: node.name, seconds: max(0, hold))
        }
        return EastSouthOvertakeResult(decision: .noSidingAvailable, station: nil, seconds: followDelay)
    }
}

/// Where a late meet goes (decision 1510 §3).
enum EastSouthMeetDecision: String, Sendable, Equatable, Codable, CaseIterable {
    case keepOriginalMeet
    case shiftMeetSouth
    case shiftMeetNorth
    case blockedNoPassingSiding
}

/// One candidate's outcome: no node there, a node that cannot host the
/// meet, or a weighted score.
enum EastSouthMeetCandidate: Sendable, Equatable, Codable {
    case absent
    case blocked
    case score(Int)

    var rendered: String {
        switch self {
        case .absent: "none"
        case .blocked: "blocked"
        case let .score(value): "\(value)"
        }
    }

    var value: Int? {
        if case let .score(value) = self { return value }
        return nil
    }
}

struct EastSouthMeetShiftResult: Sendable, Equatable, Codable {
    let decision: EastSouthMeetDecision
    let meetStation: String?
    let keep: EastSouthMeetCandidate
    let north: EastSouthMeetCandidate
    let south: EastSouthMeetCandidate

    var bestScore: Int? {
        switch decision {
        case .keepOriginalMeet: keep.value
        case .shiftMeetNorth: north.value
        case .shiftMeetSouth: south.value
        case .blockedNoPassingSiding: nil
        }
    }

    var rendered: String {
        let score = bestScore.map { "\($0)" } ?? "none"
        return "\(decision.rawValue) meet=\(meetStation ?? "none") score=\(score) keep=\(keep.rendered) north=\(north.rendered) south=\(south.rendered)"
    }
}

/// Weighted-delay scoring of keeping a meet or moving it one node.
enum EastSouthMeetShiftEvaluator {
    /// A train's plan and free (earliest) arrival at a candidate node.
    struct Timing: Sendable, Equatable {
        let plannedArrivalSec: Int
        let plannedDepartureSec: Int
        let freeArrivalSec: Int
    }

    /// The train's timing at the node `offset` away from the meet (−1
    /// north, 0, +1 south). Before the meet the plan is the meet arrival
    /// less running and dwell; after it, the free arrival skips any planned
    /// wait at the meet.
    static func timing(
        of train: EastSouthMeetTrain, tier: EastSouthTier, direction: EastSouthDirection,
        meetIndex: Int, offset: Int, topology: EastSouthTopology
    ) -> Timing {
        let dwell = TaiwanEastSouthInterlockingRegistry.stationDwellSec
        guard offset != 0 else {
            return Timing(
                plannedArrivalSec: train.plannedArrivalSec, plannedDepartureSec: train.plannedDepartureSec,
                freeArrivalSec: train.plannedArrivalSec)
        }
        let local = topology.segment(between: meetIndex, and: meetIndex + offset)?.localRunSec ?? 0
        let run = EastSouthInterlockingMath.runSec(localRunSec: local, tier: tier)
        let forward = direction == .towardFangliao ? 1 : -1
        if offset == -forward {
            let departure = train.plannedArrivalSec - run
            let arrival = departure - dwell
            return Timing(plannedArrivalSec: arrival, plannedDepartureSec: departure, freeArrivalSec: arrival)
        }
        let arrival = train.plannedDepartureSec + run
        return Timing(
            plannedArrivalSec: arrival, plannedDepartureSec: arrival + dwell,
            freeArrivalSec: train.plannedArrivalSec + dwell + run)
    }

    /// Whether the node can host the meet: two tracks, and the train that
    /// takes the side track (the lower weight; on a tie the shorter, then
    /// the one toward 花蓮) fits it with the berth margin. A double-track
    /// end with no side track holds each train on its own main track.
    static func canHostMeet(
        _ node: EastSouthNode, fangliao: EastSouthConsist, hualien: EastSouthConsist
    ) -> Bool {
        let registry = TaiwanEastSouthInterlockingRegistry.self
        guard node.totalTracks >= registry.minimumMeetTracks else { return false }
        guard node.sidingTracks > 0 else { return node.mainTracks >= registry.minimumMeetTracks }
        let fangliaoWeight = EastSouthInterlockingMath.weight(of: fangliao.tier)
        let hualienWeight = EastSouthInterlockingMath.weight(of: hualien.tier)
        let sidingTrain: EastSouthConsist
        if fangliaoWeight != hualienWeight {
            sidingTrain = fangliaoWeight < hualienWeight ? fangliao : hualien
        } else {
            sidingTrain = fangliao.lengthMM < hualien.lengthMM ? fangliao : hualien
        }
        return sidingTrain.lengthMM + registry.berthSafetyMarginMM <= node.sidingEffectiveLengthMM
    }

    static func evaluate(
        _ scenario: EastSouthMeetShiftScenario, delaySec: Int? = nil, topology: EastSouthTopology = .registry
    ) -> EastSouthMeetShiftResult {
        let registry = TaiwanEastSouthInterlockingRegistry.self
        guard let meet = topology.node(named: scenario.originalMeet),
              let fangliao = registry.consist(id: scenario.towardFangliao.consist),
              let hualien = registry.consist(id: scenario.towardHualien.consist)
        else {
            return EastSouthMeetShiftResult(
                decision: .blockedNoPassingSiding, meetStation: nil, keep: .absent, north: .absent, south: .absent)
        }
        let delay = delaySec ?? scenario.delaySec
        let fangliaoDelay = scenario.delayedTrain == .towardFangliao ? delay : 0
        let hualienDelay = scenario.delayedTrain == .towardHualien ? delay : 0
        let dwell = registry.stationDwellSec
        let clearance = registry.opposingClearanceSec
        let fangliaoWeight = EastSouthInterlockingMath.weight(of: fangliao.tier)
        let hualienWeight = EastSouthInterlockingMath.weight(of: hualien.tier)

        func candidate(_ offset: Int) -> EastSouthMeetCandidate {
            let index = meet.index + offset
            guard let node = topology.nodes.first(where: { $0.index == index }) else { return .absent }
            guard canHostMeet(node, fangliao: fangliao, hualien: hualien) else { return .blocked }
            let f = timing(
                of: scenario.towardFangliao, tier: fangliao.tier, direction: .towardFangliao,
                meetIndex: meet.index, offset: offset, topology: topology)
            let h = timing(
                of: scenario.towardHualien, tier: hualien.tier, direction: .towardHualien,
                meetIndex: meet.index, offset: offset, topology: topology)
            let fArrival = f.freeArrivalSec + fangliaoDelay
            let hArrival = h.freeArrivalSec + hualienDelay
            let fDeparture = max(f.plannedDepartureSec, fArrival + dwell, hArrival + clearance)
            let hDeparture = max(h.plannedDepartureSec, hArrival + dwell, fArrival + clearance)
            let penalty = offset == 0 ? 0 : registry.meetShiftPenaltyScore
            let score = fangliaoWeight * (fDeparture - f.plannedDepartureSec)
                + hualienWeight * (hDeparture - h.plannedDepartureSec) + penalty
            return .score(score)
        }

        let keep = candidate(0)
        let north = candidate(-1)
        let south = candidate(1)
        var decision = EastSouthMeetDecision.blockedNoPassingSiding
        var station: String?
        var best: Int?
        let options: [(EastSouthMeetDecision, EastSouthMeetCandidate, Int)] = [
            (.keepOriginalMeet, keep, 0), (.shiftMeetNorth, north, -1), (.shiftMeetSouth, south, 1),
        ]
        for (option, outcome, offset) in options {
            guard let value = outcome.value else { continue }
            if best == nil || value < best ?? 0 {
                best = value
                decision = option
                station = topology.nodes.first { $0.index == meet.index + offset }?.name
            }
        }
        return EastSouthMeetShiftResult(decision: decision, meetStation: station, keep: keep, north: north, south: south)
    }
}

/// The sixteen standard cases (decision 1510 §4).
enum EastSouthStandardCaseRunner {
    /// A timetable scenario's runs with a case's overrides applied.
    static func runs(of scenario: EastSouthTimetableScenario, case standard: EastSouthStandardCase) -> [EastSouthRun] {
        scenario.runs.enumerated().map { position, run in
            let shift = position == scenario.runs.count - 1 ? standard.timeShiftLastRunSec : 0
            let stops = run.stops.map {
                EastSouthStop(node: $0.node, arrSec: $0.arrSec + shift, depSec: $0.depSec + shift, track: $0.track)
            }
            return EastSouthRun(
                train: run.train, consist: run.consist, stops: stops, isServiceEnded: run.isServiceEnded,
                clearedToStabling: run.clearedToStabling || (standard.clearIdleTrains && run.isServiceEnded))
        }
    }

    static func output(of standard: EastSouthStandardCase, topology: EastSouthTopology = .registry) -> String {
        let registry = TaiwanEastSouthInterlockingRegistry.self
        if let scenario = registry.timetableScenarios.first(where: { $0.id == standard.scenario }) {
            let issues = EastSouthInterlockingValidator.validate(runs: runs(of: scenario, case: standard), topology: topology)
            return EastSouthInterlockingMath.render(issues)
        }
        if let scenario = registry.meetShiftScenarios.first(where: { $0.id == standard.scenario }) {
            return EastSouthMeetShiftEvaluator.evaluate(
                scenario, delaySec: standard.delaySecOverride, topology: topology).rendered
        }
        if let scenario = registry.overtakeScenarios.first(where: { $0.id == standard.scenario }) {
            return EastSouthPriorityJudge.judge(scenario, topology: topology).rendered
        }
        return "unknownScenario(\(standard.scenario))"
    }

    /// Each case's id, expected and actual output.
    static func results() -> [(id: String, expected: String, actual: String)] {
        TaiwanEastSouthInterlockingRegistry.standardCases.map { ($0.id, $0.expected, output(of: $0)) }
    }
}
