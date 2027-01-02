// Service paths (Phase 4.5 Stage S5, ARCHITECTURE decision 31): the form a
// service's route takes, and the adapters services plan with: where a
// station's trains stop, the route there, how a route becomes a train's
// movement (`follow` and `stand` in GameWorld.swift, the only file that sets
// trains), and where a train and its body are after turning round or
// following a route. Timetables, dwells, repeats, lines, dispatch and
// patterns are written on top of these. (Until Stage F3c they also told the
// grid and the track network apart; the grid went, decision 51.)

/// A path for a train (Phase 4.5 Stage S5): the edges its head enters after
/// the one it is on, in order, where it stops on the last of them, and how
/// far that is.
///
/// The form a route to a station takes (see
/// ``GameWorld/path(from:toStation:length:)``), what a service
/// gives a train to follow, and what a line's journey is made of (see
/// ``LineLeg``). It is topology only: traversals and integer distances, no
/// geometry. A train keeps its path in its ``TrainMovement``; this value is
/// not saved.
///
/// Like ``TrainPosition``, the struct accepts any values. Validity is checked
/// where a path enters a world:
/// ``GameWorld/setTrainContinuation(_:along:stoppingAt:)`` takes its
/// traversals and end.
public struct TrainPath: Hashable, Sendable {
    /// The traversals the head enters, in order, after the edge it is on.
    /// Empty when it stops on the edge it is on.
    public let traversals: [TrackTraversal]
    /// How far along the last traversal (or, when there are none, the one
    /// the train is on) the head stops, measured from where that traversal
    /// starts, or `nil` at its end.
    public let end: Int64?
    /// How far the head travels to get there, in world units: the rest of
    /// the edge it is on, every traversal in between in full, and the last
    /// one up to where it stops. Exact integers.
    public let distance: Int64

    public init(traversals: [TrackTraversal], end: Int64?, distance: Int64) {
        self.traversals = traversals
        self.end = end
        self.distance = distance
    }
}

/// Where a train stands and how its body lies (Stage S5): its head, its
/// body and its length. What services plan from.
struct TrainPlacement: Hashable, Sendable {
    var position: TrainPosition
    /// The body (see ``Train/trailEdges``).
    var trailEdges: [TrackEdgeID]
    let length: Int64
}

extension Train {
    /// Where the train stands, or `nil` while it is unplaced.
    var placement: TrainPlacement? {
        position.map { TrainPlacement(position: $0, trailEdges: trailEdges, length: length) }
    }
}

extension GameWorld {
    // MARK: - Where trains stop (resolvePlatforms)

    /// Where a train stops for a platform on the track network (Stage S5):
    /// with its head at the far end of the platform the way it travels, its
    /// body behind.
    struct Berth: Hashable {
        let traversal: TrackTraversal
        let offset: Int64
    }

    /// The berths station `id` has on the track network for a train
    /// `length` long (Stage S5): for each of its platforms that the train
    /// fits (`length <= end − start`), in order along the track, the head
    /// at the platform's `end` travelling its edge forward, then at its
    /// `start` travelling backward (`L − start` along that way, `L` the
    /// edge's length). Always above 0, so a train with a body can stop at
    /// any of them; at the end of an edge, a berth is the node, written as
    /// the end of that edge. Empty for an unknown station.
    func berths(of id: StationID, length: Int64) -> [Berth] {
        network.platforms(of: id).flatMap { platform -> [Berth] in
            guard platform.length >= length, let edge = network.edge(platform.edge) else { return [] }
            return [
                Berth(traversal: TrackTraversal(edge: platform.edge, direction: .forward), offset: platform.end),
                Berth(traversal: TrackTraversal(edge: platform.edge, direction: .backward), offset: edge.length - platform.start),
            ]
        }
    }

    // MARK: - Routes to stations (resolveRoute)

    /// The shortest path that takes a train `length` long at `start` to
    /// where it stops for the station `id` (Stage S5), or `nil` if there is
    /// none: the route every service and line takes to a station.
    ///
    /// It ends at a berth of one of the station's platforms that the train
    /// fits: its head at the platform's far end the way it travels (see
    /// ``TrackPlatform``). It is the shortest exact distance to any such
    /// berth; among paths of that distance, the one whose choices come first
    /// step by step, with a berth ahead on the same traversal before a turn
    /// and turns in ascending edge order at each node, as
    /// ``route(from:to:)`` does. With ``keepLeft`` on, each switch where it
    /// does not take the leftmost way on counts ``keepLeftMargin`` longer
    /// in that choice (decision 202). It never turns straight back along an edge;
    /// it may loop. `end` is `nil` when the berth is the end of its edge.
    ///
    /// No traversals and no distance means the train is already where it
    /// stops for the station.
    /// The result can be passed to
    /// ``setTrainContinuation(_:along:stoppingAt:)`` unchanged on this
    /// world, as `along: path.traversals, stoppingAt: path.end`.
    ///
    /// `nil` when `start` is not on this world's track, when the station
    /// does not exist or has no platform that the train fits, or when none
    /// can be reached
    /// without turning straight back or running along track closed to
    /// trains, or being closed unless `start` is on such track (decision
    /// 716, ``closeTrack(_:)-(TrackEdgeID)``). Pure: reads only topology, edge
    /// lengths and platforms, and explores only track no further than the
    /// nearest berth.
    public func path(from start: TrainPosition, toStation id: StationID, length: Int64 = 0) -> TrainPath? {
        switch start {
        case .onEdge(let traversal, let offset):
            return networkPath(from: traversal, offset: offset, toStation: id, length: length)
        }
    }

    /// The answers of ``path(from:toStation:length:)``, and of the search
    /// to chosen berths that ``preferredPath(from:preference:length:)``
    /// makes, kept for one ``advance(ticks:)`` or one question: they read
    /// only the network and whether trains keep left (decision 202), which
    /// cannot change meanwhile.
    struct PathMemo {
        struct Query: Hashable {
            let start: TrackTraversal
            let offset: Int64
            let station: StationID
            let length: Int64
            let eligible: Set<Berth>?
            let keepingLeft: Bool
            /// Decision 1286: the line whose running direction the way
            /// keeps to (``GameWorld/ownWay(from:toStation:for:eligible:memo:)``).
            var withLine: LineID?
        }
        var found: [Query: TrainPath?] = [:]
        /// Decision 527: by line and train length, the traversals the line
        /// takes only the other way (``GameWorld/oneWayAgainst(_:length:)``);
        /// the lines do not change within one advance or question either.
        var against: [LineAgainst: Set<TrackTraversal>] = [:]
        /// Decision 1170: the edges a line's plans run along, for a train
        /// of a length (see ``GameWorld/plannedEdges(of:length:)``).
        var planned: [LineAgainst: Set<TrackEdgeID>] = [:]
        /// Decision 1170: whether a depot's lead, by the edge where it
        /// joins its line, is the depot's only way to the line (see
        /// ``GameWorld/isOnlyWay(into:lead:from:)``).
        var singleLead: [TrackEdgeID: Bool] = [:]
        /// Decision 1674: whether a line is a single line, for a train of
        /// a length (see ``GameWorld/isSingleLine(_:length:memo:)``).
        var singleLines: [LineAgainst: Bool] = [:]
        /// Decision 1674: the network's single track (see
        /// ``GameWorld/singleTrack(memo:)``); `nil` until asked.
        var singleTrack: Set<TrackEdgeID>?
        /// Decision 1821: by line, how it is dispatched (see
        /// ``GameWorld/dispatchTier(of:memo:)``), which reads the network
        /// and the line's stops, routes, runs and targets; the lines do not
        /// change within one advance or question. Decision 1911: and which
        /// of its hops are single track (``GameWorld/singleHops(of:memo:)``)
        /// and whether its trains run far apart, kept beside it: a field of its own would make every world and
        /// every frame that holds a memo larger.
        var lineShapes: [LineID: LineShape] = [:]
        struct LineShape: Hashable {
            var tier: DispatchTier?
            var singleHops: [Bool]?
            /// ``GameWorld/isSpreadOut(_:memo:)``.
            var isSpreadOut: Bool?
        }
        struct LineAgainst: Hashable {
            let line: LineID
            let length: Int64
        }
        /// Decision 597: by edge, the track a platform on it lies on
        /// (``GameWorld/platformTrack(of:)``), which reads only the network.
        var platformTracks: [TrackEdgeID: Set<TrackEdgeID>] = [:]
        /// Decision 703: the line of each train (see ``TrainLineIndex``),
        /// for the lines it was last asked about.
        var trainLines = TrainLineIndex()
        /// Whether an edge is a station passing loop beside a faster or
        /// shorter parallel through track (derived from the network alone).
        var passingLoops: [TrackEdgeID: Bool] = [:]
        /// Decision 1199 (TICK-PERF): per-edge fouling-end flags indexed by
        /// ``RailwayNetwork/edgeIndex(_:)`` (bit 0 = `from` is a fouling end,
        /// bit 1 = `to` is a fouling end), derived from the network alone.
        var foulingEnds: [UInt8] = []
        /// Decision 1254: depot platform edges indexed once per ``PathMemo`` so
        /// ``GameWorld/sidings(except:cache:)`` avoids re-scanning every station
        /// and platform on every shortest-path query. Reference-boxed (8-byte
        /// nullable pointer) so ``GameWorld`` / ``PathMemo`` stack frames stay minimal.
        final class DepotSidings: Sendable {
            struct Platform: Sendable {
                let station: StationID
                let edge: TrackEdgeID
            }
            let all: Set<TrackEdgeID>
            let platforms: [Platform]
            let stationsByEdge: [TrackEdgeID: Set<StationID>]

            init(all: Set<TrackEdgeID>, platforms: [Platform], stationsByEdge: [TrackEdgeID: Set<StationID>]) {
                self.all = all
                self.platforms = platforms
                self.stationsByEdge = stationsByEdge
            }
        }
        var depotSidings: DepotSidings? = nil
        /// Decision 1286: by line, station and train length, the berths an
        /// empty run of the line keeps to there
        /// (``GameWorld/ownBerths(of:at:length:memo:)``); the lines do not
        /// change within one advance or question.
        var ownBerths: [OwnBerths: Set<Berth>?] = [:]
        struct OwnBerths: Hashable {
            let line: LineID
            let station: StationID
            let length: Int64
            /// Decision 1398: the lane of the run the empty run is for
            /// (``GameWorld/emptyRunLane(of:on:to:memo:)``); `nil`, as
            /// every one was before, for the line's platforms of any lane.
            var lane: RunLane? = nil
        }
        /// Decision 1398: by line, whether it has both a preference and a
        /// run of a lane (decision 1304), so an empty run of it can be
        /// for a lane's run (``GameWorld/hasLanes(_:memo:)``); the lines
        /// do not change within one advance or question.
        var lanedLines: [LineID: Bool] = [:]
        /// Decision 1306: by line, the index of its runs (see
        /// ``LineRunIndex``), each with the runs it is of: one of other
        /// runs is worked out again (``runIndex(of:)``).
        var runIndexes: [LineID: LineRunIndex] = [:]
        /// Decision 1306: by ring, station, way round and train length,
        /// the berths a train stands at facing that way
        /// (``GameWorld/ringBerths(of:facing:on:length:paths:)``); the
        /// lines do not change within one advance or question.
        var ringBerths: [RingBerths: Set<Berth>?] = [:]
        struct RingBerths: Hashable {
            let line: LineID
            let station: StationID
            let way: RingDirection
            let length: Int64
        }
        /// Decision 1994: by depot and train length, its yard, or `nil`
        /// when all its sidings are reached from outside
        /// (``GameWorld/depotYard(_:length:paths:)``), which reads only the
        /// network and the stations.
        var depotYards: [DepotYardKey: DepotYard?] = [:]
        struct DepotYardKey: Hashable {
            let station: StationID
            let length: Int64
        }
    }

    /// ``path(from:toStation:length:)``, kept in `memo`.
    func path(from start: TrainPosition, toStation id: StationID, length: Int64, memo: inout PathMemo) -> TrainPath? {
        switch start {
        case .onEdge(let traversal, let offset):
            let query = PathMemo.Query(start: traversal, offset: offset, station: id, length: length, eligible: nil, keepingLeft: true)
            if let known = memo.found[query] { return known }
            let found = networkPath(from: traversal, offset: offset, toStation: id, length: length, loopCache: &memo.passingLoops, depotSidings: &memo.depotSidings)
            memo.found[query] = .some(found)
            return found
        }
    }

    /// The shortest path to one of `eligible`, berths of station `id`, as
    /// ``trafficPath(from:toStation:length:berthPenalty:edgePenalty:only:eligible:forbidden:keepingLeft:)``
    /// finds it with no penalty and nothing forbidden, kept in `memo`;
    /// without keeping left unless `keepingLeft` (a line's chosen platform,
    /// decision 202).
    func path(from start: TrainPosition, toStation id: StationID, length: Int64, eligible: Set<Berth>, keepingLeft: Bool = false, memo: inout PathMemo) -> TrainPath? {
        switch start {
        case .onEdge(let traversal, let offset):
            let query = PathMemo.Query(start: traversal, offset: offset, station: id, length: length, eligible: eligible, keepingLeft: keepingLeft)
            if let known = memo.found[query] { return known }
            let found = networkPath(from: traversal, offset: offset, toStation: id, length: length, eligible: eligible, keepingLeft: keepingLeft, loopCache: &memo.passingLoops, depotSidings: &memo.depotSidings)
            memo.found[query] = .some(found)
            return found
        }
    }

    /// Decision 228: ``path(from:toStation:length:eligible:keepingLeft:memo:)``
    /// keeping off the edges of `avoiding` where another way serves: each
    /// counts ``standingPenalty`` longer in the search (the distance is the
    /// way's own).
    func path(from start: TrainPosition, toStation id: StationID, length: Int64, eligible: Set<Berth>, keepingLeft: Bool, avoiding edges: Set<TrackEdgeID>) -> TrainPath? {
        switch start {
        case .onEdge(let traversal, let offset):
            networkPath(from: traversal, offset: offset, toStation: id, length: length,
                        edgePenalty: Dictionary(uniqueKeysWithValues: edges.map { ($0, Self.standingPenalty) }), eligible: eligible, keepingLeft: keepingLeft)
        }
    }

    /// Decision 547 (L6-4): a way to station `id` forbidden `forbidden`
    /// (decision 527), keeping off the edges of `avoiding` where another
    /// way serves, as ``path(from:toStation:length:eligible:keepingLeft:avoiding:)``
    /// does.
    func path(from start: TrainPosition, toStation id: StationID, length: Int64, forbidden: Set<TrackTraversal>, avoiding edges: Set<TrackEdgeID>) -> TrainPath? {
        switch start {
        case .onEdge(let traversal, let offset):
            networkPath(from: traversal, offset: offset, toStation: id, length: length, forbidden: forbidden,
                        edgePenalty: Dictionary(uniqueKeysWithValues: edges.map { ($0, Self.standingPenalty) }))
        }
    }

    /// Decision 2576: a way to station `id` penalising wrong-way traversals in
    /// `penalising` (used as a fallback when `forbidden` yields no path, e.g.
    /// leaving a single-lead depot onto the opposing track short of its
    /// crossover), while also keeping off `avoiding` edges where another way
    /// serves.
    func path(from start: TrainPosition, toStation id: StationID, length: Int64, penalising wrongWay: Set<TrackTraversal>, avoiding edges: Set<TrackEdgeID>) -> TrainPath? {
        switch start {
        case .onEdge(let traversal, let offset):
            networkPath(from: traversal, offset: offset, toStation: id, length: length,
                        edgePenalty: Dictionary(uniqueKeysWithValues: edges.map { ($0, Self.standingPenalty) }),
                        penalising: wrongWay)
        }
    }

    /// How much longer a wrong-way traversal counts per world unit when
    /// penalised as a fallback in ``lineDirectionPath`` (decision 2576).
    static let wrongWayPenalty: Int64 = 1_000

    /// How much longer an edge where a train stands counts for a way that
    /// keeps off it (decision 228): a thousand kilometres.
    static let standingPenalty: Int64 = 1_000_000 * WorldCoordinate.unitsPerMetre

    /// How much longer an intermediate station's passing loop counts when
    /// running through without calling there: 400 m, larger than
    /// ``keepLeftMargin`` across nested station loops so a passing train
    /// keeps to the straight central through track while still falling back
    /// to the loop if the through track is closed or blocked.
    static let passingLoopPenalty: Int64 = 25_600

    /// A place in the search for a berth: where the train starts, the start
    /// of a traversal it has just entered, or a berth. Not private only so
    /// that ``TrainRoute/shortest(from:isDestination:next:)`` can be
    /// specialized for it in its own file.
    enum BerthSearch: Hashable {
        case start
        case entered(TrackTraversal)
        case berth(TrackTraversal, Int64)
    }

    /// ``path(from:toStation:length:)``: the one search
    /// of ``TrainRoute/shortest(from:isDestination:next:)`` over the start,
    /// the traversals the train could enter and the station's berths. Every
    /// step's length is the distance the head travels: from a traversal to
    /// a berth on it, the berth's offset less where the head is on it (0
    /// just after entering it); to the next traversal, the rest of this
    /// one. Only a step from the start can be 0.
    private func networkPath(from start: TrackTraversal, offset: Int64, toStation id: StationID, length: Int64, clear: ((TrackStretch) -> Bool)? = nil, forbidden: Set<TrackTraversal> = [], forbids: ((TrackTraversal) -> Bool)? = nil, berthPenalty: [Berth: Int64] = [:], edgePenalty: [TrackEdgeID: Int64] = [:], penalising: Set<TrackTraversal> = [], only: Berth? = nil, eligible: Set<Berth>? = nil, keepingLeft: Bool = true) -> TrainPath? {
        var loopCache: [TrackEdgeID: Bool] = [:]
        var depotSidings: PathMemo.DepotSidings?
        return networkPath(from: start, offset: offset, toStation: id, length: length, clear: clear, forbidden: forbidden, forbids: forbids, berthPenalty: berthPenalty, edgePenalty: edgePenalty, penalising: penalising, only: only, eligible: eligible, keepingLeft: keepingLeft, loopCache: &loopCache, depotSidings: &depotSidings)
    }

    private func networkPath(from start: TrackTraversal, offset: Int64, toStation id: StationID, length: Int64, clear: ((TrackStretch) -> Bool)? = nil, forbidden: Set<TrackTraversal> = [], forbids: ((TrackTraversal) -> Bool)? = nil, berthPenalty: [Berth: Int64] = [:], edgePenalty: [TrackEdgeID: Int64] = [:], penalising: Set<TrackTraversal> = [], only: Berth? = nil, eligible: Set<Berth>? = nil, keepingLeft: Bool = true, loopCache: inout [TrackEdgeID: Bool], depotSidings: inout PathMemo.DepotSidings?) -> TrainPath? {
        guard isOnNetwork(start, offset: offset) else { return nil }
        let keepsLeft = keepLeft && keepingLeft
        // Decision 564: to a station of lines keeping right, keeping right,
        // whether or not the world's trains keep left (the high-speed demo's
        // do not): the side is the line's.
        let mirrored = keepingLeft && keepsRight(toward: id)
        // A passing train avoids intermediate station side loops when
        // keeping left would otherwise pull it off the central through track
        // in a managed/realistic world (leaving uncontrolled demos, legacy
        // fixtures, and right-running metro/tram lines untouched).
        let avoidPassingLoops = keepsLeft && !mirrored && (isTrafficControlEnabled || curveSpeedLimits)
        // Each traversal's berths, nearest first. Only looked up by key.
        var berthsAlong: [TrackTraversal: [Int64]] = [:]
        for berth in berths(of: id, length: length) where (only == nil || berth == only) && eligible?.contains(berth) != false {
            berthsAlong[berth.traversal, default: []].append(berth.offset)
        }
        // Decision 1725: a slot behind another train on a depot's siding
        // is an end only for who asks for it by name.
        if only != nil || eligible?.isEmpty == false {
            for berth in tandemBerths(of: id, length: length) where (only == nil || berth == only) && eligible?.contains(berth) != false {
                berthsAlong[berth.traversal, default: []].append(berth.offset)
            }
        }
        guard !berthsAlong.isEmpty else { return nil }
        berthsAlong = berthsAlong.mapValues { $0.sorted() }
        // Decision 209: a way to any other station keeps off the depots'
        // sidings, but for those of the depot the train starts in
        // (`topology.js`'s `shortestPath` with `allowYard=false`).
        let yard = station(id: id)?.isDepot == true ? [] : sidings(except: start.edge, cache: &depotSidings)
        // Decision 716, continued: a train on track being closed runs out
        // of it; no other finds a way along it.
        let network = self.network
        let leaving = network.isClosing(start.edge)
        let route = TrainRoute.shortest(from: BerthSearch.start, isDestination: { place in
            if case .berth = place { true } else { false }
        }) { place -> [(BerthSearch, Int64)] in
            let (traversal, from): (TrackTraversal, Int64)
            switch place {
            case .start: (traversal, from) = (start, offset)
            case .entered(let entered): (traversal, from) = (entered, 0)
            case .berth: return []
            }
            let edgeLength = network.length(ofEdge: traversal.edge)!
            func allowed(to end: Int64) -> Bool {
                if end > from, forbidden.contains(traversal) || forbids?(traversal) == true || yard.contains(traversal.edge) { return false }
                // Decision 716: nor any way along track closed to trains,
                // or being closed unless the train starts on such track.
                if end > from, network.isClosed(traversal.edge) || !leaving && network.isClosing(traversal.edge) { return false }
                guard let clear else { return true }
                return clear(TrackStretch(traversal: traversal, from: from, to: end))
            }
            func wrongWayCost(for distance: Int64) -> Int64 {
                guard penalising.contains(traversal), distance > 0 else { return 0 }
                let (scaled, overflow) = distance.multipliedReportingOverflow(by: Self.wrongWayPenalty)
                return overflow ? Self.standingPenalty : scaled
            }
            let stops = (berthsAlong[traversal] ?? []).filter { $0 >= from && allowed(to: $0) }
                .map { (BerthSearch.berth(traversal, $0), $0 - from + (berthPenalty[Berth(traversal: traversal, offset: $0)] ?? 0) + (edgePenalty[traversal.edge] ?? 0) + wrongWayCost(for: $0 - from)) }
            guard allowed(to: edgeLength) else { return stops }
            let exits = transitions(after: traversal)
            let loopExits: Set<TrackTraversal> = avoidPassingLoops && exits.count > 1
                ? Set(exits.filter { isIntermediatePassingLoopBranch($0, destination: id, cache: &loopCache) })
                : []
            // Decision 202: a way on right of the leftmost counts longer;
            // decision 564, left of the rightmost to a station keeping right.
            // Intermediate passing-loop branches are excluded so keeping left
            // never penalizes the central through track against an outer loop.
            let mainExits = loopExits.isEmpty ? exits : exits.filter { !loopExits.contains($0) }
            let right = (keepsLeft || mirrored) && mainExits.count > 1 ? rightOfLeftmost(after: traversal, among: mainExits, mirrored: mirrored) : []
            return stops + exits.map { next in
                let loopCost: Int64 = loopExits.contains(next) ? Self.passingLoopPenalty : 0
                return (.entered(next), edgeLength - from + (edgePenalty[traversal.edge] ?? 0) + wrongWayCost(for: edgeLength - from) + (right.contains(next) ? Self.keepLeftMargin : 0) + loopCost)
            }
        }
        guard let route, case .berth(let last, let end)? = route.last else { return nil }
        let traversals = route.dropLast().map { place -> TrackTraversal in
            guard case .entered(let traversal) = place else { preconditionFailure("only the last place of a route is a berth") }
            return traversal
        }
        // The rest of the start's edge, every traversal between in full,
        // and the last up to the berth; on the start's edge alone, the way
        // to the berth.
        let stop = end == network.edge(last.edge)!.length ? nil : end
        guard !traversals.isEmpty else { return TrainPath(traversals: [], end: stop, distance: end - offset) }
        var distance = network.edge(start.edge)!.length - offset
        for part in traversals.dropLast().map({ network.edge($0.edge)!.length }) + [end] {
            let (sum, overflow) = distance.addingReportingOverflow(part)
            guard !overflow else { return nil }
            distance = sum
        }
        return TrainPath(traversals: traversals, end: stop, distance: distance)
    }

    /// Whether `exit` at a turnout leads along a degree-2 chain into a
    /// passing-loop platform of an intermediate non-depot station (not
    /// `destination`).
    private func isIntermediatePassingLoopBranch(_ exit: TrackTraversal, destination: StationID, cache: inout [TrackEdgeID: Bool]) -> Bool {
        var step = exit
        var visited: Set<TrackEdgeID> = [step.edge]
        for _ in 0..<16 {
            let check = intermediatePassingLoopCheck(step.edge, destination: destination, cache: &cache)
            if check == .passingLoop { return true }
            if check == .destination { return false }
            guard let edge = network.edge(step.edge) else { return false }
            let nodeID = edge.end(of: step.direction)
            guard let node = network.node(nodeID), node.ends.count == 2 else { return false }
            let nextExits = transitions(after: step)
            guard nextExits.count == 1, visited.insert(nextExits[0].edge).inserted else { return false }
            step = nextExits[0]
        }
        return false
    }

    private enum PassingLoopEdgeCheck { case none, destination, passingLoop }

    /// Checks whether `edge` carries a platform of `destination`, or of an
    /// intermediate non-depot station on a side loop beside a faster or
    /// shorter parallel through track.
    private func intermediatePassingLoopCheck(_ edge: TrackEdgeID, destination: StationID, cache: inout [TrackEdgeID: Bool]) -> PassingLoopEdgeCheck {
        let platforms = network.platforms
        guard !platforms.isEmpty else { return .none }
        // Binary search for the first platform on `edge` (`platforms` is sorted by edge).
        var lo = 0, hi = platforms.count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if platforms[mid].edge < edge { lo = mid + 1 } else { hi = mid }
        }
        guard lo < platforms.count, platforms[lo].edge == edge else { return .none }
        var hasIntermediateStation = false
        var index = lo
        while index < platforms.count, platforms[index].edge == edge {
            let stationID = platforms[index].station
            if stationID == destination { return .destination }
            if station(id: stationID)?.isDepot != true, stationAvoidsPassingLoops(stationID, loopCache: &cache) {
                hasIntermediateStation = true
            }
            index += 1
        }
        guard hasIntermediateStation else { return .none }
        if let cached = cache[edge] { return cached ? .passingLoop : .none }
        let result = isPassingLoop(edge: edge)
        cache[edge] = result
        return result ? .passingLoop : .none
    }

    /// Whether passing trains through `stationID` should stay on its central
    /// through track rather than entering a side loop: true for stations with
    /// no assigned lines yet, player-built lines (no explicit route
    /// preferences), lines without timetable runs or patterns yet, or any
    /// station that is actually passed by a pattern or skip-stop run AND whose
    /// real-timetable calling platforms use a passing loop (so stations without
    /// dedicated through tracks whose stopping trains already call on the
    /// central tracks, e.g. Shin-Tosu, and mandatory-stop stations such as
    /// Hakata or Kumamoto Tram, return false).
    func stationAvoidsPassingLoops(_ stationID: StationID) -> Bool {
        var loopCache: [TrackEdgeID: Bool] = [:]
        return stationAvoidsPassingLoops(stationID, loopCache: &loopCache)
    }

    private func stationAvoidsPassingLoops(_ stationID: StationID, loopCache: inout [TrackEdgeID: Bool]) -> Bool {
        var served = false
        var skipped = false
        for line in lines {
            let stopIndices = line.stops.indices.filter { line.stops[$0] == stationID }
            guard !stopIndices.isEmpty else { continue }
            served = true
            if line.routePreferences.isEmpty || (line.runs.isEmpty && line.patterns.isEmpty) {
                return true
            }
            for stopIndex in stopIndices {
                if line.patterns.contains(where: { pattern in
                    guard let first = pattern.calls.first, let last = pattern.calls.last else { return false }
                    return first < stopIndex && stopIndex < last && !pattern.calls.contains(stopIndex)
                }) {
                    skipped = true
                    break
                }
                if line.runs.contains(where: { $0.passes.contains(stopIndex) }) {
                    skipped = true
                    break
                }
            }
        }
        guard !served || skipped else { return false }
        let calling = callingPlatforms(of: stationID)
        guard !calling.isEmpty else { return true }
        return calling.contains { edge in
            if let cached = loopCache[edge] { return cached }
            let result = isPassingLoop(edge: edge)
            loopCache[edge] = result
            return result
        }
    }

    /// Whether `edgeID` is part of a station side loop that branches off a
    /// turnout node `u` and rejoins at `v` (`u != v`) alongside a sibling
    /// parallel route between the same incoming/outgoing tracks that is
    /// strictly faster (higher minimum curve speed limit) or equally fast and
    /// strictly shorter.
    func isPassingLoop(edge edgeID: TrackEdgeID) -> Bool {
        guard network.edge(edgeID) != nil else { return false }
        var chain: [TrackTraversal] = [TrackTraversal(edge: edgeID, direction: .forward)]
        var visitedEdges: Set<TrackEdgeID> = [edgeID]
        var head = TrackTraversal(edge: edgeID, direction: .backward)
        for _ in 0..<16 {
            guard let edge = network.edge(head.edge) else { return false }
            let nodeID = edge.end(of: head.direction)
            guard let node = network.node(nodeID), node.ends.count == 2 else { break }
            let exits = transitions(after: head)
            guard exits.count == 1, visitedEdges.insert(exits[0].edge).inserted else { break }
            head = exits[0]
            chain.insert(head.reversed, at: 0)
        }
        var tail = TrackTraversal(edge: edgeID, direction: .forward)
        for _ in 0..<16 {
            guard let edge = network.edge(tail.edge) else { return false }
            let nodeID = edge.end(of: tail.direction)
            guard let node = network.node(nodeID), node.ends.count == 2 else { break }
            let exits = transitions(after: tail)
            guard exits.count == 1, visitedEdges.insert(exits[0].edge).inserted else { break }
            tail = exits[0]
            chain.append(tail)
        }
        guard let first = chain.first, let last = chain.last,
              let firstEdge = network.edge(first.edge), let lastEdge = network.edge(last.edge)
        else { return false }
        let u = firstEdge.start(of: first.direction)
        let v = lastEdge.end(of: last.direction)
        guard u != v,
              let uNode = network.node(u), uNode.ends.count >= 3,
              let vNode = network.node(v), vNode.ends.count >= 3
        else { return false }
        var chainLength: Int64 = 0
        var chainMinSpeed: Int64 = CurveSpeedLimit.highest
        for step in chain {
            guard let edge = network.edge(step.edge) else { return false }
            chainLength += edge.length
            for limit in edge.speedLimits where limit.speed < chainMinSpeed {
                chainMinSpeed = limit.speed
            }
        }
        var siblingExits: Set<TrackTraversal> = []
        for end in uNode.ends where end.edge != first.edge {
            guard let incEdge = network.edge(end.edge), incEdge.from != incEdge.to else { continue }
            let incoming = TrackTraversal(edge: end.edge, direction: incEdge.to == u ? .forward : .backward)
            let exits = transitions(after: incoming)
            guard exits.contains(first) else { continue }
            for exit in exits where exit.edge != first.edge { siblingExits.insert(exit) }
        }
        guard !siblingExits.isEmpty else { return false }
        let outgoingAtV = Set(transitions(after: last))
        guard !outgoingAtV.isEmpty else { return false }
        var siblingEntries: Set<TrackTraversal> = []
        for end in vNode.ends where end.edge != last.edge {
            guard let arrEdge = network.edge(end.edge), arrEdge.from != arrEdge.to else { continue }
            let arriving = TrackTraversal(edge: end.edge, direction: arrEdge.to == v ? .forward : .backward)
            if transitions(after: arriving).contains(where: outgoingAtV.contains) {
                siblingEntries.insert(arriving)
            }
        }
        guard !siblingEntries.isEmpty else { return false }

        func edgeMinSpeed(_ id: TrackEdgeID) -> Int64 {
            guard let edge = network.edge(id) else { return 0 }
            var low = CurveSpeedLimit.highest
            for limit in edge.speedLimits where limit.speed < low { low = limit.speed }
            return low
        }

        func hasSiblingRoute(minSpeed: Int64, maxDistance: Int64) -> Bool {
            var best: [TrackTraversal: Int64] = [:]
            var frontier: [(traversal: TrackTraversal, distance: Int64, hops: Int)] = []
            for start in siblingExits where start.edge != edgeID {
                guard let edge = network.edge(start.edge), edgeMinSpeed(start.edge) >= minSpeed,
                      edge.length <= maxDistance else { continue }
                if siblingEntries.contains(start) { return true }
                if edge.length < (best[start] ?? .max) {
                    best[start] = edge.length
                    frontier.append((start, edge.length, 1))
                }
            }
            while !frontier.isEmpty {
                var minIndex = 0
                for i in 1..<frontier.count where frontier[i].distance < frontier[minIndex].distance {
                    minIndex = i
                }
                let current = frontier.remove(at: minIndex)
                guard current.distance == best[current.traversal], current.hops < 16 else { continue }
                for next in transitions(after: current.traversal) where next.edge != edgeID {
                    guard let edge = network.edge(next.edge), edgeMinSpeed(next.edge) >= minSpeed else { continue }
                    let distance = current.distance + edge.length
                    guard distance <= maxDistance else { continue }
                    if siblingEntries.contains(next) { return true }
                    if distance < (best[next] ?? .max) {
                        best[next] = distance
                        frontier.append((next, distance, current.hops + 1))
                    }
                }
            }
            return false
        }

        if chainMinSpeed < CurveSpeedLimit.highest,
           hasSiblingRoute(minSpeed: chainMinSpeed + 1, maxDistance: chainLength + 6_400) {
            return true
        }
        if chainLength > 0,
           hasSiblingRoute(minSpeed: chainMinSpeed, maxDistance: chainLength - 1) {
            return true
        }
        return false
    }

    /// Stage V1: the same shortest-path order, excluding each head step
    /// whose spans or fouling nodes conflict with the other trains' track.
    /// A berth short of a blocked span on the same edge remains reachable.
    /// The caller must still reserve the whole envelope, including the body.
    func path(from start: TrainPosition, toStation id: StationID, length: Int64, avoiding blocked: Set<TrackResource>, forbidden: Set<TrackTraversal> = [], only: Berth? = nil) -> TrainPath? {
        switch start {
        case .onEdge(let traversal, let offset):
            networkPath(from: traversal, offset: offset, toStation: id, length: length, clear: blocked.isEmpty ? nil : { step in
                !network.fouls(resources(covering: [step]) + foulingNodes(covering: [step])) { blocked.contains($0) }
            }, forbidden: forbidden, only: only)
        }
    }

    /// ``path(from:toStation:length:avoiding:forbidden:only:)`` avoiding
    /// what other trains keep a train from (see ``blockedTrack(except:)``),
    /// each step asked whole (see ``TrackCover``).
    func path(from start: TrainPosition, toStation id: StationID, length: Int64, avoiding blocked: BlockedTrack, forbidden: Set<TrackTraversal> = [], only: Berth? = nil) -> TrainPath? {
        switch start {
        case .onEdge(let traversal, let offset):
            networkPath(from: traversal, offset: offset, toStation: id, length: length, clear: blocked.isEmpty ? nil : { step in
                !blocked.blocks(cover(of: [step]), in: network)
            }, forbidden: forbidden, only: only)
        }
    }

    /// Decision 980: ``path(from:toStation:length:avoiding:forbidden:only:)``
    /// that also gives, in `refused`, every step it asked that `blocked`
    /// kept it from, as the track each covers (none when nothing is
    /// blocked). The way found is the same.
    func path(from start: TrainPosition, toStation id: StationID, length: Int64, avoiding blocked: BlockedTrack, refused: inout [TrackCover]) -> TrainPath? {
        switch start {
        case .onEdge(let traversal, let offset):
            guard !blocked.isEmpty else {
                refused = []
                return networkPath(from: traversal, offset: offset, toStation: id, length: length)
            }
            var kept: [TrackCover] = []
            let found = networkPath(from: traversal, offset: offset, toStation: id, length: length, clear: { step in
                let cover = cover(of: [step])
                guard blocked.blocks(cover, in: network) else { return true }
                kept.append(cover)
                return false
            })
            refused = kept
            return found
        }
    }

    /// ``path(from:toStation:length:avoiding:forbidden:only:)`` with the
    /// traversals it may not run along asked one at a time.
    func path(from start: TrainPosition, toStation id: StationID, length: Int64, avoiding blocked: BlockedTrack, forbids: @escaping (TrackTraversal) -> Bool) -> TrainPath? {
        switch start {
        case .onEdge(let traversal, let offset):
            networkPath(from: traversal, offset: offset, toStation: id, length: length, clear: blocked.isEmpty ? nil : { step in
                !blocked.blocks(cover(of: [step]), in: network)
            }, forbids: forbids)
        }
    }

    /// Whether `path`, from `start`, runs along any traversal `forbids`:
    /// as the path searches above ask it, of each traversal it goes some
    /// way along.
    func runsAlongAny(_ path: TrainPath, from start: TrainPosition, _ forbids: (TrackTraversal) -> Bool) -> Bool {
        guard case .onEdge(let first, let offset) = start, let firstLength = network.edge(first.edge)?.length else { return false }
        let firstEnd = path.traversals.isEmpty ? path.end ?? firstLength : firstLength
        if firstEnd > offset, forbids(first) { return true }
        for (index, traversal) in path.traversals.enumerated() {
            guard let length = network.edge(traversal.edge)?.length else { continue }
            let end = index == path.traversals.count - 1 ? path.end ?? length : length
            if end > 0, forbids(traversal) { return true }
        }
        return false
    }

    /// V3 generalized path cost (migration map §7). The geometric length
    /// in TrainPath remains exact; penalties affect selection only.
    /// `keepingLeft: false` leaves out keeping left (decision 202), for a
    /// line's chosen route.
    /// Decision 1235: `forbids`, the traversals it may not run along asked
    /// one at a time, as `forbidden` gives them gathered.
    func trafficPath(from start: TrainPosition, toStation id: StationID, length: Int64,
                     berthPenalty: [Berth: Int64], edgePenalty: [TrackEdgeID: Int64], only: Berth? = nil, eligible: Set<Berth>? = nil,
                     forbidden: Set<TrackTraversal> = [], forbids: ((TrackTraversal) -> Bool)? = nil, keepingLeft: Bool = true) -> TrainPath? {
        switch start {
        case .onEdge(let traversal, let offset):
            networkPath(from: traversal, offset: offset, toStation: id, length: length,
                        forbidden: forbidden, forbids: forbids, berthPenalty: berthPenalty, edgePenalty: edgePenalty, only: only, eligible: eligible, keepingLeft: keepingLeft)
        }
    }

    // MARK: - Trains and their bodies

    /// `placement` turned round where it stands, as ``reverseTrain(_:)``
    /// turns a train: its head where its tail was, facing away from where
    /// its head was. Turning round twice gives back the same placement.
    func turnedRound(_ placement: TrainPlacement) -> TrainPlacement {
        var turned = placement
        switch placement.position {
        case .onEdge(let traversal, let offset):
            (turned.position, turned.trailEdges) = reversedOnNetwork(traversal, offset: offset, trail: placement.trailEdges, length: placement.length)
        }
        return turned
    }

    /// Where `placement` stands once its head has followed `path` to where
    /// it stops, its body behind it along the way it came.
    ///
    /// - Precondition: `path` is a path for a train at `placement` on this
    ///   world (as ``path(from:toStation:length:)`` gives it).
    func placement(_ placement: TrainPlacement, after path: TrainPath) -> TrainPlacement {
        var moved = placement
        switch placement.position {
        case .onEdge(let traversal, _):
            let last = path.traversals.last ?? traversal
            let end = path.end ?? network.edge(last.edge)!.length
            moved.position = .onEdge(last, offset: end)
            moved.trailEdges = networkTrail(
                after: traversal.edge, trail: placement.trailEdges, entered: path.traversals.map(\.edge)[...], offset: end, length: placement.length
            )
        }
        return moved
    }
}
