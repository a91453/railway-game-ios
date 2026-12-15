import Foundation

// Decision 1577's rules over `BlueprintMultilineDraftSpec`'s tables:
//
// - the cost of a blueprint, or of one phase of it: track on the elevation
//   ladder times the water crossing times the track count, land, demolished
//   buildings, stations and crossovers, a segment two lines share paid once;
// - the checks a blueprint must pass before anything is built: duplicate
//   stations or lines, unknown or repeated stations, segment counts and
//   lengths, crossings on the wrong tier, crossovers on single track, illegal
//   gauges, gauge, power or build mixed on a shared segment, stations no
//   line serves, groups of stations that touch neither each other nor the
//   network already built;
// - the atomic commit gate: all of the selection or none of it, never
//   spending into the reserve buffer, cash before credit, and an undo that
//   gives back exactly what was spent with no fee;
// - the ridership and payback estimate, with its warnings;
// - the sixteen standard cases and the canonical text, which
//   `blueprint_multiline_draft_audit.py --check` recomputes from its own
//   tables and pins to the same 64-bit FNV-1a digest.
//
// Pure functions of their arguments, integers only, no shared state.

/// Why the gate will not build the selection.
public enum BlueprintMultilineDraftIssue: Equatable, Hashable, Sendable {
    case duplicateStation(String)
    case duplicateLine(String)
    case illegalGauge(line: String, gaugeMm: Int)
    case tooFewStations(line: String)
    case segmentCount(line: String)
    case unknownStation(line: String, station: String)
    case repeatStation(line: String, station: String)
    case segmentLength(line: String, segment: Int)
    case waterTier(line: String, segment: Int)
    case crossoverSegment(line: String, segment: Int)
    case crossoverSingle(line: String, segment: Int)
    case gaugeMix(pair: String)
    case powerMix(pair: String)
    case sharedSegment(pair: String)
    case isolatedStation(String)
    case unanchored(firstStation: String)
    case emptySelection
    case insufficientFunds(shortfallCredits: Int)
    case reserveBreached(shortfallCredits: Int)

    /// The issue as the audit writes it.
    public var code: String {
        switch self {
        case let .duplicateStation(id): "duplicateStation:" + id
        case let .duplicateLine(id): "duplicateLine:" + id
        case let .illegalGauge(line, gaugeMm): "illegalGauge:" + line + ":" + String(gaugeMm)
        case let .tooFewStations(line): "tooFewStations:" + line
        case let .segmentCount(line): "segmentCount:" + line
        case let .unknownStation(line, station): "unknownStation:" + line + ":" + station
        case let .repeatStation(line, station): "repeatStation:" + line + ":" + station
        case let .segmentLength(line, segment): "segmentLength:" + line + "#" + String(segment)
        case let .waterTier(line, segment): "waterTier:" + line + "#" + String(segment)
        case let .crossoverSegment(line, segment): "crossoverSegment:" + line + "#" + String(segment)
        case let .crossoverSingle(line, segment): "crossoverSingle:" + line + "#" + String(segment)
        case let .gaugeMix(pair): "gaugeMix:" + pair
        case let .powerMix(pair): "powerMix:" + pair
        case let .sharedSegment(pair): "sharedSegment:" + pair
        case let .isolatedStation(id): "isolatedStation:" + id
        case let .unanchored(first): "unanchored:" + first
        case .emptySelection: "emptySelection"
        case let .insufficientFunds(shortfall): "insufficientFunds:" + String(shortfall)
        case let .reserveBreached(shortfall): "reserveBreached:" + String(shortfall)
        }
    }
}

/// A warning the gate shows without blocking.
public enum BlueprintMultilineDraftWarning: Equatable, Hashable, Sendable {
    /// The commit draws this much on the credit line.
    case drawsCredit(Int)
    /// The upkeep a day is at least the fares a day.
    case operatingLoss
    /// The cost takes longer than `slowPaybackDays` to earn back.
    case slowPayback(days: Int)

    public var code: String {
        switch self {
        case let .drawsCredit(credits): "drawsCredit:" + String(credits)
        case .operatingLoss: "operatingLoss"
        case let .slowPayback(days): "slowPayback:" + String(days)
        }
    }
}

/// What a selection costs, by part.
public struct BlueprintMultilineDraftCost: Equatable, Sendable {
    public let lineIDs: [String]
    public let trackCredits: Int
    public let landCredits: Int
    public let buildingCredits: Int
    public let stationCredits: Int
    public let stationCount: Int
    public let crossoverCredits: Int
    public let crossoverCount: Int

    public var totalCredits: Int {
        trackCredits + landCredits + buildingCredits + stationCredits + crossoverCredits
    }
}

/// The riders, fares, upkeep and payback a selection is expected to bring.
public struct BlueprintMultilineDraftEstimate: Equatable, Sendable {
    public let ridersPerDay: Int
    public let routeMeters: Int
    public let tripMeters: Int
    public let fareCredits: Int
    public let revenueCreditsPerDay: Int
    public let upkeepCreditsPerDay: Int
    public var netCreditsPerDay: Int { revenueCreditsPerDay - upkeepCreditsPerDay }
    /// Days to earn back the cost; `nil` when the line loses money a day.
    public let paybackDays: Int?
    public let warnings: [BlueprintMultilineDraftWarning]
}

/// What an approved commit did, enough to undo it.
public struct BlueprintMultilineDraftReceipt: Equatable, Sendable {
    public let selection: BlueprintMultilineDraftSelection
    public let lineIDs: [String]
    public let chargedCredits: Int
    public let cashSpentCredits: Int
    public let creditDrawnCredits: Int
    public let before: BlueprintMultilineDraftLedger
    public let after: BlueprintMultilineDraftLedger
}

/// The gate's answer: blocked with every reason, or approved with a
/// receipt. A blocked answer leaves the ledger as it was.
public struct BlueprintMultilineDraftVerdict: Equatable, Sendable {
    public let blockers: [BlueprintMultilineDraftIssue]
    public let cost: BlueprintMultilineDraftCost
    public let estimate: BlueprintMultilineDraftEstimate
    public let ledgerAfter: BlueprintMultilineDraftLedger
    public let warnings: [BlueprintMultilineDraftWarning]
    public let receipt: BlueprintMultilineDraftReceipt?

    public var isApproved: Bool { blockers.isEmpty }

    /// `["approved"]`, or the blockers' codes.
    public var codes: [String] {
        blockers.isEmpty ? ["approved"] : blockers.map { item in item.code }
    }
}

/// What an undo leaves.
public enum BlueprintMultilineDraftUndoOutcome: Equatable, Sendable {
    /// The ledger as it was before the commit; nothing is charged.
    case restored(BlueprintMultilineDraftLedger)
    /// The ledger moved since the commit; nothing is changed.
    case stale
}

/// One standard case, its value and its category.
public struct BlueprintMultilineDraftStandardCase: Equatable, Sendable {
    public let name: String
    public let value: Int
    public let category: BlueprintMultilineDraftFactCategory
}

/// Decision 1577's rules.
public enum BlueprintMultilineDraftEngine {
    /// The canonical text's FNV-1a 64; the audit pins the same value.
    public static let canonicalDigest: UInt64 = 0x2168_CBC7_F90C_1845

    // MARK: - Arithmetic

    /// `numerator / denominator`, half up; both non-negative.
    public static func roundDiv(_ numerator: Int, _ denominator: Int) -> Int {
        (numerator + denominator / 2) / denominator
    }

    /// `numerator / denominator`, rounded up; both non-negative.
    public static func ceilDiv(_ numerator: Int, _ denominator: Int) -> Int {
        (numerator + denominator - 1) / denominator
    }

    /// The key of a station pair, the smaller ID first.
    public static func pairKey(_ a: String, _ b: String) -> String {
        a < b ? a + "~" + b : b + "~" + a
    }

    // MARK: - Prices

    public static func trackCredits(_ segment: BlueprintMultilineDraftSegment) -> Int {
        roundDiv(segment.meters * segment.tier.baseCreditsPerMeter * segment.water.permille * segment.tracks.permille, 1_000_000)
    }

    public static func landCredits(_ segment: BlueprintMultilineDraftSegment) -> Int {
        roundDiv(segment.meters * segment.land.creditsPerMeter * segment.tracks.permille * segment.tier.footprintPermille, 1_000_000)
    }

    public static func stationCredits(_ station: BlueprintMultilineDraftStation) -> Int {
        let base: Int
        if station.tier.tier <= -2 {
            base = BlueprintMultilineDraftSpec.stationUndergroundCredits
        } else if station.tier.tier >= 2 {
            base = BlueprintMultilineDraftSpec.stationElevatedCredits
        } else {
            base = BlueprintMultilineDraftSpec.stationSurfaceCredits
        }
        return base + station.platformTracks * BlueprintMultilineDraftSpec.stationPlatformTrackCredits
    }

    // MARK: - Lines

    /// The segments a line can pair with its stations.
    private static func pairedSegmentCount(_ line: BlueprintMultilineDraftLine) -> Int {
        max(0, min(line.stationIDs.count - 1, line.segments.count))
    }

    /// The lines by phase, then by their place in the blueprint.
    private static func ordered(_ draft: BlueprintMultilineDraft) -> [BlueprintMultilineDraftLine] {
        BlueprintMultilineDraftPhase.allCases.flatMap { phase in draft.lines.filter { item in item.phase == phase } }
    }

    /// The lines standing once the selection is built.
    public static func builtLines(_ draft: BlueprintMultilineDraft, _ selection: BlueprintMultilineDraftSelection) -> [BlueprintMultilineDraftLine] {
        selection == .phase1Only ? draft.lines.filter { item in item.phase == .phase1 } : draft.lines
    }

    /// The lines the selection pays for.
    public static func chargedLines(_ draft: BlueprintMultilineDraft, _ selection: BlueprintMultilineDraftSelection) -> [BlueprintMultilineDraftLine] {
        switch selection {
        case .phase1Only: draft.lines.filter { item in item.phase == .phase1 }
        case .phase2AfterPhase1: draft.lines.filter { item in item.phase == .phase2 }
        case .allPhases: draft.lines
        }
    }

    /// The first station of each ID.
    private static func stationsByID(_ draft: BlueprintMultilineDraft) -> [String: BlueprintMultilineDraftStation] {
        var found: [String: BlueprintMultilineDraftStation] = [:]
        for item in draft.stations where found[item.id] == nil {
            found[item.id] = item
        }
        return found
    }

    /// The groups of stations the lines' segments join, each led by the
    /// station seen first, in the order their leaders were seen.
    public static func components(_ lines: [BlueprintMultilineDraftLine]) -> [[String]] {
        var order: [String] = []
        var neighbours: [String: [String]] = [:]
        for line in lines {
            for id in line.stationIDs where neighbours[id] == nil {
                neighbours[id] = []
                order.append(id)
            }
            for index in 0 ..< max(0, line.stationIDs.count - 1) {
                let a = line.stationIDs[index]
                let b = line.stationIDs[index + 1]
                neighbours[a, default: []].append(b)
                neighbours[b, default: []].append(a)
            }
        }
        var seen: Set<String> = []
        var groups: [[String]] = []
        for start in order where !seen.contains(start) {
            var group: [String] = [start]
            var queue: [String] = [start]
            seen.insert(start)
            while let next = queue.popLast() {
                for other in neighbours[next] ?? [] where !seen.contains(other) {
                    seen.insert(other)
                    group.append(other)
                    queue.append(other)
                }
            }
            groups.append(group)
        }
        return groups
    }

    // MARK: - Checks

    /// Every reason the blueprint, built up to the selection, is unsound,
    /// in the audit's order; empty when it is sound.
    public static func issues(_ draft: BlueprintMultilineDraft, selection: BlueprintMultilineDraftSelection) -> [BlueprintMultilineDraftIssue] {
        var out: [BlueprintMultilineDraftIssue] = []
        var stationIDs: Set<String> = []
        var duplicated: Set<String> = []
        for item in draft.stations {
            if stationIDs.contains(item.id), !duplicated.contains(item.id) {
                out.append(.duplicateStation(item.id))
                duplicated.insert(item.id)
            }
            stationIDs.insert(item.id)
        }
        var lineIDs: Set<String> = []
        for line in draft.lines {
            if lineIDs.contains(line.id) {
                out.append(.duplicateLine(line.id))
            }
            lineIDs.insert(line.id)
        }
        for line in draft.lines {
            if !BlueprintMultilineDraftSpec.legalGaugesMm.contains(line.gaugeMm) {
                out.append(.illegalGauge(line: line.id, gaugeMm: line.gaugeMm))
            }
            if line.stationIDs.count < 2 {
                out.append(.tooFewStations(line: line.id))
            }
            if line.segments.count != max(line.stationIDs.count - 1, 0) {
                out.append(.segmentCount(line: line.id))
            }
            var repeated: [String] = []
            for (index, id) in line.stationIDs.enumerated() {
                if !stationIDs.contains(id) {
                    out.append(.unknownStation(line: line.id, station: id))
                }
                if line.stationIDs[..<index].contains(id), !repeated.contains(id) {
                    repeated.append(id)
                    out.append(.repeatStation(line: line.id, station: id))
                }
            }
            for (index, segment) in line.segments.enumerated() {
                if segment.meters < BlueprintMultilineDraftSpec.segmentMetersMin || segment.meters > BlueprintMultilineDraftSpec.segmentMetersMax {
                    out.append(.segmentLength(line: line.id, segment: index))
                }
                if !segment.water.allowedTiers.contains(segment.tier) {
                    out.append(.waterTier(line: line.id, segment: index))
                }
            }
            for crossover in line.crossovers {
                if crossover.segment < 0 || crossover.segment >= line.segments.count {
                    out.append(.crossoverSegment(line: line.id, segment: crossover.segment))
                } else if line.segments[crossover.segment].tracks.tracks < 2 {
                    out.append(.crossoverSingle(line: line.id, segment: crossover.segment))
                }
            }
        }
        // A station pair two lines share is one track: one gauge, one power,
        // one build.
        var owners: [String: (BlueprintMultilineDraftLine, BlueprintMultilineDraftSegment)] = [:]
        var reported: Set<String> = []
        for line in ordered(draft) {
            for index in 0 ..< pairedSegmentCount(line) {
                let key = pairKey(line.stationIDs[index], line.stationIDs[index + 1])
                guard let (first, firstSegment) = owners[key] else {
                    owners[key] = (line, line.segments[index])
                    continue
                }
                if first.gaugeMm != line.gaugeMm, reported.insert("g" + key).inserted {
                    out.append(.gaugeMix(pair: key))
                }
                if first.power != line.power, reported.insert("p" + key).inserted {
                    out.append(.powerMix(pair: key))
                }
                if firstSegment != line.segments[index], reported.insert("s" + key).inserted {
                    out.append(.sharedSegment(pair: key))
                }
            }
        }
        let served = Set(draft.lines.flatMap { item in item.stationIDs })
        var isolated: Set<String> = []
        for item in draft.stations where !served.contains(item.id) && isolated.insert(item.id).inserted {
            out.append(.isolatedStation(item.id))
        }
        let byID = stationsByID(draft)
        let groups = components(builtLines(draft, selection))
        if groups.count > 1 {
            for group in groups where !group.contains(where: { id in (byID[id]?.existingTransfers ?? 0) > 0 }) {
                out.append(.unanchored(firstStation: group[0]))
            }
        }
        if chargedLines(draft, selection).isEmpty {
            out.append(.emptySelection)
        }
        return out
    }

    // MARK: - Cost

    /// What the selection costs: each shared station pair paid once, by
    /// the first line of the earliest phase to have it; in Phase 2 after
    /// Phase 1, nothing Phase 1 built is paid again.
    public static func cost(_ draft: BlueprintMultilineDraft, selection: BlueprintMultilineDraftSelection) -> BlueprintMultilineDraftCost {
        let charged = chargedLines(draft, selection)
        var owners: [String: String] = [:]
        for line in ordered(draft) {
            for index in 0 ..< pairedSegmentCount(line) {
                let key = pairKey(line.stationIDs[index], line.stationIDs[index + 1])
                if owners[key] == nil {
                    owners[key] = line.id + "#" + String(index)
                }
            }
        }
        var track = 0
        var land = 0
        var buildings = 0
        var crossovers = 0
        var crossoverCount = 0
        for line in charged {
            for index in 0 ..< pairedSegmentCount(line) {
                let key = pairKey(line.stationIDs[index], line.stationIDs[index + 1])
                guard owners[key] == line.id + "#" + String(index) else { continue }
                let segment = line.segments[index]
                track += trackCredits(segment)
                land += landCredits(segment)
                buildings += segment.demolishedBuildings * BlueprintMultilineDraftSpec.buildingCompensationCredits
            }
            for crossover in line.crossovers {
                crossovers += crossover.kind.credits
            }
            crossoverCount += line.crossovers.count
        }
        let builtInPhase1 = Set(draft.lines.filter { item in item.phase == .phase1 }.flatMap { item in item.stationIDs })
        let byID = stationsByID(draft)
        var paid: [String] = []
        for line in charged {
            for id in line.stationIDs where !paid.contains(id) && byID[id] != nil {
                if selection == .phase2AfterPhase1, builtInPhase1.contains(id) { continue }
                paid.append(id)
            }
        }
        let stations = paid.reduce(0) { sum, id in sum + (byID[id].map(stationCredits) ?? 0) }
        return BlueprintMultilineDraftCost(
            lineIDs: charged.map { item in item.id }, trackCredits: track, landCredits: land, buildingCredits: buildings,
            stationCredits: stations, stationCount: paid.count, crossoverCredits: crossovers, crossoverCount: crossoverCount
        )
    }

    // MARK: - Ridership and payback

    /// The riders a day, fares, upkeep and payback of what the selection
    /// builds: its lines' stations (with what Phase 1 built), its own
    /// upkeep.
    public static func estimate(
        _ draft: BlueprintMultilineDraft, selection: BlueprintMultilineDraftSelection, cost: BlueprintMultilineDraftCost
    ) -> BlueprintMultilineDraftEstimate {
        let charged = chargedLines(draft, selection)
        let byID = stationsByID(draft)
        var served: [String] = []
        var serving: [String: Int] = [:]
        for line in charged {
            for id in line.stationIDs {
                if !served.contains(id) { served.append(id) }
                serving[id, default: 0] += 1
            }
        }
        var riders = 0
        for id in served {
            guard let station = byID[id] else { continue }
            let base = station.catchmentRiders * BlueprintMultilineDraftSpec.capturePermille / 1_000
            let transfers = min(station.existingTransfers, BlueprintMultilineDraftSpec.transferBonusCap) * BlueprintMultilineDraftSpec.transferBonusPermille
            let interchange = min(max((serving[id] ?? 0) - 1, 0), BlueprintMultilineDraftSpec.interchangeBonusCap) * BlueprintMultilineDraftSpec.interchangeBonusPermille
            riders += base + base * (transfers + interchange) / 1_000
        }
        let routeMeters = charged.reduce(0) { sum, line in sum + line.segments.reduce(0) { inner, segment in inner + segment.meters } }
        let averageLine = charged.isEmpty ? 0 : routeMeters / charged.count
        let trip = max(BlueprintMultilineDraftSpec.tripMetersMin, min(BlueprintMultilineDraftSpec.tripMetersMax, averageLine * BlueprintMultilineDraftSpec.tripSharePermille / 1_000))
        let fare = BlueprintMultilineDraftSpec.fareBaseCredits + trip * BlueprintMultilineDraftSpec.farePerKmCredits / 1_000
        let revenue = riders * fare
        let upkeep = cost.trackCredits * BlueprintMultilineDraftSpec.trackUpkeepPer100000 / 100_000
            + cost.stationCount * BlueprintMultilineDraftSpec.stationUpkeepCredits
            + cost.crossoverCount * BlueprintMultilineDraftSpec.crossoverUpkeepCredits
        let net = revenue - upkeep
        let payback = net > 0 ? ceilDiv(cost.totalCredits, net) : nil
        var warnings: [BlueprintMultilineDraftWarning] = []
        if let payback {
            if payback > BlueprintMultilineDraftSpec.slowPaybackDays {
                warnings.append(.slowPayback(days: payback))
            }
        } else {
            warnings.append(.operatingLoss)
        }
        return BlueprintMultilineDraftEstimate(
            ridersPerDay: riders, routeMeters: routeMeters, tripMeters: trip, fareCredits: fare,
            revenueCreditsPerDay: revenue, upkeepCreditsPerDay: upkeep, paybackDays: payback, warnings: warnings
        )
    }

    // MARK: - The atomic commit gate

    /// Builds all of the selection or none of it. Blocked when the
    /// blueprint is unsound, when the cost is more than cash and the credit
    /// still free, or when it would spend into the reserve buffer; then the
    /// ledger is returned as it was. Approved, it spends cash first and
    /// draws the rest on credit.
    public static func commit(
        _ draft: BlueprintMultilineDraft, ledger: BlueprintMultilineDraftLedger, selection: BlueprintMultilineDraftSelection
    ) -> BlueprintMultilineDraftVerdict {
        let found = issues(draft, selection: selection)
        let priced = cost(draft, selection: selection)
        let expected = estimate(draft, selection: selection, cost: priced)
        func blocked(_ reasons: [BlueprintMultilineDraftIssue]) -> BlueprintMultilineDraftVerdict {
            BlueprintMultilineDraftVerdict(blockers: reasons, cost: priced, estimate: expected, ledgerAfter: ledger, warnings: [], receipt: nil)
        }
        if !found.isEmpty {
            return blocked(found)
        }
        let total = priced.totalCredits
        let liquidity = ledger.cashCredits + ledger.creditLimitCredits - ledger.creditDrawnCredits
        let headroom = liquidity - ledger.reserveBufferCredits
        if total > liquidity {
            return blocked([.insufficientFunds(shortfallCredits: total - liquidity)])
        }
        if total > headroom {
            return blocked([.reserveBreached(shortfallCredits: total - headroom)])
        }
        let fromCash = min(total, ledger.cashCredits)
        let drawn = total - fromCash
        let after = BlueprintMultilineDraftLedger(
            cashCredits: ledger.cashCredits - fromCash, creditLimitCredits: ledger.creditLimitCredits,
            creditDrawnCredits: ledger.creditDrawnCredits + drawn, reserveBufferCredits: ledger.reserveBufferCredits
        )
        var warnings: [BlueprintMultilineDraftWarning] = drawn > 0 ? [.drawsCredit(drawn)] : []
        warnings += expected.warnings
        let receipt = BlueprintMultilineDraftReceipt(
            selection: selection, lineIDs: priced.lineIDs, chargedCredits: total,
            cashSpentCredits: fromCash, creditDrawnCredits: drawn, before: ledger, after: after
        )
        return BlueprintMultilineDraftVerdict(blockers: [], cost: priced, estimate: expected, ledgerAfter: after, warnings: warnings, receipt: receipt)
    }

    /// Undoes a commit with no fee: the ledger before it, exactly, when
    /// nothing has moved since; otherwise nothing changes.
    public static func undo(_ receipt: BlueprintMultilineDraftReceipt, current: BlueprintMultilineDraftLedger) -> BlueprintMultilineDraftUndoOutcome {
        current == receipt.after ? .restored(receipt.before) : .stale
    }

    // MARK: - Scenarios

    /// The blueprint a scenario draws from the catalogue; `nil` when it
    /// names something the catalogue does not have.
    public static func blueprint(for scenario: BlueprintMultilineDraftScenario) -> BlueprintMultilineDraft? {
        var stations: [BlueprintMultilineDraftStation] = []
        for id in scenario.stationIDs {
            guard let item = BlueprintMultilineDraftSpec.stations.first(where: { candidate in candidate.id == id }) else { return nil }
            stations.append(item)
        }
        var lines: [BlueprintMultilineDraftLine] = []
        for id in scenario.lineIDs {
            guard let item = BlueprintMultilineDraftSpec.lines.first(where: { candidate in candidate.id == id }) else { return nil }
            lines.append(item)
        }
        return BlueprintMultilineDraft(stations: stations, lines: lines)
    }

    public static func verdict(_ scenario: BlueprintMultilineDraftScenario) -> BlueprintMultilineDraftVerdict? {
        blueprint(for: scenario).map { draft in commit(draft, ledger: scenario.ledger, selection: scenario.selection) }
    }

    // MARK: - Standard cases

    public static func standardCases() -> [BlueprintMultilineDraftStandardCase] {
        func segment(
            _ meters: Int, _ tier: BlueprintMultilineDraftElevationTier, _ water: BlueprintMultilineDraftWaterCrossing,
            _ tracks: BlueprintMultilineDraftTrackCount, _ land: BlueprintMultilineDraftLandClass = .none
        ) -> BlueprintMultilineDraftSegment {
            BlueprintMultilineDraftSegment(meters: meters, tier: tier, water: water, tracks: tracks, land: land, demolishedBuildings: 0)
        }
        func item(_ name: String, _ value: Int, _ category: BlueprintMultilineDraftFactCategory) -> BlueprintMultilineDraftStandardCase {
            BlueprintMultilineDraftStandardCase(name: name, value: value, category: category)
        }
        let full = BlueprintMultilineDraftSpec.scenarios.first { candidate in candidate.id == "fullNetworkOnCredit" }
        let fullVerdict = full.flatMap(verdict)
        let fullCost = fullVerdict?.cost
        let before = full?.ledger
        let after = fullVerdict?.ledgerAfter
        var undoFee = -1
        if let fullCost, let before, let after, let receipt = fullVerdict?.receipt {
            let refund = (before.cashCredits - after.cashCredits) + (after.creditDrawnCredits - before.creditDrawnCredits)
            undoFee = refund - fullCost.totalCredits + (undo(receipt, current: after) == .restored(before) ? 0 : 1)
        }
        let partsGap = fullCost.map { item in
            item.totalCredits - (item.trackCredits + item.landCredits + item.buildingCredits + item.stationCredits + item.crossoverCredits)
        } ?? -1
        let route = BlueprintMultilineDraftSpec.lines.prefix(6).reduce(0) { sum, line in sum + line.segments.reduce(0) { inner, piece in inner + piece.meters } }
        let ledger = BlueprintMultilineDraftLedger(cashCredits: 5_000_000_000, creditLimitCredits: 2_000_000_000, creditDrawnCredits: 500_000_000, reserveBufferCredits: 1_000_000_000)
        let underground = BlueprintMultilineDraftStation(id: "X", tier: .deepTunnel, platformTracks: 4, catchmentRiders: 0, existingTransfers: 0)
        return [
            item("track.atGrade.1000m.dry.single", trackCredits(segment(1_000, .atGrade, .none, .single)), .gameDefault),
            item("track.deepTunnel.1000m.dry.double", trackCredits(segment(1_000, .deepTunnel, .none, .double)), .gameDefault),
            item("track.highViaduct.1000m.baySea.quadruple", trackCredits(segment(1_000, .highViaduct, .baySeaBridge, .quadruple)), .gameDefault),
            item("track.deepTunnel.1000m.underwater.double", trackCredits(segment(1_000, .deepTunnel, .underwaterShieldTunnel, .double)), .gameDefault),
            item("ladder.deepTunnelOverAtGrade.permille", BlueprintMultilineDraftElevationTier.deepTunnel.baseCreditsPerMeter * 1_000 / BlueprintMultilineDraftElevationTier.atGrade.baseCreditsPerMeter, .gameDefault),
            item("ladder.maxStack.permille", BlueprintMultilineDraftWaterCrossing.underwaterShieldTunnel.permille * BlueprintMultilineDraftTrackCount.quadruple.permille / 1_000, .gameDefault),
            item("track.embankment.7m.river.double.roundsHalfUp", trackCredits(segment(7, .embankment, .riverBridge, .double)), .exactMath),
            item("land.viaduct.1000m.urban.double", landCredits(segment(1_000, .viaduct, .none, .double, .urban)), .gameDefault),
            item("station.underground.4platforms", stationCredits(underground), .gameDefault),
            item("funds.headroom", ledger.cashCredits + ledger.creditLimitCredits - ledger.creditDrawnCredits - ledger.reserveBufferCredits, .exactMath),
            item("payback.ceil.1000000001over1000000", ceilDiv(1_000_000_001, 1_000_000), .exactMath),
            item("route.catalogueL1toL6.meters", route, .exactMath),
            item("fullNetwork.total.equalsParts", partsGap, .exactMath),
            item("fullNetwork.ridersPerDay", fullVerdict?.estimate.ridersPerDay ?? -1, .gameDefault),
            item("fullNetwork.tripMeters", fullVerdict?.estimate.tripMeters ?? -1, .gameDefault),
            item("fullNetwork.undoFee", undoFee, .exactMath),
        ]
    }

    // MARK: - Canonical text and digest

    /// The canonical text, one row a line, the audit's `canonical_lines`.
    public static func canonicalLines() -> [String] {
        func join(_ items: [String]) -> String { items.joined(separator: ",") }
        var out = ["decision|" + String(BlueprintMultilineDraftSpec.decision) + "|" + BlueprintMultilineDraftSpec.task]
        for tier in BlueprintMultilineDraftElevationTier.allCases {
            out.append("tier|" + tier.rawValue + "|" + String(tier.tier) + "|" + String(tier.baseCreditsPerMeter) + "|" + String(tier.footprintPermille))
        }
        for water in BlueprintMultilineDraftWaterCrossing.allCases {
            out.append("water|" + water.rawValue + "|" + String(water.permille) + "|" + join(water.allowedTiers.map { item in item.rawValue }))
        }
        for tracks in BlueprintMultilineDraftTrackCount.allCases {
            out.append("tracks|" + tracks.rawValue + "|" + String(tracks.tracks) + "|" + String(tracks.permille))
        }
        for land in BlueprintMultilineDraftLandClass.allCases {
            out.append("land|" + land.rawValue + "|" + String(land.creditsPerMeter))
        }
        for kind in BlueprintMultilineDraftCrossoverKind.allCases {
            out.append("crossover|" + kind.rawValue + "|" + String(kind.credits))
        }
        out.append("power|" + join(BlueprintMultilineDraftPower.allCases.map { item in item.rawValue }))
        out.append("gauges|" + join(BlueprintMultilineDraftSpec.legalGaugesMm.map { item in String(item) }))
        for item in BlueprintMultilineDraftSpec.rates {
            out.append("rate|" + item.key + "|" + String(item.value))
        }
        for item in BlueprintMultilineDraftSpec.stations {
            out.append("station|" + item.id + "|" + item.tier.rawValue + "|" + String(item.platformTracks) + "|" + String(item.catchmentRiders) + "|" + String(item.existingTransfers))
        }
        for line in BlueprintMultilineDraftSpec.lines {
            out.append("line|" + line.id + "|" + String(line.gaugeMm) + "|" + line.power.rawValue + "|" + line.phase.rawValue + "|" + join(line.stationIDs))
            for (index, piece) in line.segments.enumerated() {
                out.append("segment|" + line.id + "#" + String(index) + "|" + String(piece.meters) + "|" + piece.tier.rawValue + "|" + piece.water.rawValue
                    + "|" + piece.tracks.rawValue + "|" + piece.land.rawValue + "|" + String(piece.demolishedBuildings))
            }
            for crossover in line.crossovers {
                out.append("crossoverAt|" + line.id + "#" + String(crossover.segment) + "|" + crossover.kind.rawValue)
            }
        }
        for scenario in BlueprintMultilineDraftSpec.scenarios {
            let ledger = scenario.ledger
            out.append("scenario|" + scenario.id + "|" + scenario.selection.rawValue + "|" + join(scenario.stationIDs) + "|" + join(scenario.lineIDs)
                + "|ledger=" + join([ledger.cashCredits, ledger.creditLimitCredits, ledger.creditDrawnCredits, ledger.reserveBufferCredits].map { item in String(item) }))
            guard let result = verdict(scenario) else {
                out.append("verdict|" + scenario.id + "|unknown")
                continue
            }
            let cost = result.cost
            let estimate = result.estimate
            let after = result.ledgerAfter
            out.append("verdict|" + scenario.id + "|" + join(result.codes))
            out.append("cost|" + scenario.id + "|" + join(cost.lineIDs) + "|" + [cost.trackCredits, cost.landCredits, cost.buildingCredits, cost.stationCredits, cost.crossoverCredits, cost.totalCredits].map { item in String(item) }.joined(separator: "|"))
            out.append("estimate|" + scenario.id + "|" + [estimate.ridersPerDay, estimate.tripMeters, estimate.fareCredits, estimate.revenueCreditsPerDay, estimate.upkeepCreditsPerDay, estimate.netCreditsPerDay].map { item in String(item) }.joined(separator: "|")
                + "|" + (estimate.paybackDays.map { item in String(item) } ?? "-"))
            out.append("after|" + scenario.id + "|" + join([after.cashCredits, after.creditLimitCredits, after.creditDrawnCredits, after.reserveBufferCredits].map { item in String(item) })
                + "|" + (result.warnings.isEmpty ? "-" : join(result.warnings.map { item in item.code })))
        }
        for item in standardCases() {
            out.append("case|" + item.name + "|" + String(item.value) + "|" + item.category.rawValue)
        }
        for fact in BlueprintMultilineDraftSpec.facts {
            out.append("fact|" + fact.key + "|" + fact.category.rawValue)
        }
        return out
    }

    public static func fnv1a64(_ text: String) -> UInt64 {
        var value: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            value ^= UInt64(byte)
            value = value &* 0x0000_0100_0000_01B3
        }
        return value
    }

    /// The digest of the canonical text.
    public static func digest() -> UInt64 {
        fnv1a64(canonicalLines().joined(separator: "\n"))
    }

    /// The digest as sixteen upper-case hex digits.
    public static func hex(_ value: UInt64) -> String {
        let digits = String(value, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(0, 16 - digits.count)) + digits
    }
}
