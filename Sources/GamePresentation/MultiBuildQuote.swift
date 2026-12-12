import GameCore

/// A disposable construction estimate (decision 1311). Only successful, distinct
/// steps appear in ``items``. Requote against the current world before building.
public struct MultiBuildQuote: Equatable, Sendable {
    /// Local to one draft. Never a node, edge or station number in the game.
    public struct DraftID: Hashable, Sendable {
        public let value: Int
        public init(_ value: Int) { self.value = value }
    }

    public enum Track: Hashable, Sendable {
        case existing(TrackEdgeID)
        case draft(DraftID)
    }

    public struct Platform: Hashable, Sendable {
        public let track: Track
        public let start: Int64
        public let end: Int64

        public init(on track: Track, from start: Int64, to end: Int64) {
            self.track = track
            self.start = start
            self.end = end
        }
    }

    public enum Work: Hashable, Sendable {
        /// A continuation shares the preceding stretch's end node.
        case track(PlayerCommand.TrackStretch, after: DraftID? = nil)
        /// A new station and its platforms form one item, even on double track.
        case station(name: String, at: PlanPoint, platforms: [Platform] = [])
        /// A single diagonal between two turnouts, at distances along the tracks.
        case crossover(from: Track, start: Int64, to: Track, end: Int64, structure: TrackStructure = .automatic)
        /// A drawing guide. It neither reserves an ID nor creates track.
        case helperCenterline
    }

    public struct Step: Hashable, Sendable {
        public let id: DraftID
        public let work: Work

        public init(id: DraftID, _ work: Work) {
            self.id = id
            self.work = work
        }
    }

    public struct Item: Equatable, Sendable {
        /// Zero-based in the original selection, even after reordering.
        public let stepIndex: Int
        public let id: DraftID
        /// The decrease in balance for the entire step.
        public let cost: Money
        public let cumulativeCost: Money
        public let shortfall: Money
    }

    public struct Blockage: Equatable, Sendable {
        public enum Reason: Equatable, Sendable {
            case construction(GameError)
            case missingTrack(DraftID)
            case cyclicDependency(DraftID)
            case conflictingID(DraftID)
        }

        public let stepIndex: Int
        public let reason: Reason
    }

    /// The caller's world revision, scoped to the session that supplied it.
    public let revision: Int
    public let cash: Money
    public let items: [Item]
    /// The first step that could not be priced. Totals cover the successful prefix.
    public let failure: Blockage?
    public var totalCost: Money { items.last?.cumulativeCost ?? .zero }
    public var shortfall: Money { items.last?.shortfall ?? .zero }

    /// Insufficient cash prevents a live build but does not truncate a quote.
    public var firstBlockingError: Blockage? {
        guard let item = items.first(where: { $0.shortfall > .zero }) else { return failure }
        return Blockage(stepIndex: item.stepIndex, reason: .construction(
            .insufficientFunds(required: item.cumulativeCost, available: cash)
        ))
    }

    public init(steps: [Step], in world: GameWorld, revision: Int, heights: HeightGrid? = nil) {
        self.revision = revision
        cash = world.economy.balance
        var preview = world.trackPreviewCopy()
        var priced: [Item] = []
        var failure: Blockage?
        var first: [DraftID: Int] = [:]
        for (index, step) in steps.enumerated() where step.work != .helperCenterline && first[step.id] == nil {
            first[step.id] = index
        }

        // Visit prerequisites immediately before their first use. The stack,
        // never dictionary iteration, determines the order and the first error.
        var pending = Array(steps.indices.reversed())
        var visiting: Set<Int> = []
        var complete: Set<Int> = []
        var built: [Work: DraftID] = [:]
        var tracks: [DraftID: (edge: TrackEdgeID, to: TrackNodeID)] = [:]
        var pieces = TrackPieces()
        while let index = pending.last {
            let step = steps[index]
            if step.work == .helperCenterline || complete.contains(index) {
                pending.removeLast()
                continue
            }
            if let original = first[step.id], steps[original].work != step.work {
                failure = Blockage(stepIndex: index, reason: .conflictingID(step.id))
                break
            }
            if let id = step.work.dependencies.first(where: { tracks[$0] == nil }) {
                guard let source = first[id], steps[source].work.producesTrack else {
                    failure = Blockage(stepIndex: index, reason: .missingTrack(id))
                    break
                }
                visiting.insert(index)
                guard !visiting.contains(source) else {
                    failure = Blockage(stepIndex: index, reason: .cyclicDependency(id))
                    break
                }
                pending.append(source)
                continue
            }
            pending.removeLast()
            visiting.remove(index)
            complete.insert(index)

            do throws(GameError) {
                // Resolve aliases before comparing work. In particular, do not
                // try to split the same two edges twice for a repeated crossover.
                let work = try step.work.resolved(using: tracks, in: world, preview: preview)
                if let original = built[work] {
                    tracks[step.id] = tracks[original]
                    continue
                }
                let before = preview.economy.balance
                tracks[step.id] = try work.build(in: &preview, heights: heights, pieces: &pieces)
                built[work] = step.id
                let cost = before - preview.economy.balance
                let total = (priced.last?.cumulativeCost ?? .zero) + cost
                let gap = total.amount.subtractingReportingOverflow(cash.amount)
                let shortfall = world.economy.canAfford(total) ? Money.zero : Money(gap.overflow ? .max : gap.partialValue)
                priced.append(Item(stepIndex: index, id: step.id, cost: cost, cumulativeCost: total, shortfall: shortfall))
            } catch {
                // A failed compound step may have spent money on the copy.
                // Discard it without including any of that step in the total.
                failure = Blockage(stepIndex: index, reason: .construction(error))
                break
            }
        }
        self.items = priced
        self.failure = failure
    }
}

private extension MultiBuildQuote.Work {
    var producesTrack: Bool {
        switch self {
        case .track, .crossover: true
        case .station, .helperCenterline: false
        }
    }

    var dependencies: [MultiBuildQuote.DraftID] {
        let references: [MultiBuildQuote.Track]
        switch self {
        case .track(_, let after): return after.map { [$0] } ?? []
        case .station(_, _, let platforms): references = platforms.map(\.track)
        case .crossover(let from, _, let to, _, _): references = [from, to]
        case .helperCenterline: return []
        }
        return references.compactMap { if case .draft(let id) = $0 { id } else { nil } }
    }

    func resolved(
        using tracks: [MultiBuildQuote.DraftID: (edge: TrackEdgeID, to: TrackNodeID)],
        in original: GameWorld, preview: GameWorld
    ) throws(GameError) -> Self {
        func resolve(_ track: MultiBuildQuote.Track) throws(GameError) -> MultiBuildQuote.Track {
            switch track {
            case .existing(let edge):
                guard original.network.edge(edge) != nil else { throw .unknownTrackEdge(edge) }
                return track
            case .draft(let id):
                guard let built = tracks[id] else { throw .invalidTrackGeometry }
                return .existing(built.edge)
            }
        }
        switch self {
        case .track(let stretch, let after):
            // Raw anchors must belong to the input world. A guessed number
            // must never bind to a node or edge just allocated on the copy.
            for anchor in [stretch.start, stretch.end] {
                switch anchor {
                case .node(let id) where original.network.node(id) == nil: throw .unknownTrackNode(id)
                case .track(let place) where original.network.edge(place.edge) == nil: throw .unknownTrackEdge(place.edge)
                default: break
                }
            }
            guard let after else { return self }
            guard let node = tracks[after]?.to, case .point = stretch.start,
                  preview.network.node(node)?.position == stretch.from else { throw .invalidTrackGeometry }
            return .track(stretch.starting(at: node))
        case .station(let name, let point, let platforms):
            var resolved: [MultiBuildQuote.Platform] = []
            var seen: Set<MultiBuildQuote.Platform> = []
            for platform in platforms {
                let span = MultiBuildQuote.Platform(on: try resolve(platform.track), from: platform.start, to: platform.end)
                if seen.insert(span).inserted { resolved.append(span) }
            }
            return .station(name: name, at: point, platforms: resolved)
        case .crossover(let from, let start, let to, let end, let structure):
            return .crossover(from: try resolve(from), start: start, to: try resolve(to), end: end, structure: structure)
        case .helperCenterline: return self
        }
    }

    func build(
        in world: inout GameWorld, heights: HeightGrid?, pieces: inout TrackPieces
    ) throws(GameError) -> (edge: TrackEdgeID, to: TrackNodeID)? {
        let stretch: PlayerCommand.TrackStretch
        switch self {
        case .track(let plan, _):
            stretch = plan
        case .station(let name, let point, let platforms):
            let station = try world.buildStation(named: name, at: point)
            for platform in platforms {
                guard case .existing(let edge) = platform.track else { throw .invalidPlatform }
                let start = pieces.point(on: edge, at: platform.start)
                let end = pieces.point(on: edge, at: platform.end, ending: true)
                guard start.edge == end.edge else { throw .invalidPlatform }
                try world.addTrackPlatform(station.id, on: start.edge, from: start.distance, to: end.distance)
            }
            return nil
        case .crossover(.existing(let a), let start, .existing(let b), let end, let structure):
            // The same tangents, survey and two splits as the network tool's
            // single crossover (DoubleTrackCrossover).
            let first = pieces.point(on: a, at: start)
            let last = pieces.point(on: b, at: end)
            guard a != b, let from = world.position(of: .track(first), height: 0),
                  let to = world.position(of: .track(last), height: 0),
                  let leaving = world.joiningDirection(at: first, toward: to.plan),
                  let arriving = world.joiningDirection(at: last, toward: from.plan),
                  let curve = NetworkBuilding.curve(from: from.plan, leaving: leaving, to: to.plan, leaving: arriving),
                  let geometry = TrackGeometry(from: from, to: to, curve: curve)
            else { throw .invalidTrackGeometry }
            let plan = EdgePlan(start: .track(first), end: .track(last), from: from, to: to, curve: curve,
                                profile: .uniform, geometry: geometry, joinsStart: true, joinsEnd: true)
            stretch = plan.stretch(structure: structure)
        case .crossover, .helperCenterline:
            throw .invalidTrackGeometry
        }
        return try pieces.build(stretch, in: &world, heights: heights)
    }
}

/// Splitting an edge retires its ID. Follow just its two replacements, so
/// another crossover or platform cannot jump to a neighbouring track.
private struct TrackPieces {
    // Both ends of a single stretch can split the same edge.
    private typealias Cut = (at: Int64, before: TrackEdgeID, after: TrackEdgeID)
    private var splits: [TrackEdgeID: [Cut]] = [:]

    func point(on edge: TrackEdgeID, at distance: Int64, ending: Bool = false) -> NetworkEdgePoint {
        var edge = edge
        var distance = distance
        while let cuts = splits[edge], let first = cuts.first {
            if let cut = cuts.last(where: { distance > $0.at || (!ending && distance == $0.at) }) {
                distance -= cut.at
                edge = cut.after
            } else {
                edge = first.before
            }
        }
        return NetworkEdgePoint(edge: edge, distance: distance)
    }

    mutating func build(
        _ stretch: PlayerCommand.TrackStretch, in world: inout GameWorld, heights: HeightGrid?
    ) throws(GameError) -> (edge: TrackEdgeID, to: TrackNodeID) {
        func source(_ anchor: NetworkAnchor) -> (NetworkEdgePoint, TrackGeometry)? {
            guard case .track(let place) = anchor else { return nil }
            let current = point(on: place.edge, at: place.distance)
            guard let geometry = world.trackGeometry(of: current.edge) else { return nil }
            return (current, geometry)
        }
        let start = source(stretch.start)
        let end = source(stretch.end)
        // Pass the exact replacement IDs to the command. Its fallback for
        // retired edges searches by position, ambiguous at grade separations.
        let plan = PlayerCommand.TrackStretch(
            start: start.map { .track($0.0) } ?? stretch.start, end: end.map { .track($0.0) } ?? stretch.end,
            from: stretch.from, to: stretch.to, curve: stretch.curve, profile: stretch.profile,
            structure: stretch.structure, ground: stretch.ground, mountain: stretch.mountain,
            system: stretch.system, gauge: stretch.gauge
        )
        let built = try plan.build(in: &world, heights: heights)
        guard let edge = world.network.edge(built.edge) else { throw .unknownTrackEdge(built.edge) }
        for (source, nodeID) in [(start, edge.from), (end, edge.to)] {
            guard let (place, geometry) = source, let node = world.network.node(nodeID) else { continue }
            let parts = node.ends.compactMap { world.network.edge($0.edge) }.filter { $0.id != built.edge }
            guard let before = parts.first(where: { $0.to == nodeID }),
                  let after = parts.first(where: { $0.from == nodeID }) else { throw .invalidTrackGeometry }
            // A curve splits at a sampled point. A straight splits exactly
            // at the requested distance.
            let sample = geometry.points.firstIndex { $0.plan == node.position.plan }
            let distance = sample.map { geometry.distances[$0] } ?? place.distance
            splits[place.edge, default: []].append((distance, before.id, after.id))
            splits[place.edge]?.sort { $0.at < $1.at }
        }
        return built
    }
}

extension GameSession {
    /// For detecting stale estimates within this session, including after a tick.
    public var buildQuoteRevision: Int { worldRevision }

    /// Capture the world and its revision together.
    public func multiBuildQuote(_ steps: [MultiBuildQuote.Step]) -> MultiBuildQuote {
        MultiBuildQuote(steps: steps, in: world, revision: buildQuoteRevision, heights: heights)
    }
}
