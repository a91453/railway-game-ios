import Foundation
import GameCore

/// Decision 1097 (`REF-TRIP-IMPACT-ANALYSIS`): pure, deterministic analyzer for
/// the passenger, detour, and cross-line interchange impact of closing one or
/// more track edges on the player's actual railway network.
///
/// Works dynamically across every map (Taiwan, Hong Kong, Japan, Finland, and
/// blank maps) without mutating ``GameCore`` state or relying on static line
/// tables.
public struct TrackClosureImpact: Equatable, Sendable {
    /// Overall operational severity of closing the target track edges.
    public enum Severity: Int, Comparable, Hashable, Sendable {
        /// No direct rail service is severed: either no active line runs here,
        /// or every affected line continues operating via parallel track.
        case low = 0
        /// Direct service on at least one line is interrupted, but passengers
        /// have a valid alternative rail detour path across the network.
        case moderate = 1
        /// Direct rail service is severed with no rail detour for at least one
        /// affected line, or cross-line interchange riders are stranded.
        case high = 2

        public static func < (lhs: Severity, rhs: Severity) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        /// Localized short severity badge label.
        public func badgeText(in language: DisplayLanguage) -> String {
            switch (self, language) {
            case (.low, .english): "Low Impact"
            case (.low, .traditionalChinese): "低衝擊"
            case (.low, .japanese): "影響小"
            case (.moderate, .english): "Detour Available"
            case (.moderate, .traditionalChinese): "可改道繞行"
            case (.moderate, .japanese): "迂回可能"
            case (.high, .english): "Service Severed"
            case (.high, .traditionalChinese): "路線中斷"
            case (.high, .japanese): "区間寸断"
            }
        }
    }

    /// How one directly affected line behaves once the target edges close.
    public enum LineStatus: Equatable, Hashable, Sendable {
        /// The line still completes its full journey via parallel/alternate
        /// track (for example, single-track running on double track).
        case reroutedOnOwnTrack(extraDistanceMetres: Int64)
        /// Direct service along at least one leg is broken, but another rail
        /// path connects the interrupted corridor.
        case detoured(detourLines: [LineID], extraHops: Int, extraDistanceMetres: Int64)
        /// Direct service is severed with no remaining rail detour.
        case stranded
    }

    /// An interrupted adjacent station pair along an affected line.
    public struct StationPair: Equatable, Hashable, Sendable {
        public let from: StationID
        public let to: StationID
        public let fromName: String
        public let toName: String

        public init(from: StationID, to: StationID, fromName: String, toName: String) {
            self.from = from
            self.to = to
            self.fromName = fromName
            self.toName = toName
        }
    }

    /// Impact breakdown for one active line that uses the target edge(s).
    public struct AffectedLine: Equatable, Hashable, Sendable, Identifiable {
        public let id: LineID
        public let name: String
        public let isFreight: Bool
        public let status: LineStatus
        /// Adjacent stop pairs on this line whose direct rail link breaks.
        public let brokenStopPairs: [StationPair]

        public init(
            id: LineID,
            name: String,
            isFreight: Bool,
            status: LineStatus,
            brokenStopPairs: [StationPair]
        ) {
            self.id = id
            self.name = name
            self.isFreight = isFreight
            self.status = status
            self.brokenStopPairs = brokenStopPairs
        }
    }

    /// Impact on another passenger line that interchanges with a severed line.
    public struct CrossLineImpact: Equatable, Hashable, Sendable, Identifiable {
        public let id: LineID
        public let name: String
        /// Interchange stations on this line connecting to a severed line.
        public let interchangeStations: [StationID]
        /// `true` when cross-line riders to/from the severed side have no rail
        /// detour; `false` when they can still connect via a rail detour.
        public let isStranded: Bool

        public init(id: LineID, name: String, interchangeStations: [StationID], isStranded: Bool) {
            self.id = id
            self.name = name
            self.interchangeStations = interchangeStations
            self.isStranded = isStranded
        }
    }

    /// Target edges evaluated, sorted by ascending ``TrackEdgeID``.
    public let edges: [TrackEdgeID]
    /// Overall severity classification.
    public let severity: Severity
    /// Every active line traversing any target edge when open, sorted by ID.
    public let affectedLines: [AffectedLine]
    /// Lines whose direct service breaks with no rail detour, sorted by ID.
    public let strandedLines: [LineID]
    /// Whether rail service or passengers have a valid alternative rail path.
    public let detourAvailable: Bool
    /// Alternative rail lines that can carry detoured passengers across the
    /// interrupted corridor, sorted by ID.
    public let suggestedDetourLines: [LineID]
    /// Display names matching ``suggestedDetourLines`` in the same order.
    public let suggestedDetourLineNames: [String]
    /// Extra station hops needed for the primary detour path (`0` for parallel
    /// track reroutes or when no detour exists).
    public let detourHopDelta: Int
    /// Extra track/rail distance in whole metres for the detour or reroute.
    public let detourDistanceDeltaMetres: Int64
    /// Other passenger lines impacted through shared interchanges or transfers.
    public let crossLineImpacts: [CrossLineImpact]
    /// Estimated daily passenger trips crossing the closed track segment.
    public let estimatedDailyPassengers: Int64
    /// Count of distinct station pairs losing direct or cross-line service.
    public let impactedStationPairs: Int

    public init(
        edges: [TrackEdgeID],
        severity: Severity,
        affectedLines: [AffectedLine],
        strandedLines: [LineID],
        detourAvailable: Bool,
        suggestedDetourLines: [LineID],
        suggestedDetourLineNames: [String],
        detourHopDelta: Int,
        detourDistanceDeltaMetres: Int64,
        crossLineImpacts: [CrossLineImpact],
        estimatedDailyPassengers: Int64,
        impactedStationPairs: Int
    ) {
        self.edges = edges
        self.severity = severity
        self.affectedLines = affectedLines
        self.strandedLines = strandedLines
        self.detourAvailable = detourAvailable
        self.suggestedDetourLines = suggestedDetourLines
        self.suggestedDetourLineNames = suggestedDetourLineNames
        self.detourHopDelta = detourHopDelta
        self.detourDistanceDeltaMetres = detourDistanceDeltaMetres
        self.crossLineImpacts = crossLineImpacts
        self.estimatedDailyPassengers = estimatedDailyPassengers
        self.impactedStationPairs = impactedStationPairs
    }

    /// Empty low-impact result for track with no active service.
    public static func clear(edges: [TrackEdgeID]) -> TrackClosureImpact {
        TrackClosureImpact(
            edges: edges,
            severity: .low,
            affectedLines: [],
            strandedLines: [],
            detourAvailable: false,
            suggestedDetourLines: [],
            suggestedDetourLineNames: [],
            detourHopDelta: 0,
            detourDistanceDeltaMetres: 0,
            crossLineImpacts: [],
            estimatedDailyPassengers: 0,
            impactedStationPairs: 0
        )
    }

    // MARK: - Trilingual Player-Facing Text

    /// One-line headline summarizing what closing this track does.
    public func headline(in language: DisplayLanguage) -> String {
        guard !affectedLines.isEmpty else {
            switch language {
            case .english:
                return "No active lines use this track."
            case .traditionalChinese:
                return "目前沒有營運路線行經此軌段。"
            case .japanese:
                return "この区間を走る運行路線はありません。"
            }
        }

        let affectedNames = Self.joinNames(affectedLines.map(\.name), in: language)

        if !strandedLines.isEmpty {
            let strandedNames = Self.joinNames(
                affectedLines.filter { strandedLines.contains($0.id) }.map(\.name),
                in: language
            )
            switch language {
            case .english:
                return "\(strandedNames) severed with no rail detour."
            case .traditionalChinese:
                return "\(strandedNames) 區間中斷，無替代鐵路可繞行。"
            case .japanese:
                return "\(strandedNames)が寸断され、鉄道での迂回経路がありません。"
            }
        }

        let allReroutedOnOwnTrack = affectedLines.allSatisfy {
            if case .reroutedOnOwnTrack = $0.status { return true }
            return false
        }
        if allReroutedOnOwnTrack {
            let delta = detourDistanceDeltaMetres > 0 ? " (+\(Self.distanceText(detourDistanceDeltaMetres, in: language)))" : ""
            switch language {
            case .english:
                return "\(affectedNames) can keep running via parallel track\(delta)."
            case .traditionalChinese:
                return "\(affectedNames) 可改走平行軌道維持運行\(delta)。"
            case .japanese:
                return "\(affectedNames)は並行線経由で運行を継続できます\(delta)。"
            }
        }

        if !suggestedDetourLineNames.isEmpty {
            let detourNames = Self.joinNames(suggestedDetourLineNames, in: language)
            switch language {
            case .english:
                return "\(affectedNames) interrupted; passengers can detour via \(detourNames)."
            case .traditionalChinese:
                return "\(affectedNames) 區間受阻，旅客可改搭 \(detourNames) 繞道。"
            case .japanese:
                return "\(affectedNames)が不通になりますが、\(detourNames)へ迂回できます。"
            }
        }

        // Ring or self-loop detour where the same line carries riders the other way around.
        switch language {
        case .english:
            return "\(affectedNames) interrupted; passengers can loop the other way."
        case .traditionalChinese:
            return "\(affectedNames) 區間受阻，旅客可改搭反方向環線繞行。"
        case .japanese:
            return "\(affectedNames)が不通になりますが、逆回りの環状ルートで迂回できます。"
        }
    }

    /// Actionable detour detail including hop and distance delta when relevant.
    public func detourAdvice(in language: DisplayLanguage) -> String? {
        guard !affectedLines.isEmpty else { return nil }

        if !suggestedDetourLineNames.isEmpty {
            let names = Self.joinNames(suggestedDetourLineNames, in: language)
            let details = detourDeltaParts(in: language)
            switch language {
            case .english:
                return details.isEmpty ? "Detour via \(names)." : "Detour via \(names) (\(details))."
            case .traditionalChinese:
                return details.isEmpty ? "建議改搭 \(names)。" : "建議改搭 \(names)（\(details)）。"
            case .japanese:
                return details.isEmpty ? "迂回候補：\(names)" : "迂回候補：\(names)（\(details)）"
            }
        }

        let allRerouted = affectedLines.allSatisfy {
            if case .reroutedOnOwnTrack = $0.status { return true }
            return false
        }
        if allRerouted {
            guard detourDistanceDeltaMetres > 0 else { return nil }
            let dist = Self.distanceText(detourDistanceDeltaMetres, in: language)
            switch language {
            case .english:
                return "Parallel reroute adds \(dist)."
            case .traditionalChinese:
                return "改走平行軌道約增加 \(dist)。"
            case .japanese:
                return "並行線への振替で距離が約\(dist)増加します。"
            }
        }

        if detourAvailable {
            let details = detourDeltaParts(in: language)
            guard !details.isEmpty else { return nil }
            switch language {
            case .english:
                return "Alternate loop detour (\(details))."
            case .traditionalChinese:
                return "改搭另一方向繞行（\(details)）。"
            case .japanese:
                return "別方向の迂回ルート（\(details)）"
            }
        }

        switch language {
        case .english:
            return "No rail bypass available — cross-cut riders will be stranded."
        case .traditionalChinese:
            return "目前沒有替代鐵路，跨斷面旅客將被迫滯留。"
        case .japanese:
            return "代替の鉄道路線がなく、区間をまたぐ乗客が移動できません。"
        }
    }

    /// Concise summary of cross-line interchange impact, or `nil` if none.
    public func crossLineSummary(in language: DisplayLanguage) -> String? {
        guard !crossLineImpacts.isEmpty else { return nil }
        let stranded = crossLineImpacts.filter(\.isStranded)
        if !stranded.isEmpty {
            let names = Self.joinNames(stranded.map(\.name), in: language)
            switch language {
            case .english:
                return "Cross-line transfers stranded: \(names)."
            case .traditionalChinese:
                return "跨線轉乘中斷：\(names)。"
            case .japanese:
                return "乗換連絡が寸断：\(names)"
            }
        }
        let names = Self.joinNames(crossLineImpacts.map(\.name), in: language)
        switch language {
        case .english:
            return "Cross-line transfers must detour: \(names)."
        case .traditionalChinese:
            return "跨線轉乘需改道：\(names)。"
        case .japanese:
            return "乗換旅客も迂回が必要：\(names)"
        }
    }

    /// Compact ridership & station-pair metrics line, or `nil` when both are 0.
    public func metricsSummary(in language: DisplayLanguage) -> String? {
        var parts: [String] = []
        if estimatedDailyPassengers > 0 {
            let count = Self.groupedInteger(estimatedDailyPassengers)
            switch language {
            case .english:
                parts.append("~\(count) riders/day")
            case .traditionalChinese:
                parts.append("預估約 \(count) 人次／日")
            case .japanese:
                parts.append("1日約\(count)人")
            }
        }
        if impactedStationPairs > 0 {
            let pairs = Self.groupedInteger(Int64(impactedStationPairs))
            switch language {
            case .english:
                parts.append("\(pairs) \(impactedStationPairs == 1 ? "station pair" : "station pairs")")
            case .traditionalChinese:
                parts.append("\(pairs) 組站對受影響")
            case .japanese:
                parts.append("\(pairs)駅ペアに影響")
            }
        }
        guard !parts.isEmpty else { return nil }
        let sep = language == .japanese ? "・" : " · "
        return parts.joined(separator: sep)
    }

    /// Full multi-part trilingual summary suitable for inspection cards or VoiceOver.
    public func summary(in language: DisplayLanguage) -> String {
        var lines = [headline(in: language)]
        if let cross = crossLineSummary(in: language) {
            lines.append(cross)
        }
        if let metrics = metricsSummary(in: language) {
            lines.append(metrics)
        }
        return lines.joined(separator: " ")
    }

    // MARK: - Formatting Helpers

    private func detourDeltaParts(in language: DisplayLanguage) -> String {
        var parts: [String] = []
        if detourHopDelta > 0 {
            switch language {
            case .english:
                parts.append("+\(detourHopDelta) \(detourHopDelta == 1 ? "stop" : "stops")")
            case .traditionalChinese:
                parts.append("多 \(detourHopDelta) 站")
            case .japanese:
                parts.append("+\(detourHopDelta)駅")
            }
        }
        if detourDistanceDeltaMetres > 0 {
            parts.append("+\(Self.distanceText(detourDistanceDeltaMetres, in: language))")
        }
        let sep: String = switch language {
        case .english: ", "
        case .traditionalChinese: "、"
        case .japanese: "・"
        }
        return parts.joined(separator: sep)
    }

    private static func distanceText(_ metres: Int64, in language: DisplayLanguage) -> String {
        if metres >= 1_000 {
            let tenths = (metres + 50) / 100
            let whole = tenths / 10
            let frac = tenths % 10
            let km = frac == 0 ? "\(whole)" : "\(whole).\(frac)"
            switch language {
            case .english: return "\(km) km"
            case .traditionalChinese: return "\(km) 公里"
            case .japanese: return "\(km) km"
            }
        }
        switch language {
        case .english: return "\(metres) m"
        case .traditionalChinese: return "\(metres) 公尺"
        case .japanese: return "\(metres) m"
        }
    }

    private static func joinNames(_ names: [String], in language: DisplayLanguage) -> String {
        let sep: String = switch language {
        case .english: ", "
        case .traditionalChinese: "、"
        case .japanese: "・"
        }
        return names.joined(separator: sep)
    }

    private static func groupedInteger(_ value: Int64) -> String {
        let negative = value < 0
        let digits = Array(String(abs(value)))
        var result = ""
        result.reserveCapacity(digits.count + digits.count / 3)
        for (index, ch) in digits.enumerated() {
            if index > 0 && (digits.count - index) % 3 == 0 {
                result.append(",")
            }
            result.append(ch)
        }
        return negative ? "-\(result)" : result
    }
}

// MARK: - Analyzer Engine

extension GameWorld {
    /// Analyzes the passenger, detour, and cross-line interchange impact of
    /// closing `edges` on this world's actual railway network (decision 1097).
    ///
    /// Pass a pre-built `lineMap` when all `edges` are currently open to avoid
    /// recomputing line stretches on large networks.
    public func trackClosureImpact(of edges: [TrackEdgeID], lineMap: LineMap? = nil) -> TrackClosureImpact {
        TrackClosureImpactAnalyzer.analyze(edges: edges, in: self, openLineMap: lineMap)
    }

    /// Convenience overload for analyzing closing a single track edge.
    public func trackClosureImpact(of edge: TrackEdgeID, lineMap: LineMap? = nil) -> TrackClosureImpact {
        trackClosureImpact(of: [edge], lineMap: lineMap)
    }
}

private enum TrackClosureImpactAnalyzer {
    private struct UndirectedPair: Hashable {
        let a: StationID
        let b: StationID

        init(_ first: StationID, _ second: StationID) {
            if first <= second {
                a = first
                b = second
            } else {
                a = second
                b = first
            }
        }
    }

    private struct DrivenLeg {
        let fromIndex: Int
        let toIndex: Int
        let fromStation: StationID
        let toStation: StationID
        let distanceUnits: Int64
        let edges: Set<TrackEdgeID>
    }

    private struct GraphEdge {
        let to: StationID
        /// `nil` for walking / transfer-group links.
        let line: LineID?
        let hops: Int
        let distanceMetres: Int64
    }

    private struct DetourResult {
        let lines: [LineID]
        let hops: Int
        let distanceMetres: Int64
    }

    private struct LineAnalysis {
        let line: ServiceLine
        let openLegs: [DrivenLeg]
        let affectedLegs: [DrivenLeg]
        let survivingLegs: [DrivenLeg]
        let brokenAdjacentPairs: [(fromIndex: Int, toIndex: Int, baselineMetres: Int64)]
        let reroutedOnOwnTrack: Bool
        let ownTrackExtraMetres: Int64
    }

    static func analyze(edges: [TrackEdgeID], in world: GameWorld, openLineMap: LineMap?) -> TrackClosureImpact {
        let targetEdges = Array(Set(edges.filter { world.network.edge($0) != nil })).sorted()
        guard !targetEdges.isEmpty else { return .clear(edges: []) }
        let targetSet = Set(targetEdges)

        // Build baseline (open) and counterfactual (closed) snapshots cleanly.
        let allCurrentlyOpen = targetEdges.allSatisfy { !world.isTrackClosed($0) && !world.isTrackClosing($0) }
        var openWorld = world
        if !allCurrentlyOpen {
            for edge in targetEdges where openWorld.isTrackClosed(edge) || openWorld.isTrackClosing(edge) {
                try? openWorld.openTrack(edge)
            }
        }

        var closedWorld = world
        let toClose = targetEdges.filter { !closedWorld.isTrackClosed($0) && !closedWorld.isTrackClosing($0) }
        if !toClose.isEmpty {
            try? closedWorld.closeTrack(toClose)
        }

        let baselineMap = (allCurrentlyOpen ? openLineMap : nil) ?? LineMap(world: openWorld)
        let drivableLines = Set(baselineMap.stretches.map(\.line))
        let candidateLineIDs = Array(
            Set(baselineMap.stretches.filter { targetSet.contains($0.edge) }.map(\.line))
        ).sorted()

        guard !candidateLineIDs.isEmpty else {
            return .clear(edges: targetEdges)
        }

        // Step 1: Analyze each directly affected line on openWorld vs closedWorld.
        var lineAnalyses: [LineAnalysis] = []
        for lineID in candidateLineIDs {
            guard let line = openWorld.line(id: lineID), line.stops.count >= 2 else { continue }
            guard let analysis = analyzeLine(line, openWorld: openWorld, closedWorld: closedWorld, targetSet: targetSet) else {
                continue
            }
            lineAnalyses.append(analysis)
        }

        guard !lineAnalyses.isEmpty else {
            return .clear(edges: targetEdges)
        }

        let analysisByLineID = Dictionary(uniqueKeysWithValues: lineAnalyses.map { ($0.line.id, $0) })

        // Step 2: Build baseline (open) and surviving (closed) passenger rail graphs.
        let openGraph = buildPassengerGraph(
            world: openWorld,
            drivableLines: drivableLines,
            affectedAnalyses: analysisByLineID,
            useClosedLegs: false
        )
        let closedGraph = buildPassengerGraph(
            world: closedWorld,
            drivableLines: drivableLines,
            affectedAnalyses: analysisByLineID,
            useClosedLegs: true
        )

        // Step 3: Resolve detour vs stranded status for every directly affected line.
        var affectedLines: [TrackClosureImpact.AffectedLine] = []
        var strandedLineIDs: [LineID] = []
        var suggestedDetourSet: Set<LineID> = []
        var maxHopDelta = 0
        var maxDistanceDelta: Int64 = 0
        var anyDetourAvailable = false

        for analysis in lineAnalyses {
            let line = analysis.line
            if analysis.reroutedOnOwnTrack {
                anyDetourAvailable = true
                maxDistanceDelta = max(maxDistanceDelta, analysis.ownTrackExtraMetres)
                affectedLines.append(
                    TrackClosureImpact.AffectedLine(
                        id: line.id,
                        name: line.name,
                        isFreight: line.isFreight,
                        status: .reroutedOnOwnTrack(extraDistanceMetres: analysis.ownTrackExtraMetres),
                        brokenStopPairs: []
                    )
                )
                continue
            }

            let brokenPairs: [TrackClosureImpact.StationPair] = analysis.brokenAdjacentPairs.map { broken in
                let fromID = line.stops[broken.fromIndex]
                let toID = line.stops[broken.toIndex]
                return TrackClosureImpact.StationPair(
                    from: fromID,
                    to: toID,
                    fromName: openWorld.station(id: fromID)?.name ?? "#\(fromID.rawValue)",
                    toName: openWorld.station(id: toID)?.name ?? "#\(toID.rawValue)"
                )
            }

            // Freight lines cannot detour over passenger transfer paths.
            if line.isFreight {
                strandedLineIDs.append(line.id)
                affectedLines.append(
                    TrackClosureImpact.AffectedLine(
                        id: line.id,
                        name: line.name,
                        isFreight: true,
                        status: .stranded,
                        brokenStopPairs: brokenPairs
                    )
                )
                continue
            }

            // Check rail detour in closedGraph for every broken adjacent leg.
            var allBrokenLegsDetoured = true
            var lineDetourLines: Set<LineID> = []
            var lineHopDelta = 0
            var lineDistanceDelta: Int64 = 0

            for broken in analysis.brokenAdjacentPairs {
                let u = line.stops[broken.fromIndex]
                let v = line.stops[broken.toIndex]
                if let detour = shortestDetour(from: u, to: v, in: closedGraph) {
                    let externalLines = detour.lines.filter { $0 != line.id }
                    let reportedLines = externalLines.isEmpty ? detour.lines : externalLines
                    lineDetourLines.formUnion(reportedLines)
                    lineHopDelta = max(lineHopDelta, max(0, detour.hops - 1))
                    lineDistanceDelta = max(lineDistanceDelta, max(0, detour.distanceMetres - broken.baselineMetres))
                } else {
                    allBrokenLegsDetoured = false
                    // Even if the immediate endpoint is isolated, check whether the two
                    // sides of the corridor have a partial rail bypass (e.g. parallel main line).
                    let (sideA, sideB) = splitSides(of: line, survivingLegs: analysis.survivingLegs, seedA: u, seedB: v)
                    if let bypass = shortestBypass(from: sideA, to: sideB, in: closedGraph) {
                        let externalLines = bypass.lines.filter { $0 != line.id }
                        if !externalLines.isEmpty {
                            suggestedDetourSet.formUnion(externalLines)
                            anyDetourAvailable = true
                        }
                    }
                }
            }

            if allBrokenLegsDetoured {
                anyDetourAvailable = true
                let externalSuggested = lineDetourLines.filter { $0 != line.id }
                suggestedDetourSet.formUnion(externalSuggested)
                maxHopDelta = max(maxHopDelta, lineHopDelta)
                maxDistanceDelta = max(maxDistanceDelta, lineDistanceDelta)
                affectedLines.append(
                    TrackClosureImpact.AffectedLine(
                        id: line.id,
                        name: line.name,
                        isFreight: false,
                        status: .detoured(
                            detourLines: lineDetourLines.sorted(),
                            extraHops: lineHopDelta,
                            extraDistanceMetres: lineDistanceDelta
                        ),
                        brokenStopPairs: brokenPairs
                    )
                )
            } else {
                strandedLineIDs.append(line.id)
                affectedLines.append(
                    TrackClosureImpact.AffectedLine(
                        id: line.id,
                        name: line.name,
                        isFreight: false,
                        status: .stranded,
                        brokenStopPairs: brokenPairs
                    )
                )
            }
        }

        let suggestedDetourLines = suggestedDetourSet.sorted()
        let suggestedDetourNames = suggestedDetourLines.compactMap { openWorld.line(id: $0)?.name }

        // Step 4: Detect cross-line interchange impacts.
        let openComponents = connectedComponents(in: openGraph)
        let closedComponents = connectedComponents(in: closedGraph)
        let affectedIDSet = Set(lineAnalyses.map(\.line.id))
        let severedPassengerAnalyses = lineAnalyses.filter { !$0.line.isFreight && !$0.reroutedOnOwnTrack }

        let crossLineImpacts = detectCrossLineImpacts(
            world: openWorld,
            drivableLines: drivableLines,
            affectedIDSet: affectedIDSet,
            suggestedDetourSet: suggestedDetourSet,
            severedAnalyses: severedPassengerAnalyses,
            openGraph: openGraph,
            closedGraph: closedGraph,
            openComponents: openComponents,
            closedComponents: closedComponents
        )

        // Step 5: Compute impacted station pairs and estimated daily passenger volume.
        let impactedPairs = computeImpactedStationPairs(
            world: openWorld,
            severedAnalyses: severedPassengerAnalyses,
            crossLineImpacts: crossLineImpacts,
            openComponents: openComponents,
            closedComponents: closedComponents
        )

        let estimatedPassengers = estimateDailyPassengers(
            world: world,
            openWorld: openWorld,
            allCurrentlyOpen: allCurrentlyOpen,
            lineAnalyses: lineAnalyses,
            crossLineImpacts: crossLineImpacts
        )

        // Step 6: Overall severity.
        let severity: TrackClosureImpact.Severity
        if !strandedLineIDs.isEmpty || crossLineImpacts.contains(where: \.isStranded) {
            severity = .high
        } else if affectedLines.contains(where: {
            if case .detoured = $0.status { return true }
            return false
        }) {
            severity = .moderate
        } else {
            severity = .low
        }

        return TrackClosureImpact(
            edges: targetEdges,
            severity: severity,
            affectedLines: affectedLines,
            strandedLines: strandedLineIDs.sorted(),
            detourAvailable: anyDetourAvailable,
            suggestedDetourLines: suggestedDetourLines,
            suggestedDetourLineNames: suggestedDetourNames,
            detourHopDelta: maxHopDelta,
            detourDistanceDeltaMetres: maxDistanceDelta,
            crossLineImpacts: crossLineImpacts,
            estimatedDailyPassengers: estimatedPassengers,
            impactedStationPairs: impactedPairs
        )
    }

    // MARK: - Per-Line Open vs Closed Analysis

    private static func analyzeLine(
        _ line: ServiceLine,
        openWorld: GameWorld,
        closedWorld: GameWorld,
        targetSet: Set<TrackEdgeID>
    ) -> LineAnalysis? {
        let openJourneys = openWorld.lineDrivenParts(line.id)?.journeys ?? []
        let openPatternJourneys = line.patterns.indices.flatMap { openWorld.lineDrivenParts(line.id, pattern: $0)?.journeys ?? [] }
        let openLegs = extractLegs(from: openJourneys, line: line)
        let openPatternLegs = extractLegs(from: openPatternJourneys, line: line)

        let affectedBaseLegs = openLegs.filter { !$0.edges.isDisjoint(with: targetSet) }
        let affectedPatternLegs = openPatternLegs.filter { !$0.edges.isDisjoint(with: targetSet) }
        guard !affectedBaseLegs.isEmpty || !affectedPatternLegs.isEmpty else { return nil }

        // Evaluate the line in closedWorld, filtering out any leg that still touches
        // targetSet (which can happen when a train is currently occupying a closing
        // platform edge, allowing `leaving == true` in ServicePath).
        let closedFullJourney = closedWorld.lineJourney(line.id)
        let closedFullLegs = closedFullJourney.map { extractLegs(from: [$0], line: line) } ?? []
        let closedFullValid = !closedFullLegs.isEmpty && closedFullLegs.allSatisfy { $0.edges.isDisjoint(with: targetSet) }

        if closedFullValid && !openJourneys.isEmpty {
            let openDist = openLegs.reduce(Int64(0)) { $0 + $1.distanceUnits }
            let closedDist = closedFullLegs.reduce(Int64(0)) { $0 + $1.distanceUnits }
            let divisor: Int64 = (line.isRing ? 1 : 2) * WorldCoordinate.unitsPerMetre
            let extraMetres = max(0, (closedDist - openDist) / max(1, divisor))
            return LineAnalysis(
                line: line,
                openLegs: openLegs,
                affectedLegs: affectedBaseLegs.isEmpty ? affectedPatternLegs : affectedBaseLegs,
                survivingLegs: closedFullLegs,
                brokenAdjacentPairs: [],
                reroutedOnOwnTrack: true,
                ownTrackExtraMetres: extraMetres
            )
        }

        let closedJourneys = closedWorld.lineDrivenParts(line.id)?.journeys ?? []
        let survivingLegs = extractLegs(from: closedJourneys, line: line)
            .filter { $0.edges.isDisjoint(with: targetSet) }

        // Determine which adjacent stop pairs broke between openWorld and closedWorld.
        let survivingDirected = Set(survivingLegs.map { DirectedStopPair(from: $0.fromIndex, to: $0.toIndex) })
        var seenBroken: Set<UndirectedIndexPair> = []
        var brokenPairs: [(fromIndex: Int, toIndex: Int, baselineMetres: Int64)] = []

        let sourceLegs = affectedBaseLegs.isEmpty ? affectedPatternLegs : affectedBaseLegs
        for leg in sourceLegs {
            let stillRunsForward = survivingDirected.contains(DirectedStopPair(from: leg.fromIndex, to: leg.toIndex))
            let stillRunsReverse = survivingDirected.contains(DirectedStopPair(from: leg.toIndex, to: leg.fromIndex))
            let broken = line.isRing ? !stillRunsForward : !(stillRunsForward && stillRunsReverse)
            guard broken else { continue }
            let key = UndirectedIndexPair(leg.fromIndex, leg.toIndex)
            guard seenBroken.insert(key).inserted else { continue }
            let metres = max(1, leg.distanceUnits / WorldCoordinate.unitsPerMetre)
            brokenPairs.append((fromIndex: key.low, toIndex: key.high, baselineMetres: metres))
        }

        if brokenPairs.isEmpty {
            // Every leg that touched targetSet still has a valid route in closedWorld.
            let openDist = openLegs.reduce(Int64(0)) { $0 + $1.distanceUnits }
            let closedDist = survivingLegs.reduce(Int64(0)) { $0 + $1.distanceUnits }
            let divisor: Int64 = (line.isRing ? 1 : 2) * WorldCoordinate.unitsPerMetre
            let extraMetres = max(0, (closedDist - openDist) / max(1, divisor))
            return LineAnalysis(
                line: line,
                openLegs: openLegs,
                affectedLegs: sourceLegs,
                survivingLegs: survivingLegs,
                brokenAdjacentPairs: [],
                reroutedOnOwnTrack: true,
                ownTrackExtraMetres: extraMetres
            )
        }

        brokenPairs.sort { ($0.fromIndex, $0.toIndex) < ($1.fromIndex, $1.toIndex) }
        return LineAnalysis(
            line: line,
            openLegs: openLegs,
            affectedLegs: sourceLegs,
            survivingLegs: survivingLegs,
            brokenAdjacentPairs: brokenPairs,
            reroutedOnOwnTrack: false,
            ownTrackExtraMetres: 0
        )
    }

    private struct DirectedStopPair: Hashable {
        let from: Int
        let to: Int
    }

    private struct UndirectedIndexPair: Hashable {
        let low: Int
        let high: Int

        init(_ a: Int, _ b: Int) {
            low = min(a, b)
            high = max(a, b)
        }
    }

    private static func extractLegs(from journeys: [LineJourney], line: ServiceLine) -> [DrivenLeg] {
        var result: [DrivenLeg] = []
        for journey in journeys {
            var currentEdge = startEdge(of: journey.start)
            for leg in journey.legs {
                guard leg.from < line.stops.count, leg.to < line.stops.count else { continue }
                var edges: Set<TrackEdgeID> = []
                if leg.path.distance > 0 || leg.path.traversals.isEmpty {
                    edges.insert(currentEdge)
                }
                for traversal in leg.path.traversals {
                    edges.insert(traversal.edge)
                }
                if let last = leg.path.traversals.last {
                    currentEdge = last.edge
                }
                result.append(
                    DrivenLeg(
                        fromIndex: leg.from,
                        toIndex: leg.to,
                        fromStation: line.stops[leg.from],
                        toStation: line.stops[leg.to],
                        distanceUnits: leg.path.distance,
                        edges: edges
                    )
                )
            }
        }
        return result
    }

    private static func startEdge(of position: TrainPosition) -> TrackEdgeID {
        switch position {
        case .onEdge(let traversal, _):
            return traversal.edge
        }
    }

    // MARK: - Passenger Rail Graph & Shortest Detour Search

    private static func buildPassengerGraph(
        world: GameWorld,
        drivableLines: Set<LineID>,
        affectedAnalyses: [LineID: LineAnalysis],
        useClosedLegs: Bool
    ) -> [StationID: [GraphEdge]] {
        var adjacency: [StationID: [GraphEdge]] = [:]
        var activeStations: Set<StationID> = []

        func addUndirected(_ a: StationID, _ b: StationID, line: LineID?, hops: Int, distanceMetres: Int64) {
            guard a != b else { return }
            adjacency[a, default: []].append(GraphEdge(to: b, line: line, hops: hops, distanceMetres: distanceMetres))
            adjacency[b, default: []].append(GraphEdge(to: a, line: line, hops: hops, distanceMetres: distanceMetres))
        }

        for line in world.lines where !line.isFreight && line.stops.count >= 2 && drivableLines.contains(line.id) {
            activeStations.formUnion(line.stops)

            if let analysis = affectedAnalyses[line.id] {
                let legs = useClosedLegs ? analysis.survivingLegs : analysis.openLegs
                var addedPairs: Set<UndirectedPair> = []
                for leg in legs {
                    let pair = UndirectedPair(leg.fromStation, leg.toStation)
                    guard addedPairs.insert(pair).inserted else { continue }
                    let metres = max(1, leg.distanceUnits / WorldCoordinate.unitsPerMetre)
                    addUndirected(leg.fromStation, leg.toStation, line: line.id, hops: 1, distanceMetres: metres)
                }
            } else {
                // Non-affected drivable passenger line: every consecutive stop pair remains active.
                let stopCount = line.stops.count
                for idx in 0..<(stopCount - 1) {
                    let a = line.stops[idx]
                    let b = line.stops[idx + 1]
                    let metres = straightLineMetres(from: a, to: b, in: world)
                    addUndirected(a, b, line: line.id, hops: 1, distanceMetres: metres)
                }
                if line.isRing, stopCount >= 3 {
                    let a = line.stops[stopCount - 1]
                    let b = line.stops[0]
                    let metres = straightLineMetres(from: a, to: b, in: world)
                    addUndirected(a, b, line: line.id, hops: 1, distanceMetres: metres)
                }
            }
        }

        // Transfer groups (interchange complexes).
        for group in world.transferGroups {
            let members = group.stations.filter { activeStations.contains($0) }
            guard members.count >= 2 else { continue }
            for i in 0..<members.count {
                for j in (i + 1)..<members.count {
                    let a = members[i]
                    let b = members[j]
                    addUndirected(a, b, line: nil, hops: 0, distanceMetres: straightLineMetres(from: a, to: b, in: world))
                }
            }
        }

        // Walking transfers between nearby active stations (bounded by GameCore's maximum walk).
        let walkLimitUnits = GameWorld.walkingTransferMetres * WorldCoordinate.unitsPerMetre
        let stationList = activeStations.sorted().compactMap { world.station(id: $0) }
        for i in 0..<stationList.count {
            let sA = stationList[i]
            for j in (i + 1)..<stationList.count {
                let sB = stationList[j]
                if abs(sA.point.x - sB.point.x) >= walkLimitUnits || abs(sA.point.y - sB.point.y) >= walkLimitUnits {
                    continue
                }
                if world.walkingTransfer(from: sA.id, to: sB.id) != nil {
                    let metres = straightLineMetres(sA.point, sB.point)
                    addUndirected(sA.id, sB.id, line: nil, hops: 0, distanceMetres: metres)
                }
            }
        }

        // Sort adjacency deterministically for reproducible tie-breaking.
        for key in adjacency.keys {
            adjacency[key]?.sort { lhs, rhs in
                if lhs.to != rhs.to { return lhs.to < rhs.to }
                if (lhs.line?.rawValue ?? -1) != (rhs.line?.rawValue ?? -1) {
                    return (lhs.line?.rawValue ?? -1) < (rhs.line?.rawValue ?? -1)
                }
                return lhs.distanceMetres < rhs.distanceMetres
            }
        }
        return adjacency
    }

    private static func shortestDetour(
        from start: StationID,
        to goal: StationID,
        in graph: [StationID: [GraphEdge]]
    ) -> DetourResult? {
        shortestBypass(from: [start], to: [goal], in: graph)
    }

    private struct PathCost: Comparable {
        let hops: Int
        let distanceMetres: Int64

        static func < (lhs: PathCost, rhs: PathCost) -> Bool {
            if lhs.hops != rhs.hops { return lhs.hops < rhs.hops }
            return lhs.distanceMetres < rhs.distanceMetres
        }
    }

    private struct SearchState: Hashable {
        let station: StationID
        let usedRail: Bool
        let lastWasTransfer: Bool
    }

    /// Deterministic Dijkstra across the surviving rail graph from any station
    /// in `sources` to any station in `targets`, requiring at least one rail leg
    /// (`usedRail == true`) and disallowing consecutive walk/transfer edges.
    private static func shortestBypass(
        from sources: Set<StationID>,
        to targets: Set<StationID>,
        in graph: [StationID: [GraphEdge]]
    ) -> DetourResult? {
        guard !sources.isEmpty, !targets.isEmpty else { return nil }
        var dist: [SearchState: PathCost] = [:]
        var previous: [SearchState: (state: SearchState, line: LineID?)] = [:]
        var frontier: [SearchState] = []

        for source in sources.sorted() {
            let start = SearchState(station: source, usedRail: false, lastWasTransfer: false)
            dist[start] = PathCost(hops: 0, distanceMetres: 0)
            frontier.append(start)
        }

        var settled: Set<SearchState> = []
        var bestTarget: SearchState?

        while !frontier.isEmpty {
            // Pick minimum (cost, stationID, usedRail, lastWasTransfer) deterministically.
            var bestIdx = 0
            for idx in 1..<frontier.count {
                let a = frontier[idx]
                let b = frontier[bestIdx]
                let ca = dist[a]!
                let cb = dist[b]!
                if ca < cb || (ca == cb && (a.station, a.usedRail ? 1 : 0, a.lastWasTransfer ? 1 : 0) < (b.station, b.usedRail ? 1 : 0, b.lastWasTransfer ? 1 : 0)) {
                    bestIdx = idx
                }
            }
            let current = frontier.remove(at: bestIdx)
            guard settled.insert(current).inserted else { continue }
            let currentCost = dist[current]!

            if current.usedRail && targets.contains(current.station) && !sources.contains(current.station) {
                bestTarget = current
                break
            }

            for edge in graph[current.station] ?? [] {
                let isTransfer = (edge.line == nil)
                if isTransfer && current.lastWasTransfer { continue }
                let nextState = SearchState(
                    station: edge.to,
                    usedRail: current.usedRail || !isTransfer,
                    lastWasTransfer: isTransfer
                )
                guard !settled.contains(nextState) else { continue }
                let nextCost = PathCost(
                    hops: currentCost.hops + edge.hops,
                    distanceMetres: currentCost.distanceMetres + edge.distanceMetres
                )
                if let existing = dist[nextState], existing <= nextCost {
                    continue
                }
                dist[nextState] = nextCost
                previous[nextState] = (current, edge.line)
                frontier.append(nextState)
            }
        }

        guard let target = bestTarget, let finalCost = dist[target] else { return nil }
        var linesUsed: Set<LineID> = []
        var cursor = target
        while let prev = previous[cursor] {
            if let line = prev.line {
                linesUsed.insert(line)
            }
            cursor = prev.state
        }
        return DetourResult(
            lines: linesUsed.sorted(),
            hops: finalCost.hops,
            distanceMetres: finalCost.distanceMetres
        )
    }

    private static func splitSides(
        of line: ServiceLine,
        survivingLegs: [DrivenLeg],
        seedA: StationID,
        seedB: StationID
    ) -> (Set<StationID>, Set<StationID>) {
        var adj: [StationID: [StationID]] = [:]
        for leg in survivingLegs {
            adj[leg.fromStation, default: []].append(leg.toStation)
            adj[leg.toStation, default: []].append(leg.fromStation)
        }
        func flood(from seed: StationID) -> Set<StationID> {
            var visited: Set<StationID> = [seed]
            var queue = [seed]
            while !queue.isEmpty {
                let cur = queue.removeFirst()
                for next in adj[cur] ?? [] where visited.insert(next).inserted {
                    queue.append(next)
                }
            }
            return visited
        }
        let sideA = flood(from: seedA)
        let sideB = flood(from: seedB).subtracting(sideA)
        return (sideA, sideB)
    }

    private static func connectedComponents(in graph: [StationID: [GraphEdge]]) -> [StationID: Int] {
        var component: [StationID: Int] = [:]
        var nextID = 0
        for station in graph.keys.sorted() where component[station] == nil {
            var queue = [station]
            component[station] = nextID
            while !queue.isEmpty {
                let cur = queue.removeFirst()
                for edge in graph[cur] ?? [] where component[edge.to] == nil {
                    component[edge.to] = nextID
                    queue.append(edge.to)
                }
            }
            nextID += 1
        }
        return component
    }

    // MARK: - Cross-Line Interchange Impact

    private static func detectCrossLineImpacts(
        world: GameWorld,
        drivableLines: Set<LineID>,
        affectedIDSet: Set<LineID>,
        suggestedDetourSet: Set<LineID>,
        severedAnalyses: [LineAnalysis],
        openGraph: [StationID: [GraphEdge]],
        closedGraph: [StationID: [GraphEdge]],
        openComponents: [StationID: Int],
        closedComponents: [StationID: Int]
    ) -> [TrackClosureImpact.CrossLineImpact] {
        guard !severedAnalyses.isEmpty else { return [] }

        // Map every station to stations reachable by transfer (same station, transfer group, or walk).
        var transferNeighbors: [StationID: Set<StationID>] = [:]
        for (station, edges) in openGraph {
            transferNeighbors[station, default: []].insert(station)
            for edge in edges where edge.line == nil {
                transferNeighbors[station, default: []].insert(edge.to)
            }
        }

        var impacts: [TrackClosureImpact.CrossLineImpact] = []

        for other in world.lines where !other.isFreight && drivableLines.contains(other.id) && !affectedIDSet.contains(other.id) {
            let otherStops = Set(other.stops)
            var interchanges: Set<StationID> = []
            var isStranded = false
            var isDetoured = false

            for analysis in severedAnalyses {
                let severedStops = Set(analysis.line.stops)
                var sharedWithThisLine: Set<StationID> = []
                for stop in otherStops {
                    if severedStops.contains(stop) {
                        sharedWithThisLine.insert(stop)
                    } else if let neighbors = transferNeighbors[stop], !neighbors.isDisjoint(with: severedStops) {
                        sharedWithThisLine.insert(stop)
                    }
                }
                guard !sharedWithThisLine.isEmpty else { continue }
                interchanges.formUnion(sharedWithThisLine)

                // Check whether any stop on the severed line that used to reach `other`
                // is now disconnected from `other` in closedWorld.
                let otherClosedComponents = Set(otherStops.compactMap { closedComponents[$0] })
                let otherOpenComponents = Set(otherStops.compactMap { openComponents[$0] })

                for stopOnSevered in severedStops {
                    guard let openComp = openComponents[stopOnSevered], otherOpenComponents.contains(openComp) else {
                        continue
                    }
                    if let closedComp = closedComponents[stopOnSevered], otherClosedComponents.contains(closedComp) {
                        // Still connected — check if it required a detour across a broken leg.
                        if !suggestedDetourSet.contains(other.id) && !sharedWithThisLine.contains(stopOnSevered) {
                            let lineComp = lineSurvivingComponents(analysis.line, survivingLegs: analysis.survivingLegs)
                            let interchangeLineComps = Set(
                                sharedWithThisLine.flatMap { transferNeighbors[$0] ?? [$0] }
                                    .compactMap { lineComp[$0] }
                            )
                            if let stopLineComp = lineComp[stopOnSevered], !interchangeLineComps.contains(stopLineComp) {
                                isDetoured = true
                            }
                        }
                    } else {
                        isStranded = true
                    }
                }
            }

            if isStranded || isDetoured {
                impacts.append(
                    TrackClosureImpact.CrossLineImpact(
                        id: other.id,
                        name: other.name,
                        interchangeStations: interchanges.sorted(),
                        isStranded: isStranded
                    )
                )
            }
        }

        return impacts.sorted { $0.id < $1.id }
    }

    private static func lineSurvivingComponents(
        _ line: ServiceLine,
        survivingLegs: [DrivenLeg]
    ) -> [StationID: Int] {
        var adj: [StationID: [StationID]] = [:]
        for leg in survivingLegs {
            adj[leg.fromStation, default: []].append(leg.toStation)
            adj[leg.toStation, default: []].append(leg.fromStation)
        }
        var comp: [StationID: Int] = [:]
        var nextID = 0
        for stop in line.stops where comp[stop] == nil {
            var queue = [stop]
            comp[stop] = nextID
            while !queue.isEmpty {
                let cur = queue.removeFirst()
                for next in adj[cur] ?? [] where comp[next] == nil {
                    comp[next] = nextID
                    queue.append(next)
                }
            }
            nextID += 1
        }
        return comp
    }

    // MARK: - Impacted Station Pairs & Daily Passenger Volume

    private static func computeImpactedStationPairs(
        world: GameWorld,
        severedAnalyses: [LineAnalysis],
        crossLineImpacts: [TrackClosureImpact.CrossLineImpact],
        openComponents: [StationID: Int],
        closedComponents: [StationID: Int]
    ) -> Int {
        var pairs: Set<UndirectedPair> = []

        for analysis in severedAnalyses {
            let line = analysis.line
            let lineComp = lineSurvivingComponents(line, survivingLegs: analysis.survivingLegs)
            let stops = Array(Set(line.stops)).sorted()
            for i in 0..<stops.count {
                let a = stops[i]
                for j in (i + 1)..<stops.count {
                    let b = stops[j]
                    if lineComp[a] != lineComp[b] {
                        pairs.insert(UndirectedPair(a, b))
                    }
                }
            }

            // Include cross-line station pairs whose transfer path was severed or forced onto detour.
            for cross in crossLineImpacts {
                guard let otherLine = world.line(id: cross.id) else { continue }
                let interchangeSet = Set(cross.interchangeStations)
                let otherStops = otherLine.stops.filter { !interchangeSet.contains($0) }
                let severedOnOtherSide = stops.filter { stop in
                    guard let openA = openComponents[stop] else { return false }
                    return cross.interchangeStations.contains { ic in
                        openComponents[ic] == openA && (
                            closedComponents[stop] != closedComponents[ic]
                                || lineComp[stop] != lineComp[ic]
                        )
                    }
                }
                for a in severedOnOtherSide {
                    for b in otherStops where a != b {
                        pairs.insert(UndirectedPair(a, b))
                    }
                }
            }
        }

        return pairs.count
    }

    private static func estimateDailyPassengers(
        world: GameWorld,
        openWorld: GameWorld,
        allCurrentlyOpen: Bool,
        lineAnalyses: [LineAnalysis],
        crossLineImpacts: [TrackClosureImpact.CrossLineImpact]
    ) -> Int64 {
        let passengerAnalyses = lineAnalyses.filter { !$0.line.isFreight }
        guard !passengerAnalyses.isEmpty else { return 0 }

        // Priority 1: Exact planned passenger leg flows when the passenger plan is cached.
        if allCurrentlyOpen, world.keepsPassengerPlan, let flows = world.plannedPassengerLegFlows(), !flows.isEmpty {
            let byLine = Dictionary(uniqueKeysWithValues: passengerAnalyses.map { ($0.line.id, $0) })
            var total: Int64 = 0
            for flow in flows {
                guard let analysis = byLine[flow.line] else { continue }
                if legCrossesAffectedSpan(from: flow.from, to: flow.to, analysis: analysis) {
                    total += flow.hourly.reduce(0, +)
                }
            }
            if total > 0 { return total }
        }

        // Priority 2: Recorded line daily boardings from line accounts (yesterday or current day).
        var accountsTotal: Int64 = 0
        for analysis in passengerAnalyses {
            let boardings = world.lineYesterday(analysis.line.id)?.boardings
                ?? world.lineDays(analysis.line.id).last?.tally.boardings
                ?? 0
            guard boardings > 0 else { continue }
            let share = affectedPairShare(of: analysis)
            accountsTotal += Int64((Double(boardings) * share).rounded())
        }
        if accountsTotal > 0 { return accountsTotal }

        // Priority 3: Fast proportional demand estimate directly from station dailyTrips.
        var demandTotal: Int64 = 0
        var seenStations: Set<StationID> = []
        for analysis in passengerAnalyses {
            let line = analysis.line
            let stops = Array(Set(line.stops)).sorted()
            guard stops.count >= 2 else { continue }

            // Partition stops by removing the legs that touched targetSet.
            let components = stopComponentsWithoutAffectedLegs(analysis)
            var componentDemand: [Int: Int64] = [:]
            var totalDemand: Int64 = 0
            for stop in stops {
                let d = openWorld.stationDemand(of: stop)?.dailyTrips ?? 0
                if let c = components[stop] {
                    componentDemand[c, default: 0] += d
                }
                totalDemand += d
            }

            if totalDemand > 0 {
                if componentDemand.count >= 2 {
                    for stop in stops {
                        let d = openWorld.stationDemand(of: stop)?.dailyTrips ?? 0
                        guard d > 0, let c = components[stop] else { continue }
                        let otherTotal = totalDemand - d
                        let acrossTotal = totalDemand - (componentDemand[c] ?? 0)
                        if otherTotal > 0 && acrossTotal > 0 {
                            demandTotal += d * acrossTotal / otherTotal
                        }
                    }
                } else {
                    // Ring or loop where removing one leg keeps the line's stops in 1 component:
                    // approximate the single-leg share as 1 / stopCount of total demand.
                    demandTotal += max(1, totalDemand / Int64(stops.count))
                }
            }

            // Include cross-line demand from stranded/detoured interchange lines.
            seenStations.formUnion(stops)
            for cross in crossLineImpacts where cross.isStranded {
                guard let otherLine = openWorld.line(id: cross.id) else { continue }
                let otherDemand = otherLine.stops
                    .filter { !seenStations.contains($0) }
                    .reduce(Int64(0)) { $0 + (openWorld.stationDemand(of: $1)?.dailyTrips ?? 0) }
                guard otherDemand > 0, totalDemand > 0 else { continue }
                let interchangeComps = Set(cross.interchangeStations.compactMap { components[$0] })
                let severedDemand = stops
                    .filter { stop in
                        guard let c = components[stop] else { return false }
                        return !interchangeComps.contains(c)
                    }
                    .reduce(Int64(0)) { $0 + (openWorld.stationDemand(of: $1)?.dailyTrips ?? 0) }
                let combined = totalDemand + otherDemand
                if severedDemand > 0 && combined > 0 {
                    demandTotal += (severedDemand * otherDemand * 2) / combined
                }
            }
        }

        if demandTotal > 0 { return demandTotal }

        // Final fallback: waiting passengers currently at affected stations.
        var waiting: Int64 = 0
        for stationID in seenStations {
            waiting += world.waitingPassengers(at: stationID).reduce(0) { $0 + $1.count }
        }
        return waiting
    }

    private static func legCrossesAffectedSpan(from: StationID, to: StationID, analysis: LineAnalysis) -> Bool {
        let stops = analysis.line.stops
        guard let iFrom = stops.firstIndex(of: from), let iTo = stops.firstIndex(of: to), iFrom != iTo else {
            return false
        }
        let low = min(iFrom, iTo)
        let high = max(iFrom, iTo)
        return analysis.affectedLegs.contains { leg in
            let legLow = min(leg.fromIndex, leg.toIndex)
            let legHigh = max(leg.fromIndex, leg.toIndex)
            if analysis.line.isRing && legHigh - legLow > 1 {
                // Wrap-around ring leg between last stop and first stop.
                return true
            }
            return legLow >= low && legHigh <= high
        }
    }

    private static func affectedPairShare(of analysis: LineAnalysis) -> Double {
        let stops = Array(Set(analysis.line.stops))
        let n = stops.count
        guard n >= 2 else { return 1.0 }
        let comps = stopComponentsWithoutAffectedLegs(analysis)
        let totalPairs = n * (n - 1) / 2
        guard totalPairs > 0 else { return 1.0 }
        var crossingPairs = 0
        for i in 0..<n {
            for j in (i + 1)..<n where comps[stops[i]] != comps[stops[j]] {
                crossingPairs += 1
            }
        }
        if crossingPairs == 0 {
            return 1.0 / Double(n)
        }
        return Double(crossingPairs) / Double(totalPairs)
    }

    private static func stopComponentsWithoutAffectedLegs(_ analysis: LineAnalysis) -> [StationID: Int] {
        let affectedIndexPairs = Set(analysis.affectedLegs.map { UndirectedIndexPair($0.fromIndex, $0.toIndex) })
        let line = analysis.line
        var adj: [StationID: [StationID]] = [:]
        for idx in 0..<(line.stops.count - 1) {
            guard !affectedIndexPairs.contains(UndirectedIndexPair(idx, idx + 1)) else { continue }
            let a = line.stops[idx]
            let b = line.stops[idx + 1]
            adj[a, default: []].append(b)
            adj[b, default: []].append(a)
        }
        if line.isRing && line.stops.count >= 3 {
            let last = line.stops.count - 1
            if !affectedIndexPairs.contains(UndirectedIndexPair(0, last)) {
                let a = line.stops[last]
                let b = line.stops[0]
                adj[a, default: []].append(b)
                adj[b, default: []].append(a)
            }
        }
        var comp: [StationID: Int] = [:]
        var nextID = 0
        for stop in line.stops where comp[stop] == nil {
            var queue = [stop]
            comp[stop] = nextID
            while !queue.isEmpty {
                let cur = queue.removeFirst()
                for next in adj[cur] ?? [] where comp[next] == nil {
                    comp[next] = nextID
                    queue.append(next)
                }
            }
            nextID += 1
        }
        return comp
    }

    // MARK: - Geometry Helpers

    private static func straightLineMetres(from a: StationID, to b: StationID, in world: GameWorld) -> Int64 {
        guard let pA = world.station(id: a)?.point, let pB = world.station(id: b)?.point else {
            return 1
        }
        return straightLineMetres(pA, pB)
    }

    private static func straightLineMetres(_ a: PlanPoint, _ b: PlanPoint) -> Int64 {
        let dx = Double(a.x - b.x)
        let dy = Double(a.y - b.y)
        let units = (dx * dx + dy * dy).squareRoot()
        return max(1, Int64((units / Double(WorldCoordinate.unitsPerMetre)).rounded()))
    }
}
