import Foundation

// Decision 1509 (MAP3D-COAST-UNDERPASS-ELEVATION-CONTRACT): the integer
// rules over `Map3DCoastUnderpassRegistry`. Every function is pure and
// takes whole millimetres and permille, so the Python checker
// (`tools/map3d-preview/coast_underpass_elevation_audit.py`) recomputes the
// same digest lines character for character.

// MARK: - Results

/// What can be wrong with a coast water sample.
enum Map3DCoastDatumIssue: String, Sendable, Equatable, Codable, CaseIterable {
    case emptyShore
}

/// A water sample put on the datum.
struct Map3DCoastDatumResult: Sendable, Equatable, Codable {
    let levelMM: Int
    let faultCornersDropped: Int
    let clampedToSea: Bool
    let tideSnapped: Bool
    let issues: [Map3DCoastDatumIssue]
}

/// What can be wrong with an underpass, in the order they are reported.
enum Map3DUnderpassIssue: String, Sendable, Equatable, Codable, CaseIterable {
    case invalidGeometry
    case clearanceConflict
    case floodRiskUnprotected
    case freeboardViolation
    case rampTooSteep
}

/// An underpass checked.
struct Map3DUnderpassResult: Sendable, Equatable, Codable {
    let headroomMM: Int
    let requiredStackMM: Int
    /// Local water plus the tide band; `nil` when no water is near.
    let floodLineMM: Int?
    let steepestRampPermille: Int
    let issues: [Map3DUnderpassIssue]
}

/// How a pier keeps off a carriageway, most preferred first.
enum Map3DPierAvoidanceStrategy: String, Sendable, Equatable, Codable, CaseIterable {
    case keepInPlace
    case slideAlongSpan
    case hammerheadAside
    case portalFrame
    case collisionBlocked
}

/// A pier's way off the carriageway.
struct Map3DPierAvoidanceResult: Sendable, Equatable, Codable {
    let intrusionMM: Int
    let strategy: Map3DPierAvoidanceStrategy
    let slideMM: Int
    let offsetMM: Int
    let portalSpanMM: Int
}

/// Whether two piers stand as one.
enum Map3DPierMergeVerdict: String, Sendable, Equatable, Codable, CaseIterable {
    case merge
    case tooClose
    case tooFar
    case notParallel
    /// A railway's pier and a road's are never one pier.
    case railwayAndRoadMergeForbidden
    /// Two railway piers: decision 1417's `Map3DViaducts` rules decide.
    case railwayPairDeferredToDecision1417
}

/// What can be wrong with a row of the handoff index, in the order a row's
/// issues are reported.
enum Map3DTerminalHandoffIssue: String, Sendable, Equatable, Codable, CaseIterable {
    case duplicateHandoffKey
    case invalidLength
    case invalidThroatLockGroup
    case turnbackOnUnidirectionalTrack
    case deadEndWithoutTurnback
    case trainTooLongForPlatform
    case insufficientOverrunMargin
}

/// One issue found in the index, with the row's key.
struct Map3DTerminalHandoffFinding: Sendable, Equatable, Codable {
    let issue: Map3DTerminalHandoffIssue
    let key: Map3DTerminalHandoffKey
}

/// The answer to a lookup.
enum Map3DTerminalHandoffLookup: Sendable, Equatable {
    case found(Map3DTerminalHandoffEntry)
    case missing
    case rejected(Map3DTerminalHandoffIssue)
}

/// The handoff index: one dictionary from the composite key to its row, so
/// a lookup is one hash, O(1); `sortedKeys` gives a deterministic order.
struct Map3DTerminalHandoffIndex: Sendable, Equatable {
    private(set) var rows: [Map3DTerminalHandoffKey: Map3DTerminalHandoffEntry] = [:]

    var count: Int { rows.count }
    var sortedKeys: [Map3DTerminalHandoffKey] { rows.keys.sorted() }

    /// Builds the index from `entries` in order; a key already there keeps
    /// its first row and the later one is a `duplicateHandoffKey` finding.
    static func build(_ entries: [Map3DTerminalHandoffEntry]) -> (index: Map3DTerminalHandoffIndex, findings: [Map3DTerminalHandoffFinding]) {
        var index = Map3DTerminalHandoffIndex()
        var findings: [Map3DTerminalHandoffFinding] = []
        for entry in entries {
            if index.rows[entry.key] != nil {
                findings.append(Map3DTerminalHandoffFinding(issue: .duplicateHandoffKey, key: entry.key))
                continue
            }
            index.rows[entry.key] = entry
            for issue in Map3DCoastUnderpassEngine.rowIssues(entry) {
                findings.append(Map3DTerminalHandoffFinding(issue: issue, key: entry.key))
            }
        }
        return (index, findings)
    }

    /// The row of `key` for a train `trainLengthMM` long: rejected when the
    /// train is longer than the platform's effective length.
    func lookupTerminalHandoff(_ key: Map3DTerminalHandoffKey, trainLengthMM: Int) -> Map3DTerminalHandoffLookup {
        guard let entry = rows[key] else { return .missing }
        if trainLengthMM > entry.effectiveLengthMM { return .rejected(.trainTooLongForPlatform) }
        return .found(entry)
    }
}

// MARK: - Engine

enum Map3DCoastUnderpassEngine {
    typealias R = Map3DCoastUnderpassRegistry

    /// `a / b` rounded up, for `a >= 0`, `b > 0` (exactMath).
    static func ceilDiv(_ a: Int, _ b: Int) -> Int {
        (a + b - 1) / b
    }

    // MARK: 1. Coast datum and underpasses

    /// Decision 1057's level water on the sea datum. Open water at or below
    /// the tide band is the sea itself (0 mm). A closed lake takes its
    /// lowest shore corner, leaving out corners more than
    /// `shoreFaultThresholdMM` below the shore's lower median (holes in the
    /// elevation data), and never lies below the sea datum.
    static func coastalDatum(_ sample: Map3DCoastWaterSample) -> Map3DCoastDatumResult {
        switch sample.kind {
        case .openSea, .tidalEstuary, .river:
            let snapped = sample.rawLevelMM <= R.seaDatumMM + R.tideBandMM
            return Map3DCoastDatumResult(levelMM: snapped ? R.seaDatumMM : sample.rawLevelMM, faultCornersDropped: 0,
                                         clampedToSea: false, tideSnapped: snapped, issues: [])
        case .closedLake:
            guard !sample.shoreCornersMM.isEmpty else {
                return Map3DCoastDatumResult(levelMM: R.seaDatumMM, faultCornersDropped: 0, clampedToSea: false, tideSnapped: false,
                                             issues: [.emptyShore])
            }
            let sorted = sample.shoreCornersMM.sorted()
            let median = sorted[(sorted.count - 1) / 2]
            let kept = sorted.filter { median - $0 <= R.shoreFaultThresholdMM }
            let lowest = kept[0]
            let clamped = lowest < R.seaDatumMM
            return Map3DCoastDatumResult(levelMM: clamped ? R.seaDatumMM : lowest, faultCornersDropped: sorted.count - kept.count,
                                         clampedToSea: clamped, tideSnapped: false, issues: [])
        }
    }

    /// The vertical clearance a road class needs.
    static func clearanceMM(_ roadClass: Map3DUnderpassRoadClass) -> Int {
        switch roadClass {
        case .arterial: R.arterialClearanceMM
        case .urban: R.urbanClearanceMM
        case .light: R.lightClearanceMM
        }
    }

    /// The steepest approach grade a road class may have.
    static func rampLimitPermille(_ roadClass: Map3DUnderpassRoadClass) -> Int {
        roadClass == .light ? R.maxLightRampPermille : R.maxMotorRampPermille
    }

    /// Pavement, clearance and deck slab: how far the overhead top must
    /// stand above the floor (exactMath).
    static func requiredStackMM(_ roadClass: Map3DUnderpassRoadClass) -> Int {
        R.pavementMM + clearanceMM(roadClass) + R.deckSlabMM
    }

    /// Checks an underpass: its headroom under the deck slab, its approach
    /// grades (rounded up, so a grade over the limit by any part of a
    /// permille is caught) and, where water is near, that a floor below
    /// the water plus the tide band has a flood gate and pump whose crest
    /// clears the water by the tide band and the coastal freeboard.
    static func validateUnderpass(_ input: Map3DUnderpassInput) -> Map3DUnderpassResult {
        var issues: [Map3DUnderpassIssue] = []
        let headroom = input.overheadTopMM - R.deckSlabMM - (input.floorMM + R.pavementMM)
        let stack = requiredStackMM(input.roadClass)
        var steepest = 0
        var badRamp = input.ramps.isEmpty
        for ramp in input.ramps {
            guard ramp.runMM > 0, ramp.dropMM >= 0 else {
                badRamp = true
                continue
            }
            steepest = max(steepest, ceilDiv(ramp.dropMM * 1_000, ramp.runMM))
        }
        if badRamp { issues.append(.invalidGeometry) }
        if headroom < clearanceMM(input.roadClass) { issues.append(.clearanceConflict) }
        var floodLine: Int?
        if let water = input.localWaterLevelMM {
            let line = water + R.tideBandMM
            floodLine = line
            if input.floorMM < line {
                if !input.hasFloodGateAndPump {
                    issues.append(.floodRiskUnprotected)
                } else if input.floodGateCrestMM < line + R.coastalFreeboardMM {
                    issues.append(.freeboardViolation)
                }
            }
        }
        if steepest > rampLimitPermille(input.roadClass) { issues.append(.rampTooSteep) }
        return Map3DUnderpassResult(headroomMM: headroom, requiredStackMM: stack, floodLineMM: floodLine,
                                    steepestRampPermille: steepest, issues: issues)
    }

    // MARK: 2. Piers

    /// How far the pier's foot, widened by the carriageway clearance, runs
    /// into the carriageway across the line; 0 when it is clear.
    static func intrusionMM(_ input: Map3DPierAvoidanceInput) -> Int {
        let reach = input.footHalfAcrossMM + R.carriagewayClearanceMM
        return max(0, min(reach, input.roadRightMM) - max(-reach, input.roadLeftMM))
    }

    /// Decision 1052's order: keep the pier where it stands; slide it along
    /// the line in whole slide steps up to `maxSlidePermille` of a span;
    /// stand it beside the road within `hammerheadReachMM` of the line's
    /// middle under a widened cap (the nearer side; left on a tie); a
    /// portal frame with a leg beyond each edge within `portalHalfReachMM`;
    /// otherwise blocked, which the scene must not draw over the road.
    static func classifyPier(_ input: Map3DPierAvoidanceInput) -> Map3DPierAvoidanceResult {
        let intrusion = intrusionMM(input)
        guard input.roadLeftMM < input.roadRightMM, input.footHalfAcrossMM > 0, input.spanMM > 0 else {
            return Map3DPierAvoidanceResult(intrusionMM: intrusion, strategy: .collisionBlocked, slideMM: 0, offsetMM: 0, portalSpanMM: 0)
        }
        if intrusion == 0 {
            return Map3DPierAvoidanceResult(intrusionMM: 0, strategy: .keepInPlace, slideMM: 0, offsetMM: 0, portalSpanMM: 0)
        }
        if let need = input.alongClearSlideMM, need >= 0 {
            let slide = ceilDiv(need, R.slideStepMM) * R.slideStepMM
            if slide * 1_000 <= input.spanMM * R.maxSlidePermille {
                return Map3DPierAvoidanceResult(intrusionMM: intrusion, strategy: .slideAlongSpan, slideMM: slide, offsetMM: 0, portalSpanMM: 0)
            }
        }
        let leftSpot = input.roadLeftMM - R.carriagewayClearanceMM - input.footHalfAcrossMM
        let rightSpot = input.roadRightMM + R.carriagewayClearanceMM + input.footHalfAcrossMM
        let candidates = [leftSpot, rightSpot].map(abs).filter { $0 <= R.hammerheadReachMM }
        if let offset = candidates.min() {
            return Map3DPierAvoidanceResult(intrusionMM: intrusion, strategy: .hammerheadAside, slideMM: 0, offsetMM: offset, portalSpanMM: 0)
        }
        let leftLeg = input.roadLeftMM - R.carriagewayClearanceMM - R.portalLegHalfMM
        let rightLeg = input.roadRightMM + R.carriagewayClearanceMM + R.portalLegHalfMM
        if -leftLeg <= R.portalHalfReachMM, rightLeg <= R.portalHalfReachMM {
            return Map3DPierAvoidanceResult(intrusionMM: intrusion, strategy: .portalFrame, slideMM: 0, offsetMM: 0,
                                            portalSpanMM: rightLeg - leftLeg)
        }
        return Map3DPierAvoidanceResult(intrusionMM: intrusion, strategy: .collisionBlocked, slideMM: 0, offsetMM: 0, portalSpanMM: 0)
    }

    /// Whether two piers stand as one: never a railway's with a road's;
    /// two road piers when they stand `mergeWindowMinMM ... mergeWindowMaxMM`
    /// apart and run at least `mergeParallelPermille` parallel.
    static func mergeVerdict(_ input: Map3DPierMergeInput) -> Map3DPierMergeVerdict {
        if input.firstOwner != input.secondOwner { return .railwayAndRoadMergeForbidden }
        if input.firstOwner == .railway { return .railwayPairDeferredToDecision1417 }
        if input.lateralSpacingMM < R.mergeWindowMinMM { return .tooClose }
        if input.lateralSpacingMM > R.mergeWindowMaxMM { return .tooFar }
        if input.parallelPermille < R.mergeParallelPermille { return .notParallel }
        return .merge
    }

    // MARK: 3. Terminal handoff index

    /// A row's own issues (not duplicates), in `Map3DTerminalHandoffIssue`'s order.
    static func rowIssues(_ entry: Map3DTerminalHandoffEntry) -> [Map3DTerminalHandoffIssue] {
        var issues: [Map3DTerminalHandoffIssue] = []
        if entry.effectiveLengthMM <= 0 || entry.plannedConsistLengthMM <= 0 || entry.overrunMarginMM < 0 { issues.append(.invalidLength) }
        if entry.throatLockGroupID <= 0 { issues.append(.invalidThroatLockGroup) }
        if entry.supportsBidirectionalTurnback && !entry.isBidirectionalTrack { issues.append(.turnbackOnUnidirectionalTrack) }
        if entry.trackKind == .deadEndTerminus && !entry.supportsBidirectionalTurnback { issues.append(.deadEndWithoutTurnback) }
        if entry.plannedConsistLengthMM > entry.effectiveLengthMM { issues.append(.trainTooLongForPlatform) }
        let margin = entry.trackKind == .deadEndTerminus ? R.deadEndOverrunMarginMM : R.throughOverrunMarginMM
        if entry.overrunMarginMM < margin { issues.append(.insufficientOverrunMargin) }
        return issues
    }

    /// Every finding of an index built from `entries`; empty when it is clean.
    static func validateTerminalIndex(_ entries: [Map3DTerminalHandoffEntry]) -> [Map3DTerminalHandoffFinding] {
        Map3DTerminalHandoffIndex.build(entries).findings
    }

    // MARK: 4. Standard cases

    /// The digest line of a standard case, as the checker writes it.
    static func digest(_ standard: Map3DCoastUnderpassCase) -> String {
        let id = standard.id
        switch standard.input {
        case .coastDatum(let sample):
            let r = coastalDatum(sample)
            return "\(id)|coastDatum|levelMM=\(r.levelMM)|faultCornersDropped=\(r.faultCornersDropped)|clampedToSea=\(r.clampedToSea)"
                + "|tideSnapped=\(r.tideSnapped)|issues=\(joined(r.issues.map(\.rawValue)))"
        case .underpass(let input):
            let r = validateUnderpass(input)
            return "\(id)|underpass|headroomMM=\(r.headroomMM)|requiredStackMM=\(r.requiredStackMM)"
                + "|floodLineMM=\(r.floodLineMM.map(String.init) ?? "none")|steepestRampPermille=\(r.steepestRampPermille)"
                + "|issues=\(joined(r.issues.map(\.rawValue)))"
        case .pierAvoidance(let input):
            let r = classifyPier(input)
            return "\(id)|pierAvoidance|intrusionMM=\(r.intrusionMM)|strategy=\(r.strategy.rawValue)|slideMM=\(r.slideMM)"
                + "|offsetMM=\(r.offsetMM)|portalSpanMM=\(r.portalSpanMM)"
        case .pierMerge(let input):
            return "\(id)|pierMerge|verdict=\(mergeVerdict(input).rawValue)|spacingMM=\(input.lateralSpacingMM)"
                + "|parallelPermille=\(input.parallelPermille)"
        case .terminalIndex(let input):
            let built = Map3DTerminalHandoffIndex.build(input.entries)
            let issues = joined(built.findings.map { "\($0.issue.rawValue)@\($0.key.label)" })
            let lookup: String
            switch built.index.lookupTerminalHandoff(input.lookupKey, trainLengthMM: input.lookupTrainLengthMM) {
            case .missing:
                lookup = "missing"
            case .rejected(let issue):
                lookup = "rejected/\(issue.rawValue)"
            case .found(let e):
                lookup = "\(e.trackKind.rawValue)/turnback=\(e.supportsBidirectionalTurnback)/lock=\(e.throatLockGroupID)"
                    + "/effectiveMM=\(e.effectiveLengthMM)/overrunMM=\(e.overrunMarginMM)"
            }
            return "\(id)|terminalIndex|entries=\(built.index.count)|issues=\(issues)|lookup=\(lookup)"
        }
    }

    /// The ids of the standard cases whose digest is not their expected line.
    static func mismatchedCases(_ cases: [Map3DCoastUnderpassCase] = R.cases) -> [String] {
        cases.filter { digest($0) != $0.expected }.map(\.id)
    }

    private static func joined(_ parts: [String]) -> String {
        parts.isEmpty ? "none" : parts.joined(separator: "+")
    }
}
