// MAP3D-VIADUCT-BARRIER-CATENARY-SPEC (decision 1530): the engine. Whole
// numbers only, so every platform gives the same answer:
//
// - ``VBCBarrierSelector`` picks each side's noise barrier from the line
//   class × sensitivity matrix, upgrades both sides to a full acoustic tube
//   on a fast high-speed line between hospitals or schools, caps a steel
//   truss at a low parapet and steps down under an airport height limit;
// - ``VBCHoodPlanner`` finds a tunnel portal's micro-pressure wave hood
//   from the design speed and tunnel length, one step shorter on ballast,
//   then steps it down until it stops short of a turnout throat and a
//   platform end, the turnout's clearance checked first;
// - ``VBCCatenaryPlanner`` refuses every mast on a third-rail line, picks
//   a cantilever mast for one track and a portal gantry for two to four,
//   takes the longest span of the ladder whose chord sagitta
//   `ceil(100 × L² / (8 × R))` cm stays within `maxStaggerDevCm`, and lays
//   the masts evenly, a dead-end anchor mast at each end of a neutral
//   section;
// - ``VBCStandardCaseRunner`` formats the sixteen standard cases word for
//   word.
//
// tools/map3d-preview/viaduct_barrier_catenary_audit.py holds the same
// formulas in Python.

import Foundation

/// The engine's version.
enum Map3DViaductBarrierCatenaryEngine {
    static let formulaVersion = "viaduct-barrier-catenary-v1"
}

// MARK: - Barriers

/// One side's barrier.
struct VBCBarrierSide: Sendable, Equatable, Codable {
    let type: VBCBarrierType
    let heightCm: Int
    /// Track centre to the barrier's inner face plus its outward hood, cm.
    let clearanceCm: Int
    /// `matrix` or `fullTube`, then `+steelTruss`, `+airportCap` for each
    /// cap that lowered it.
    let reason: String

    var formatted: String {
        "\(type.rawValue)@\(heightCm)cm/clr\(clearanceCm)/\(reason)"
    }
}

/// Both sides' barriers, or why the input was refused.
enum VBCBarrierResult: Sendable, Equatable {
    case placed(left: VBCBarrierSide, right: VBCBarrierSide)
    case invalid(String)

    var formatted: String {
        switch self {
        case let .placed(left, right): "barrier(L=\(left.formatted),R=\(right.formatted))"
        case let .invalid(why): "barrier(invalid,\(why))"
        }
    }
}

enum VBCBarrierSelector {
    private typealias Registry = Map3DViaductBarrierCatenaryRegistry

    static func select(lineClass: VBCLineClass, designSpeedKmh: Int, viaduct: VBCViaductInput) -> VBCBarrierResult {
        if let cap = viaduct.airportHeightCapCm, cap < 0 {
            return .invalid("cap=\(cap)")
        }
        guard let lineRule = Registry.lineClassRule(lineClass) else {
            return .invalid("lineClass=\(lineClass.rawValue)")
        }
        let fullTube = lineClass == .highSpeed
            && designSpeedKmh >= Registry.constant("fullTubeMinSpeedKmh")
            && viaduct.left == .hospitalSchoolDense
            && viaduct.right == .hospitalSchoolDense
        func side(_ sensitivity: VBCSensitivity) -> VBCBarrierSide {
            var type = fullTube ? VBCBarrierType.fullAcousticTube : Registry.matrixBarrier(lineClass, sensitivity)
            var reason = fullTube ? "fullTube" : "matrix"
            if viaduct.structure == .steelTrussBridge, rank(type) > rank(.lowParapet110cm) {
                type = .lowParapet110cm
                reason += "+steelTruss"
            }
            if let cap = viaduct.airportHeightCapCm, height(type) > cap {
                while height(type) > cap, let lower = stepDown(type) {
                    type = lower
                }
                reason += "+airportCap"
            }
            let extra = Registry.barrierRule(type)?.extraClearanceCm ?? 0
            return VBCBarrierSide(type: type, heightCm: height(type), clearanceCm: lineRule.deckClearanceCm + extra, reason: reason)
        }
        return .placed(left: side(viaduct.left), right: side(viaduct.right))
    }

    static func rank(_ type: VBCBarrierType) -> Int {
        Registry.barrierRule(type)?.rank ?? 0
    }

    static func height(_ type: VBCBarrierType) -> Int {
        Registry.barrierRule(type)?.heightCm ?? 0
    }

    /// The barrier one rank lower; nil below `none`.
    static func stepDown(_ type: VBCBarrierType) -> VBCBarrierType? {
        let below = rank(type) - 1
        return Registry.barrierRules.first { $0.rank == below }?.type
    }
}

// MARK: - Micro-pressure wave hoods

/// Why a hood is as long as it is.
enum VBCHoodReason: String, Sendable, Equatable, Codable, CaseIterable {
    /// No hood is wanted (too slow, too short, or ballast took it away).
    case notRequired
    /// The wanted hood fits.
    case fit
    /// Shortened (or refused) to keep a turnout throat's clearance.
    case turnoutThroat
    /// Shortened (or refused) to keep a platform end's clearance.
    case platformEnd
}

struct VBCHoodResult: Sendable, Equatable, Codable {
    /// From the speed and length table, m.
    let tableM: Int
    /// After the track bed's step, m.
    let wantM: Int
    /// What is built, m.
    let lengthM: Int
    let reason: VBCHoodReason

    var formatted: String {
        "hood(len=\(lengthM)m,table=\(tableM)m,want=\(wantM)m,why=\(reason.rawValue))"
    }
}

enum VBCHoodPlanner {
    private typealias Registry = Map3DViaductBarrierCatenaryRegistry

    /// The table's hood for a speed and a tunnel length, m.
    static func tableLength(designSpeedKmh: Int, tunnelLengthM: Int) -> Int {
        if designSpeedKmh <= Registry.constant("conventionalMaxKmh") { return 0 }
        for row in Registry.hoodRows where designSpeedKmh >= row.minSpeedKmh && tunnelLengthM >= row.minTunnelM {
            return row.hoodM
        }
        return 0
    }

    /// One rung lower on the hood ladder; 0 stays 0.
    static func stepDown(_ lengthM: Int) -> Int {
        let ladder = Registry.hoodLadderM
        guard let index = ladder.firstIndex(of: lengthM), index + 1 < ladder.count else { return 0 }
        return ladder[index + 1]
    }

    static func turnoutClear(_ lengthM: Int, _ tunnel: VBCTunnelInput) -> Bool {
        guard lengthM > 0, let distance = tunnel.turnoutThroatDistanceM else { return true }
        return lengthM + Registry.constant("hoodTurnoutClearM") <= distance
    }

    static func platformClear(_ lengthM: Int, _ tunnel: VBCTunnelInput) -> Bool {
        guard lengthM > 0, let distance = tunnel.platformEndDistanceM else { return true }
        return lengthM + Registry.constant("hoodPlatformClearM") <= distance
    }

    static func plan(designSpeedKmh: Int, tunnel: VBCTunnelInput) -> VBCHoodResult {
        let table = tableLength(designSpeedKmh: designSpeedKmh, tunnelLengthM: tunnel.tunnelLengthM)
        let want = tunnel.trackBed == .ballast ? stepDown(table) : table
        if want == 0 {
            return VBCHoodResult(tableM: table, wantM: 0, lengthM: 0, reason: .notRequired)
        }
        var length = 0
        for rung in Registry.hoodLadderM where rung <= want {
            if turnoutClear(rung, tunnel) && platformClear(rung, tunnel) {
                length = rung
                break
            }
        }
        let reason: VBCHoodReason
        if length == want {
            reason = .fit
        } else if !turnoutClear(want, tunnel) {
            reason = .turnoutThroat
        } else {
            reason = .platformEnd
        }
        return VBCHoodResult(tableM: table, wantM: want, lengthM: length, reason: reason)
    }
}

// MARK: - Catenary masts

/// What a stretch's masts are.
enum VBCMastKind: String, Sendable, Equatable, Codable, CaseIterable {
    /// One track: a single mast with a cantilever.
    case cantileverSingle
    /// Two to four tracks: a portal gantry across them, two posts.
    case portalGantry
    /// A third-rail line: no mast at all.
    case thirdRail
    /// Even the shortest span's sagitta passes `maxStaggerDevCm`.
    case radiusTooTight
    /// The input is out of range.
    case invalid
}

struct VBCCatenaryResult: Sendable, Equatable, Codable {
    let kind: VBCMastKind
    let spanM: Int
    let sagittaCm: Int
    /// Every mast (or gantry) position, m from the start, ascending.
    let mastPositionsM: [Int]
    /// Posts in the ground: one per cantilever mast, two per gantry.
    let posts: Int
    /// The dead-end anchor masts' positions.
    let anchorsM: [Int]
    /// For `radiusTooTight` the radius, for `invalid` what was wrong.
    let detail: String

    var formatted: String {
        switch kind {
        case .thirdRail:
            return "catenary(thirdRail,masts=0,posts=0,anchors=none)"
        case .radiusTooTight:
            return "catenary(radiusTooTight,\(detail),sag\(spanM)=\(sagittaCm)cm,masts=0)"
        case .invalid:
            return "catenary(invalid,\(detail))"
        case .cantileverSingle, .portalGantry:
            let anchors = anchorsM.isEmpty ? "none" : anchorsM.map { "\($0)m" }.joined(separator: "/")
            return "catenary(\(kind.rawValue),span=\(spanM)m,sag=\(sagittaCm)cm,masts=\(mastPositionsM.count),posts=\(posts),anchors=\(anchors))"
        }
    }
}

enum VBCCatenaryPlanner {
    private typealias Registry = Map3DViaductBarrierCatenaryRegistry

    /// The chord's sagitta at mid-span, cm, rounded up:
    /// `ceil(cmPerMetre × L² / (sagittaDivisor × R))`; 0 on straight track.
    static func sagittaCm(spanM: Int, radiusM: Int) -> Int {
        guard radiusM > 0 else { return 0 }
        let numerator = Registry.constant("cmPerMetre") * spanM * spanM
        let denominator = Registry.constant("sagittaDivisor") * radiusM
        return (numerator + denominator - 1) / denominator
    }

    /// The spans a line class may use, longest first.
    static func ladder(for lineClass: VBCLineClass) -> [Int] {
        let base = Registry.lineClassRule(lineClass)?.baseSpanM ?? 0
        return Registry.spanLadderM.filter { $0 <= base }
    }

    /// The longest usable span on a radius; nil when none keeps the
    /// sagitta within `maxStaggerDevCm`.
    static func span(for lineClass: VBCLineClass, radiusM: Int) -> Int? {
        let limit = Registry.constant("maxStaggerDevCm")
        return ladder(for: lineClass).first { sagittaCm(spanM: $0, radiusM: radiusM) <= limit }
    }

    /// Masts evenly from the start of each piece the neutral section's ends
    /// cut the stretch into, and one at each piece's end.
    static func positions(sectionLengthM: Int, spanM: Int, neutral: VBCNeutralSection?) -> [Int] {
        var breaks = [0]
        if let neutral {
            breaks += [neutral.startM, neutral.endM]
        }
        breaks.append(sectionLengthM)
        var result: [Int] = []
        for (from, to) in zip(breaks, breaks.dropFirst()) where to > from {
            var at = from
            while at < to {
                if result.last != at { result.append(at) }
                at += spanM
            }
            if result.last != to { result.append(to) }
        }
        return result
    }

    static func plan(
        lineClass: VBCLineClass, traction: VBCTraction, tracks: Int, radiusM: Int,
        sectionLengthM: Int, neutral: VBCNeutralSection?
    ) -> VBCCatenaryResult {
        func refused(_ kind: VBCMastKind, span: Int = 0, sagitta: Int = 0, _ detail: String) -> VBCCatenaryResult {
            VBCCatenaryResult(kind: kind, spanM: span, sagittaCm: sagitta, mastPositionsM: [], posts: 0, anchorsM: [], detail: detail)
        }
        // A third rail comes first: whatever else the input says, no mast.
        if traction == .thirdRail {
            return refused(.thirdRail, "")
        }
        if tracks < 1 || tracks > Registry.constant("maxTracks") {
            return refused(.invalid, "tracks=\(tracks)")
        }
        if radiusM < 0 {
            return refused(.invalid, "R=\(radiusM)")
        }
        if sectionLengthM <= 0 {
            return refused(.invalid, "section=\(sectionLengthM)")
        }
        if let neutral, !(0 <= neutral.startM && neutral.startM < neutral.endM && neutral.endM <= sectionLengthM) {
            return refused(.invalid, "neutral=\(neutral.startM)-\(neutral.endM)")
        }
        guard let span = span(for: lineClass, radiusM: radiusM) else {
            let shortest = ladder(for: lineClass).last ?? 0
            return refused(.radiusTooTight, span: shortest, sagitta: sagittaCm(spanM: shortest, radiusM: radiusM), "R=\(radiusM)m")
        }
        let kind: VBCMastKind = tracks >= Registry.constant("portalMinTracks") ? .portalGantry : .cantileverSingle
        let masts = positions(sectionLengthM: sectionLengthM, spanM: span, neutral: neutral)
        let anchors = neutral.map { [$0.startM, $0.endM] } ?? []
        return VBCCatenaryResult(
            kind: kind, spanM: span, sagittaCm: sagittaCm(spanM: span, radiusM: radiusM), mastPositionsM: masts,
            posts: masts.count * (kind == .portalGantry ? 2 : 1), anchorsM: anchors, detail: "")
    }
}

// MARK: - Standard cases

struct VBCCaseResult: Sendable, Equatable {
    let id: String
    let expected: String
    let actual: String

    var matches: Bool { expected == actual }
}

enum VBCStandardCaseRunner {
    private typealias Registry = Map3DViaductBarrierCatenaryRegistry

    /// One scenario with a case's overrides, formatted as
    /// `barrier(…) ; hood(…) ; catenary(…)`.
    static func output(_ scenario: VBCScenario, _ standardCase: VBCStandardCase) -> String {
        let speed = standardCase.speedOverrideKmh ?? scenario.designSpeedKmh
        let radius = standardCase.radiusOverrideM ?? scenario.curveRadiusM
        let barrier: String
        if let viaduct = scenario.viaduct {
            let input = VBCViaductInput(
                structure: viaduct.structure, left: viaduct.left, right: viaduct.right,
                airportHeightCapCm: standardCase.heightCapOverrideCm ?? viaduct.airportHeightCapCm)
            barrier = VBCBarrierSelector.select(lineClass: scenario.lineClass, designSpeedKmh: speed, viaduct: input).formatted
        } else {
            barrier = "barrier(n/a)"
        }
        let hood: String
        if let tunnel = scenario.tunnel {
            let input = VBCTunnelInput(
                tunnelLengthM: tunnel.tunnelLengthM, trackBed: tunnel.trackBed,
                turnoutThroatDistanceM: standardCase.turnoutOverrideM ?? tunnel.turnoutThroatDistanceM,
                platformEndDistanceM: tunnel.platformEndDistanceM)
            hood = VBCHoodPlanner.plan(designSpeedKmh: speed, tunnel: input).formatted
        } else {
            hood = "hood(n/a)"
        }
        let catenary = VBCCatenaryPlanner.plan(
            lineClass: scenario.lineClass, traction: scenario.traction, tracks: scenario.tracks, radiusM: radius,
            sectionLengthM: scenario.sectionLengthM, neutral: scenario.neutralSection).formatted
        return "\(barrier) ; \(hood) ; \(catenary)"
    }

    static func run(_ standardCase: VBCStandardCase) -> VBCCaseResult {
        guard let scenario = Registry.scenario(standardCase.scenario) else {
            return VBCCaseResult(id: standardCase.id, expected: standardCase.expected, actual: "unknownScenario(\(standardCase.scenario))")
        }
        return VBCCaseResult(id: standardCase.id, expected: standardCase.expected, actual: output(scenario, standardCase))
    }

    static func runAll() -> [VBCCaseResult] {
        Registry.standardCases.map(run)
    }

    /// Whether every standard case gives its expected output.
    static var allMatch: Bool {
        runAll().allSatisfy(\.matches)
    }
}
