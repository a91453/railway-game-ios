// Stage V3, decision 59. Port of inferMeetRun / planSameDirectionOvertakes
// / resolveTraTraffic in Railway/site_archive_clean/index.html. Distances
// are m × 64, times whole seconds; ID order replaces source roster order.

/// An actual visit, used to release a scheduled wait even after a delayed
/// train has moved into its next run. Plans are derived, never saved.
public struct TrafficVisit: Hashable, Sendable, Codable {
    public let station: StationID
    public let stop: Int
    public let cycle: Int64
    public let arrival: GameTime
    public internal(set) var departure: GameTime?
}

/// A derived instruction to wait at a station for another service.
public struct ScheduledTrafficWait: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable { case meet, overtake }
    public let train: TrainID
    public let station: StationID
    /// The call containing the visit (a passing station belongs to the
    /// call ahead of it), and the timetable cycle.
    public let stop: Int
    public let cycle: Int64
    public let other: TrainID
    public let otherStop: Int
    public let otherCycle: Int64
    public let kind: Kind
    public let departure: GameTime
    public let clearance: Int64
    /// Decision 294: for an overtake a real timetable has (see
    /// ``GameWorld/timetabledOvertakeHold``), and decision 366 for one of
    /// lines that run at a headway, the most seconds it keeps its train
    /// past when the train is due to leave; `nil` for any other.
    public internal(set) var hold: Int64? = nil
}

extension GameWorld {
    struct TrafficPoint: Hashable {
        var station: StationID
        var stop: Int
        var cycle: Int64
        var arrival: Int64
        var departure: Int64
        var calls: Bool
        var berth: Berth
        /// Distance from the previous point along the nominal corridor.
        var distance: Int64
        var onward: Int64
        /// Distance from the call the point's leg leaves (decision 217): 0
        /// at a train's first call, the leg's length at the call it ends at.
        var along: Int64 = 0
        /// The curve limits of the point's leg, from the call it leaves
        /// (none at a train's first call, or with the limits off).
        var legLimits: [TrackSpeedLimit] = []
    }
    struct TrafficService {
        var train: Train
        var points: [TrafficPoint]
    }
    /// An overtake ``planTrafficOvertakes(_:)`` may plan: the slow and
    /// fast services and their points, the slow one's new departure, how
    /// far ahead of the fast one it must come (decision 59), and for one a
    /// real timetable has, how long at most it keeps the slow one (see
    /// ``ScheduledTrafficWait/hold``, decision 294).
    struct TrafficOvertakeProposal { var slow: Int; var fast: Int; var point: Int; var fastPoint: Int; var departure: Int64; var need: Int64; var hold: Int64? = nil }

    /// Decision 294: how long past when it is due to leave a stopping train
    /// waits for an express a real timetable has pass it at its call: 300
    /// seconds. An express later than that passes it at the next station
    /// instead, as a dispatcher sends the stopping train on.
    static let timetabledOvertakeHold: Int64 = 300
    struct TrafficPlan {
        var services: [TrafficService] = []
        var waits: [ScheduledTrafficWait] = []
        /// `parallelTracks(between:and:)` for the stations next to each
        /// other on a service, kept as the plan is worked out (the network
        /// cannot change meanwhile).
        var tracks: [TrafficSection: Int] = [:]
        var moves: [TrafficMoveKey: [TrafficTrack]] = [:]
        /// Decision 1235 (TICK-PERF-2): ``trafficMoves(_:service:at:index:)``
        /// by what it reads of the point asked about (see
        /// ``TrafficMoveSignature``), kept as the plan is worked out.
        var movesBySignature: [TrafficMoveSignature: [TrafficTrack]] = [:]
        var sidings: [TrafficMoveKey: [TrafficTrack]] = [:]
        /// Decision 1235 (TICK-PERF-2): what `moves` and `sidings` keep,
        /// by service then point, for
        /// ``trafficMoves(_:service:at:index:)`` and
        /// ``trafficOvertakeTracks(_:service:at:index:)``: a point asked
        /// again in a later pass of the overtakes is read without a key
        /// hashed, and its moves are checked against the scan of every
        /// point once a plan, when they are first kept, not at every
        /// asking. Filled as the two are (see
        /// ``keepTracks(_:in:_:_:of:)``).
        var movesAt: [[[TrafficTrack]?]] = []
        var sidingsAt: [[[TrafficTrack]?]] = []
        /// What ``trafficHasSiding(at:train:known:)`` asks of the network,
        /// kept as the plan is worked out.
        var hasSiding: [TrafficSidingQuery: Bool] = [:]
        /// Each service's ``trafficNominalDirections(_:)`` (see
        /// ``TrafficParts/nominal``), kept as the plan is worked out.
        var nominal: [TrafficParts.Nominal: Set<TrackTraversal>] = [:]
        /// Decision 637: each service's tracks and directions at its points
        /// (see ``TrafficParts/kept``), kept as the plan is worked out.
        var kept: [TrainID: TrafficParts.Kept] = [:]
        /// Decision 637: how many services run each traversal the other
        /// way (see ``trafficOppositeCounts(_:)``).
        var opposite: [TrackTraversal: Int]?
        /// Decision 878, later (TICK-TAIWAN): each service's stretches
        /// between two of its points (see
        /// ``preferredTrafficStretches(_:_:_:_:)``), kept as the plan is
        /// worked out.
        var corridors: [TrafficCorridorKey: [TrackStretch]] = [:]
        /// Decision 1199 (TICK-PERF): stretches keyed by physical corridor
        /// spec (berths, reversal, length, preference), persisted across plans
        /// in ``TrafficParts`` so rebuilds avoid redoing Dijkstra searches.
        var corridorSpecs: [TrafficCorridorSpec: [TrackStretch]] = [:]
        /// Decision 2543: tracks and directions through a station by what
        /// they read (see ``TrafficTrackSpec``), kept in ``TrafficParts``
        /// from plan to plan, for every train that runs the same way.
        var trackSpecs: [TrafficTrackSpec: TrafficTrackAnswers] = [:]

        /// Decision 2606: the plan without what ``TrafficParts`` keeps from
        /// plan to plan, which only working out a plan reads. A plan kept for
        /// its waits and services holds none of it: while it did, every entry
        /// the next plan added copied each of those tables whole.
        func withoutKeptTables() -> TrafficPlan {
            var plan = self
            (plan.tracks, plan.hasSiding, plan.nominal, plan.corridorSpecs, plan.trackSpecs) = ([:], [:], [:], [:], [:])
            return plan
        }
    }
    struct TrafficCorridorKey: Hashable {
        var train: TrainID
        var from: Int
        var to: Int
    }
    struct TrafficCorridorSpec: Hashable {
        var fromBerth: Berth
        var reverses: Bool
        var toStation: StationID
        var toBerth: Berth
        var length: Int64
        var preference: LineRoutePreference?
    }
    /// A berth of a station, the next call's station and a train's length:
    /// what ``trafficHasSiding(at:train:known:)`` reads of the network.
    struct TrafficSidingQuery: Hashable {
        var station: StationID
        var main: Berth
        var next: StationID
        var length: Int64
    }
    struct TrafficSection: Hashable {
        var from: StationID
        var to: StationID
    }
    /// What ``trafficPlan(parts:)`` works out from the network and a
    /// train's timetable alone: the same for every plan until a command
    /// changes the world.
    struct TrafficParts {
        struct Run: Hashable {
            var train: TrainID
            var cycle: Int64
            var timetable: [ScheduledStop]
            var period: Int64?
            var length: Int64
            var performance: TrainPerformance

            init(_ source: Train, cycle: Int64) {
                (train, self.cycle, timetable, period) = (source.id, cycle, source.timetable, source.timetablePeriod)
                (length, performance) = (source.length, source.performance)
            }
        }
        /// Decision 2543: immutable reference box keeping the plan-level
        /// cross-call caches (`tracks`, `hasSiding`, `nominal`, `opposite`,
        /// `corridorSpecs`, `trackSpecs`, `core`, `pairs`) off
        /// ``TrafficParts``'s inline layout so ``RouteMemo`` on ``GameWorld``
        /// stays within decision 590 / 1818's stack budget. Replaced wholesale
        /// on write to preserve value semantics and strict ``Sendable`` safety
        /// without shared mutable state.
        private final class PlanCacheBox: Sendable {
            let tracks: [TrafficSection: Int]
            let hasSiding: [TrafficSidingQuery: Bool]
            let nominal: [Nominal: Set<TrackTraversal>]
            let opposite: (runs: [Run], counts: [TrackTraversal: Int])?
            let corridorSpecs: [TrafficCorridorSpec: [TrackStretch]]
            let trackSpecs: [TrafficTrackSpec: TrafficTrackAnswers]
            let core: TrafficCore?
            let pairs: TrafficPairTable

            init(
                tracks: [TrafficSection: Int] = [:],
                hasSiding: [TrafficSidingQuery: Bool] = [:],
                nominal: [Nominal: Set<TrackTraversal>] = [:],
                opposite: (runs: [Run], counts: [TrackTraversal: Int])? = nil,
                corridorSpecs: [TrafficCorridorSpec: [TrackStretch]] = [:],
                trackSpecs: [TrafficTrackSpec: TrafficTrackAnswers] = [:],
                core: TrafficCore? = nil,
                pairs: TrafficPairTable = TrafficPairTable()
            ) {
                self.tracks = tracks
                self.hasSiding = hasSiding
                self.nominal = nominal
                self.opposite = opposite
                self.corridorSpecs = corridorSpecs
                self.trackSpecs = trackSpecs
                self.core = core
                self.pairs = pairs
            }
        }
        var points: [Run: [TrafficPoint]?] = [:]
        /// What ``trafficNominalDirections(_:)`` reads of a service: its
        /// train, length and timetable (what its route preferences are
        /// found from, and where it reverses), and where each point is.
        struct Nominal: Hashable {
            struct Point: Hashable {
                var station: StationID
                var stop: Int
                var calls: Bool
                var berth: Berth
            }
            var train: TrainID
            var length: Int64
            var timetable: [ScheduledStop]
            var points: [Point]
        }
        /// Decision 637: a point of a service and a berth of its station,
        /// and at the first point, for a train standing at that berth, the
        /// edges its body trails over.
        struct KeptQuery: Hashable {
            var point: Int
            var berth: Berth
            var trail: [TrackEdgeID]? = nil
        }
        /// Decision 637: what ``trafficTrack(_:at:berth:)``,
        /// ``trafficTrackDirections(_:at:berth:)``,
        /// ``trafficStraightBerth(_:at:)`` and
        /// ``trafficNominalDirections(_:)`` read of a service besides the
        /// network and the lines: its train's length, the stations of its
        /// timetable and where it reverses, and where its points are (never
        /// their times). Two trips of a train along the same way read the
        /// same.
        struct Shape: Equatable {
            struct Stop: Equatable {
                var station: StationID
                var reverses: Bool
            }
            struct Point: Equatable {
                var station: StationID
                var stop: Int
                var calls: Bool
                var berth: Berth
                var distance: Int64
            }
            var length: Int64
            var stops: [Stop]
            var points: [Point]

            init(_ service: TrafficService) {
                length = service.train.length
                stops = service.train.timetable.map { Stop(station: $0.station, reverses: $0.reverses) }
                points = service.points.map { Point(station: $0.station, stop: $0.stop, calls: $0.calls, berth: $0.berth, distance: $0.distance) }
            }
        }
        /// Decision 637: what those four found for a train's points, for
        /// the last run of the train it was kept for (a run's points are
        /// the same in every plan, so a run needs no shape compared again).
        struct Kept {
            var run: Run
            var shape: Shape
            var tracks: [KeptQuery: TrafficTrack?] = [:]
            var directions: [KeptQuery: Set<TrackTraversal>] = [:]
            var straight: [Int: Berth] = [:]
            var nominal: Set<TrackTraversal>?
        }
        /// By train, the last ``keptShapes`` ways it ran, the latest first:
        /// a train going back and forth along a line runs two.
        var kept: [TrainID: [Kept]] = [:]
        static let keptShapes = 2
        /// Decision 1039: the edges with a platform of each station asked
        /// about (see ``GameWorld/trafficPlatformEdges(of:parts:)``).
        var platformEdges: [StationID: Set<TrackEdgeID>] = [:]
        private var planCache: PlanCacheBox?

        var tracks: [TrafficSection: Int] { planCache?.tracks ?? [:] }
        var hasSiding: [TrafficSidingQuery: Bool] { planCache?.hasSiding ?? [:] }
        /// Each service's ``trafficNominalDirections(_:)``, by what it reads.
        var nominal: [Nominal: Set<TrackTraversal>] { planCache?.nominal ?? [:] }
        /// Decision 878, later (TICK-TAIWAN): the last plan's
        /// ``trafficOppositeCounts(_:)`` and the runs of its services, in
        /// order. The counts read only each service's nominal directions,
        /// which its run decides (its points are the run's, kept in
        /// ``points``), so a plan of the same runs counts the same.
        var opposite: (runs: [Run], counts: [TrackTraversal: Int])? { planCache?.opposite }
        /// Decision 1199 (TICK-PERF): physical corridor stretches persisted
        /// across plan rebuilds (reads only network, `keepLeft`, and route
        /// preferences, all covered by `RouteMemo.ServiceKey`).
        var corridorSpecs: [TrafficCorridorSpec: [TrackStretch]] { planCache?.corridorSpecs ?? [:] }
        /// Decision 2543: see ``TrafficPlan/trackSpecs``.
        var trackSpecs: [TrafficTrackSpec: TrafficTrackAnswers] { planCache?.trackSpecs ?? [:] }
        /// Decision 2543: the last plan's meets and overtakes, kept with
        /// the parts from one call of ``advance(ticks:)`` to the next: a
        /// call of one minute worked them out again each time, though no
        /// train had gone on to another run.
        var core: TrafficCore? {
            get { planCache?.core }
            set {
                if planCache == nil && newValue == nil { return }
                let box = planCache
                planCache = PlanCacheBox(
                    tracks: box?.tracks ?? [:],
                    hasSiding: box?.hasSiding ?? [:],
                    nominal: box?.nominal ?? [:],
                    opposite: box?.opposite,
                    corridorSpecs: box?.corridorSpecs ?? [:],
                    trackSpecs: box?.trackSpecs ?? [:],
                    core: newValue,
                    pairs: box?.pairs ?? TrafficPairTable()
                )
            }
        }
        /// Decision 2543: the last plan's pairs of services an overtake
        /// may be planned for (see ``TrafficPairTable``).
        var pairs: TrafficPairTable {
            get { planCache?.pairs ?? TrafficPairTable() }
            set {
                if planCache == nil && newValue.services.isEmpty && newValue.pairs.isEmpty { return }
                let box = planCache
                planCache = PlanCacheBox(
                    tracks: box?.tracks ?? [:],
                    hasSiding: box?.hasSiding ?? [:],
                    nominal: box?.nominal ?? [:],
                    opposite: box?.opposite,
                    corridorSpecs: box?.corridorSpecs ?? [:],
                    trackSpecs: box?.trackSpecs ?? [:],
                    core: box?.core,
                    pairs: newValue
                )
            }
        }

        /// Keeps what `plan`, of services of `runs` (when known), worked
        /// out that a later plan reads.
        mutating func keep(_ plan: TrafficPlan, runs: [Run]? = nil) {
            let box = planCache
            let nextOpposite: (runs: [Run], counts: [TrackTraversal: Int])?
            if let runs, let counts = plan.opposite {
                nextOpposite = (runs, counts)
            } else {
                nextOpposite = box?.opposite
            }
            planCache = PlanCacheBox(
                tracks: plan.tracks,
                hasSiding: plan.hasSiding,
                nominal: runs.map { Self.active(plan.nominal, in: $0) } ?? plan.nominal,
                opposite: nextOpposite,
                corridorSpecs: plan.corridorSpecs,
                trackSpecs: plan.trackSpecs.count > RouteMemo.limit ? [:] : plan.trackSpecs,
                core: box?.core,
                pairs: box?.pairs ?? TrafficPairTable()
            )
            for (id, entry) in plan.kept { kept[id]?[0] = entry }
        }

        /// Decision 2606: moves the tables ``keep(_:runs:)`` keeps into
        /// `plan`, which is about to add to them, and keeps them here no
        /// longer: `plan` is then the only one to hold them, and adds to
        /// them in place.
        mutating func moveTables(to plan: inout TrafficPlan) {
            guard let box = planCache else { return }
            (plan.tracks, plan.hasSiding, plan.nominal) = (box.tracks, box.hasSiding, box.nominal)
            (plan.corridorSpecs, plan.trackSpecs) = (box.corridorSpecs, box.trackSpecs)
            planCache = PlanCacheBox(opposite: box.opposite, core: box.core, pairs: box.pairs)
        }

        /// Decision 2606: how many runs' points, and how many services'
        /// directions, are kept at least before those of runs over are let
        /// go (see ``letGo(ofAllBut:)``).
        static let leastKeptRuns = 256

        /// The most of each kept for a plan of `runs` services.
        static func mostKept(for runs: Int) -> Int { max(leastKeptRuns, runs * 4) }

        /// Decision 2606: a run's timetable has the day's own times in it, so
        /// no run is ever asked about again once it is over; but its points
        /// were kept until ``RouteMemo/limit`` of them (20,000) were. Once
        /// there are more than ``mostKept(for:)`` only those of `runs`, the
        /// services of the plan being worked out, stay.
        mutating func letGo(ofAllBut runs: [Run]) {
            guard points.count > Self.mostKept(for: runs.count) else { return }
            let active = Set(runs)
            points = points.filter { active.contains($0.key) }
        }

        /// ``letGo(ofAllBut:)`` for the services' directions, by the train
        /// and timetable each was worked out for.
        private static func active(_ nominal: [Nominal: Set<TrackTraversal>], in runs: [Run]) -> [Nominal: Set<TrackTraversal>] {
            guard nominal.count > mostKept(for: runs.count) else { return nominal }
            let timetables = Dictionary(runs.map { ($0.train, $0.timetable) }, uniquingKeysWith: { first, _ in first })
            return nominal.filter { timetables[$0.key.train] == $0.key.timetable }
        }

        /// Puts what is kept for `service`, of `run`, first among its
        /// train's, kept for another run of the same shape or new.
        mutating func keep(_ service: TrafficService, run: Run) {
            let id = service.train.id
            var list = kept[id] ?? []
            if list.first?.run == run { return }
            let shape = Shape(service)
            if let same = list.firstIndex(where: { $0.shape == shape }) {
                var entry = list.remove(at: same)
                entry.run = run
                list.insert(entry, at: 0)
            } else {
                list.insert(Kept(run: run, shape: shape), at: 0)
                if list.count > Self.keptShapes { list.removeLast() }
            }
            kept[id] = list
        }
    }

    /// Scheduled meets and overtakes, including future visits, in train,
    /// cycle and station order. Without traffic control there is no plan.
    public func scheduledTrafficWaits() -> [ScheduledTrafficWait] {
        trafficPlan().waits
    }

    /// The scheduled wait currently keeping this train at its station.
    public func scheduledTrafficWait(of id: TrainID) -> ScheduledTrafficWait? {
        guard let train = train(id: id) else { return nil }
        var memo = questionMemo()
        return currentTrafficWait(train, plan: trafficPlan(memo: &memo), memo: &memo)
    }

    /// What the plan is derived from: which trains run or have run, and
    /// where in their timetables, and (decision 366) when they arrived at
    /// or left their last call. Everything else it reads (timetables, the
    /// network, the trains' lengths) cannot change within an advance.
    struct TrafficPlanKey: Equatable {
        struct Entry: Equatable {
            var id: TrainID
            var execution: TimetableExecution?
            var visitedCycle: Int64?
            var arrival: GameTime?
            var departure: GameTime?
        }
        var enabled: Bool
        var entries: [Entry]
    }

    func trafficPlanKey() -> TrafficPlanKey {
        TrafficPlanKey(enabled: isTrafficControlEnabled, entries: trains.compactMap { train in
            train.position == nil ? nil : .init(id: train.id, execution: train.execution, visitedCycle: train.trafficVisits.last?.cycle,
                                                arrival: train.times?.arrival, departure: train.times?.departure)
        })
    }

    /// The plan for the world as it is now, worked out again only when
    /// what it is derived from has changed since `memo` last kept one;
    /// within an advance's step, the plan the step started with.
    func trafficPlan(memo: inout DirectionMemo) -> TrafficPlan {
        if let step = memo.stepTraffic { return step }
        let key = trafficPlanKey()
        if let kept = memo.traffic, kept.key == key { return kept.plan }
        if memo.trafficCore == nil { memo.trafficCore = memo.trafficParts.core }
        let plan = trafficPlan(parts: &memo.trafficParts, paths: &memo.paths, core: &memo.trafficCore).withoutKeptTables()
        memo.trafficParts.core = memo.trafficCore
        memo.traffic = (key, plan)
        return plan
    }

    func trafficPlan() -> TrafficPlan {
        var memo = questionMemo()
        return trafficPlan(memo: &memo)
    }

    /// The plan, with what it reads that only a command changes from
    /// `parts`, and kept there; the paths its services' points search for
    /// kept in `paths` (decision 620).
    func trafficPlan(parts: inout TrafficParts, paths: inout PathMemo, headwayOvertakes: Bool = true) -> TrafficPlan {
        var core: TrafficCore?
        return trafficPlan(parts: &parts, paths: &paths, headwayOvertakes: headwayOvertakes, core: &core)
    }

    /// Decision 1039 (TICK-PLAN-KEEP): what working out a plan's meets and
    /// overtakes (decisions 59, 294; everything but decision 366's
    /// overtakes of lines at a headway) reads of its services' trains,
    /// besides what each service's run decides (``TrafficParts/Run``:
    /// its train, cycle, timetable, period, length and performance):
    /// whether it runs, whether it is at or bound for its first call, and,
    /// while it is on a track with a platform of its first call's station,
    /// where it is and how it moves (a train standing at its first call
    /// keeps the berth it stands on, and its body there; see
    /// ``trafficHasSiding(at:train:known:)``, ``trafficMoves(_:service:at:)``,
    /// ``keptTrafficTrack(_:service:at:berth:)``). Never its times, its
    /// visits, or where it is anywhere else: those only decision 366 reads
    /// (``progress(of:)``), and its overtakes are worked out every time.
    struct TrafficCoreKey: Equatable {
        struct Near: Equatable {
            var position: TrainPosition?
            var trail: [TrackEdgeID]
            var movement: TrainMovement
        }
        struct Entry: Equatable {
            var run: TrafficParts.Run
            var runs: Bool
            var first: Bool
            var near: Near?
        }
        /// Decision 2543: whether the overtakes real timetables have are
        /// planned (decision 294), the one setting the plan reads that
        /// ``RouteMemo/ServiceKey`` has not.
        var blockSections: Bool
        var entries: [Entry]
    }

    /// Decision 1039: the last plan's services' key (see
    /// ``TrafficCoreKey``) and the plan as its meets and overtakes left
    /// it, before decision 366's overtakes and the sort.
    struct TrafficCore {
        var key: TrafficCoreKey
        var plan: TrafficPlan
        /// Decision 1235: the plan's points by station (see
        /// ``TrafficPointIndex``): they are the services' runs', as the
        /// key has them.
        var index: TrafficPointIndex
    }

    /// Decision 1235 (TICK-PERF-2): the points of a plan's services by
    /// their station, in service then point order (the order every scan
    /// of every point of every service goes in), with the plan's
    /// ``TrafficMeetIndex``. Only the points' stations and whether they
    /// call are read, which anchoring a departure never moves, so one
    /// index holds for as long as the plan has the same services with the
    /// same points: for all of working it out, where each accepted
    /// overtake built the meets' index twice again and each question of
    /// a station's tracks went through every point of every service
    /// (with Taiwan bought whole, 219 services of some forty points).
    /// Derived, never saved; given to the functions that read it, never
    /// kept in the plan, which tests change by hand.
    struct TrafficPointIndex {
        let meets: TrafficMeetIndex
        private let byStation: [StationID: [TrafficMeetIndex.Found]]

        init(_ plan: TrafficPlan) {
            meets = TrafficMeetIndex(plan)
            var byStation: [StationID: [TrafficMeetIndex.Found]] = [:]
            for (service, s) in plan.services.enumerated() {
                for k in s.points.indices {
                    byStation[s.points[k].station, default: []].append(.init(service: service, point: k))
                }
            }
            self.byStation = byStation
        }

        /// Every point at `station`, in service then point order.
        func points(at station: StationID) -> [TrafficMeetIndex.Found] {
            byStation[station] ?? []
        }
    }

    /// Decision 1039: the edges with a platform of `station`, kept in
    /// `parts` (they read the network alone).
    func trafficPlatformEdges(of station: StationID, parts: inout TrafficParts) -> Set<TrackEdgeID> {
        if let known = parts.platformEdges[station] { return known }
        let edges = Set(network.platforms(of: station).map(\.edge))
        parts.platformEdges[station] = edges
        return edges
    }

    /// ``trafficPlan(parts:paths:headwayOvertakes:)``, the meets and
    /// overtakes taken from `core` when the services read the same of
    /// their trains as the plan kept there (decision 1039, see
    /// ``TrafficCoreKey``), and kept there otherwise.
    ///
    /// A plan is worked out again whenever a train sets off, arrives or
    /// makes a visit (``TrafficPlanKey``): with 190 trains of Taiwan
    /// bought whole, nearly every second. Its meets and overtakes read
    /// the services' points (their runs') and of their trains only what
    /// ``TrafficCoreKey`` has, so while that is the same they come out
    /// the same: the same waits, the same points anchored, and the same
    /// things kept along the way (each a pure answer of what it is kept
    /// by). The services are given the trains as they are now, as working
    /// it out again would give them, before decision 366's overtakes,
    /// which read where each train is and how late, are worked out on it.
    func trafficPlan(parts: inout TrafficParts, paths: inout PathMemo, headwayOvertakes: Bool = true, core: inout TrafficCore?) -> TrafficPlan {
        guard isTrafficControlEnabled else { return TrafficPlan() }
        var plan = TrafficPlan()
        var runs: [TrafficParts.Run] = []
        // Running services, and finished ones whose visits a waiting train
        // may still need. No hypothetical trips: the plan depends on the
        // trains' state alone, never on the clock (decision 59, point 6).
        for source in trains where source.position != nil && (source.execution != nil || !source.trafficVisits.isEmpty) {
            guard source.timetable.count >= 2 else { continue }
            let cycle = source.execution?.cycle ?? source.trafficVisits.last?.cycle ?? 0
            let run = TrafficParts.Run(source, cycle: cycle)
            let points: [TrafficPoint]?
            if let kept = parts.points[run] {
                points = kept
            } else {
                points = trafficPoints(of: source, cycle: cycle, paths: &paths)
                parts.points[run] = .some(points)
            }
            if let points, points.count >= 2 {
                plan.services.append(TrafficService(train: source, points: points))
                runs.append(run)
                parts.keep(plan.services[plan.services.count - 1], run: run)
            }
        }
        parts.letGo(ofAllBut: runs)
        guard plan.services.count >= 2 else { return plan }
        // Decision 1039: what the meets and overtakes read of the trains.
        let key = TrafficCoreKey(blockSections: blockSections, entries: zip(plan.services, runs).map { service, run in
            let train = service.train
            var near: TrafficCoreKey.Near?
            if case .onEdge(let traversal, _)? = train.position,
               trafficPlatformEdges(of: train.timetable[0].station, parts: &parts).contains(traversal.edge) {
                near = .init(position: train.position, trail: train.trailEdges, movement: train.movement)
            }
            return .init(run: run, runs: train.execution != nil, first: train.execution?.stop == 0, near: near)
        })
        // Decision 1235: the points by station, built once for the meets,
        // every pass of the overtakes and decision 366's overtakes.
        let index: TrafficPointIndex
        if let kept = core, kept.key == key {
            let services = plan.services
            plan = kept.plan
            parts.moveTables(to: &plan)
            index = kept.index
            for index in plan.services.indices { plan.services[index].train = services[index].train }
            if let audit = Self.answerAudit {
                audit.trafficCoresKept += 1
                var fresh: TrafficCore?
                var freshParts = TrafficParts(), freshPaths = PathMemo()
                let worked = trafficPlan(parts: &freshParts, paths: &freshPaths, headwayOvertakes: false, core: &fresh)
                precondition(worked.services.map(\.points) == plan.services.map(\.points)
                             && worked.services.map(\.train) == plan.services.map(\.train)
                             && worked.waits.sorted(by: Self.trafficWaitOrder) == plan.waits.sorted(by: Self.trafficWaitOrder),
                             "a traffic plan's meets and overtakes kept were not those worked out again")
            }
        } else {
            parts.moveTables(to: &plan)
            for service in plan.services { plan.kept[service.train.id] = parts.kept[service.train.id]?.first }
            if let known = parts.opposite, known.runs == runs { plan.opposite = known.counts }
            index = TrafficPointIndex(plan)
            inferTrafficMeets(&plan, index: index)
            // resolveTraTraffic: one meet pass, up to eight overtaking passes;
            // each accepted overtake rebuilds that train's meets immediately.
            // Decision 1199 (TICK-PERF): build the invariant partner/run table
            // once for all eight passes instead of rebuilding it on every pass.
            let overtakeContext = trafficOvertakeContext(for: plan, runs: runs, kept: &parts.pairs, lines: &paths.trainLines, index: index)
            for _ in 0..<8 {
                if !planTrafficOvertakes(&plan, context: overtakeContext) { break }
            }
            core = TrafficCore(key: key, plan: plan.withoutKeptTables(), index: index)
        }
        defer { parts.keep(plan, runs: runs) }
        // Decision 366: trips of lines that run at a headway.
        // Decision 637: left out only by the report that times it.
        if headwayOvertakes {
            let waits = plan.waits
            planHeadwayOvertakes(&plan, index: index)
            // Decision 2543: it adds waits and moves nothing else, so what
            // it found along the way (the sidings, and the ways through a
            // station) is kept with the meets and overtakes for the next
            // plan of the same runs, which asked for it all again.
            // Decision 2606: those of them kept in `parts` are kept there alone.
            core?.plan = plan.withoutKeptTables()
            core?.plan.waits = waits
        }
        plan.waits.sort(by: Self.trafficWaitOrder)
        return plan
    }

    /// The order of a plan's waits: by train, cycle, stop, station and the
    /// train waited for.
    static func trafficWaitOrder(_ a: ScheduledTrafficWait, _ b: ScheduledTrafficWait) -> Bool {
        if a.train != b.train { return a.train < b.train }
        if a.cycle != b.cycle { return a.cycle < b.cycle }
        if a.stop != b.stop { return a.stop < b.stop }
        if a.station != b.station { return a.station < b.station }
        return a.other < b.other
    }

    /// Complete nominal directional runs. Virtual pass times come from
    /// the same W1 curve as assignRunProfiles/profProgToTime. A reversal
    /// splits the run; no shunting or new reversal is introduced.
    func trafficPoints(of train: Train, cycle: Int64) -> [TrafficPoint]? {
        var paths = PathMemo()
        return trafficPoints(of: train, cycle: cycle, paths: &paths)
    }

    /// ``trafficPoints(of:cycle:)``, with the paths it searches for kept in
    /// `paths`. Decision 620: each leg's way is searched for once, not
    /// twice (``plannedPath(for:from:departing:to:)`` and again to see
    /// whether it is the line's chosen way), and a leg another run of the
    /// line (or another cycle) already searched for is not searched again:
    /// the searches read only the network, so the points are the same.
    func trafficPoints(of train: Train, cycle: Int64, paths: inout PathMemo) -> [TrafficPoint]? {
        let first = train.timetable[0]
        // Decision 2543: every station's berths, asked for once, not again
        // for each leg from each berth of the first call.
        let places = stations.map { (station: $0.id, berths: berths(of: $0.id, length: train.length)) }
        var best: (points: [TrafficPoint], distance: Int64, matched: Int)?
        for berth in berths(of: first.station, length: train.length) {
            var placement = TrainPlacement(position: .onEdge(berth.traversal, offset: berth.offset), trailEdges: [], length: train.length)
            // The first platform contains the whole body.
            var points = [TrafficPoint(station: first.station, stop: 0, cycle: cycle,
                                       arrival: train.scheduledArrival(of: 0, cycle: cycle).seconds,
                                       departure: train.scheduledDeparture(of: 0, cycle: cycle).seconds,
                                       calls: true, berth: berth, distance: 0, onward: 0)]
            var total: Int64 = 0, matched = 0
            var valid = true
            for stop in 1..<train.timetable.count {
                if train.timetable[stop - 1].reverses { placement = turnedRound(placement) }
                let target = train.timetable[stop].station
                // plannedPath(for:from:departing:to:), with the searches kept.
                let preferred = routePreference(for: train, from: stop - 1, to: stop, paths: &paths).flatMap {
                    preferredPath(from: placement.position, preference: $0, length: train.length, memo: &paths)
                }
                guard let path = preferred ?? self.path(from: placement.position, toStation: target, length: train.length, memo: &paths) else { valid = false; break }
                if preferred != nil { matched += 1 }
                let duration = train.scheduledArrival(of: stop, cycle: cycle).seconds - train.scheduledDeparture(of: stop - 1, cycle: cycle).seconds
                let legLimits = speedLimits(from: placement, along: path, below: train.performance.topSpeed)
                // No interpolated points without a physically buildable run.
                let curve = duration > 0 && duration <= RunningCurve.maximumSeconds && path.distance > 0
                    ? RunCurve(length: path.distance, duration: duration * 1000, performance: train.performance, limits: legLimits) : nil
                let stretches = trafficStretches(from: placement.position, along: path)
                var pass: [(distance: Int64, station: StationID, berth: Berth)] = []
                if let curve, path.distance > 0 {
                    for (station, berths) in places where station != points.last!.station && station != target {
                        for place in berths {
                            var before: Int64 = 0
                            for stretch in stretches {
                                if stretch.traversal == place.traversal, place.offset > stretch.from, place.offset < stretch.to {
                                    pass.append((before + place.offset - stretch.from, station, place))
                                }
                                before += stretch.to - stretch.from
                            }
                        }
                    }
                    pass.sort { $0.distance != $1.distance ? $0.distance < $1.distance : $0.station < $1.station }
                    var seen: Set<StationID> = []
                    var previous: Int64 = 0
                    for p in pass where seen.insert(p.station).inserted {
                        let time = train.scheduledDeparture(of: stop - 1, cycle: cycle).seconds + trafficTime(on: curve, distance: p.distance)
                        points.append(TrafficPoint(station: p.station, stop: stop, cycle: cycle, arrival: time, departure: time,
                                                   calls: false, berth: p.berth, distance: p.distance - previous, onward: path.distance - p.distance,
                                                   along: p.distance, legLimits: legLimits))
                        previous = p.distance
                    }
                }
                let there = self.placement(placement, after: path)
                guard case .onEdge(let last, let offset) = there.position else { valid = false; break }
                let part = pass.first.map { _ in path.distance - (points.last!.calls ? 0 : path.distance - points.last!.onward) } ?? path.distance
                points.append(TrafficPoint(station: target, stop: stop, cycle: cycle,
                                           arrival: train.scheduledArrival(of: stop, cycle: cycle).seconds,
                                           departure: train.scheduledDeparture(of: stop, cycle: cycle).seconds,
                                           calls: true, berth: Berth(traversal: last, offset: offset), distance: part, onward: 0,
                                           along: path.distance, legLimits: legLimits))
                placement = there
                let (sum, overflow) = total.addingReportingOverflow(path.distance)
                guard !overflow else { valid = false; break }
                total = sum
            }
            if valid, matched > (best?.matched ?? -1) || matched == best?.matched && total < (best?.distance ?? .max) { best = (points, total, matched) }
        }
        return best?.points
    }

    func trafficStretches(from position: TrainPosition, along path: TrainPath) -> [TrackStretch] {
        guard case .onEdge(let first, let offset) = position else { return [] }
        let traversals = [first] + path.traversals
        return traversals.enumerated().map { i, traversal in
            TrackStretch(traversal: traversal, from: i == 0 ? offset : 0,
                         to: i == traversals.count - 1 ? path.end ?? network.edge(traversal.edge)!.length : network.edge(traversal.edge)!.length)
        }
    }

    /// profProgToTime: first whole second at which the fixed-point curve
    /// reaches the requested distance (binary search, rather than floats).
    func trafficTime(on curve: RunningCurve, distance: Int64) -> Int64 {
        trafficTime(on: .plain(curve), distance: distance)
    }

    /// ``trafficTime(on:distance:)`` on a run's curve (decision 217).
    func trafficTime(on curve: RunCurve, distance: Int64) -> Int64 {
        var (low, high): (Int64, Int64) = (0, curve.duration / 1000)
        while low < high {
            let middle = low + (high - low) / 2
            if curve.distance(at: middle * 1000) >= distance { high = middle } else { low = middle + 1 }
        }
        return low
    }

    /// inferMeetRun's overlap test and arrival/departure anchors. Stopping
    /// calls already meeting the anchor need no extra wait. The advance
    /// anchor (趕它開) makes the other train wait for our actual arrival;
    /// it cannot make a service leave before its timetable (decision 20).
    func inferTrafficMeets(_ plan: inout TrafficPlan, only id: TrainID? = nil, index: TrafficPointIndex? = nil) {
        // Anchoring moves the times, never the stations or calls, so the
        // index holds for the whole pass. Decision 1235: and for every
        // pass of a plan, so one given in `index` is the one built here.
        let meets = index?.meets ?? TrafficMeetIndex(plan)
        for index in plan.services.indices where id == nil || plan.services[index].train.id == id {
            // sections[tracks === 1], derived from the graph: asked only of
            // a point another service calls at, and once, since it walks the
            // network (anchoring moves the times, never the points).
            var sidings = [Bool?](repeating: nil, count: plan.services[index].points.count)
            for _ in 0..<8 {
                let x = plan.services[index]
                guard x.train.execution != nil else { break }
                var candidates: [(point: Int, peer: Int, peerPoint: Int, time: Int64, shift: Int64, clearance: Int64)] = []
                for j in 0..<(x.points.count - 1) {
                    let p = x.points[j], next = x.points[j + 1]
                    // TICK-2: only the points calling at this station that
                    // came from our next one, in service and point order.
                    for found in meets.arriving(plan, at: p.station, from: next.station) where found.service != index {
                        let peer = found.service, k = found.point
                        let y = plan.services[peer]
                        do {
                            let q = y.points[k]
                            let dwell = q.departure - q.arrival
                            let terminal = k == 0 || k == y.points.count - 1
                            guard terminal || dwell >= 30 else { continue }
                            let margin: Int64 = terminal ? 30 : min(30, dwell / 3)
                            let near = min(Self.trafficDifference(p.arrival, q.arrival), Self.trafficDifference(p.arrival, q.departure))
                            let previousCall = (0..<k).reversed().first { y.points[$0].calls }
                            guard let previousCall, near <= 1800 else { continue }
                            if sidings[j] == nil { sidings[j] = trafficHasSiding(at: p, train: x.train, known: &plan.hasSiding) }
                            guard sidings[j] == true else { continue }
                            let end = ((j + 1)..<x.points.count).first { x.points[$0].station == y.points[previousCall].station }
                            guard p.arrival < Self.saturating(GameTime(seconds: q.arrival), plus: margin).seconds,
                                  trafficConflict(x.points, from: j, to: end ?? x.points.count - 1,
                                                  otherFrom: q.arrival, otherTo: y.points[previousCall].departure, exact: end != nil,
                                                  tracks: &plan.tracks) else { continue }
                            let target = Self.saturating(GameTime(seconds: q.arrival), plus: margin).seconds
                            let shift = target - p.departure
                            guard shift > 0, shift <= 300,
                                  !plan.waits.contains(where: { $0.train == x.train.id && $0.station == p.station && $0.stop == p.stop && $0.cycle == p.cycle && $0.other == y.train.id })
                            else { continue }
                            // Do not introduce mutually dependent waits at the
                            // same station. The first smaller shift / ID wins.
                            guard !plan.waits.contains(where: { $0.train == y.train.id && $0.other == x.train.id && $0.station == p.station }) else { continue }
                            candidates.append((j, peer, k, target, shift, margin))
                        }
                    }
                }
                candidates.sort {
                    if $0.shift != $1.shift { return $0.shift < $1.shift }
                    if $0.point != $1.point { return $0.point < $1.point }
                    return plan.services[$0.peer].train.id < plan.services[$1.peer].train.id
                }
                guard let c = candidates.first(where: { trafficStopBuildable(x, at: $0.point, departure: $0.time) }) else { break }
                let p = x.points[c.point], y = plan.services[c.peer], q = y.points[c.peerPoint]
                plan.waits.append(ScheduledTrafficWait(train: x.train.id, station: p.station, stop: p.stop, cycle: p.cycle,
                                                       other: y.train.id, otherStop: q.stop, otherCycle: q.cycle, kind: .meet,
                                                       departure: GameTime(seconds: c.time), clearance: c.clearance))
                applyTrafficAnchor(&plan.services[index], at: c.point, departure: c.time)
            }
        }
        inferTrafficDepartureMeets(&plan, only: id, meets: meets)
    }

    /// TICK-2 (`docs/research/TICK_2_2026-11-13.md`): the points of a
    /// plan's services that call, by their station and the station of the
    /// point before (``arriving(_:at:from:)``) or after
    /// (``leaving(_:at:toward:)``) them, each list in service then point
    /// order, the order the meets once scanned every point of every other
    /// service in. Only stations and calls are read, which anchoring never
    /// moves, so one index holds for a whole pass. Derived, never saved.
    struct TrafficMeetIndex {
        struct Key: Hashable {
            var station: StationID
            var neighbour: StationID
        }
        struct Found: Hashable {
            var service: Int
            var point: Int
        }
        /// Points 1 onward that call, by (station, previous point's station).
        private var arrivals: [Key: [Found]] = [:]
        /// Points 1 to the last but one that call, by (station, next
        /// point's station).
        private var departures: [Key: [Found]] = [:]

        init(_ plan: TrafficPlan) {
            for (service, s) in plan.services.enumerated() where s.points.count >= 2 {
                for k in 1..<s.points.count where s.points[k].calls {
                    arrivals[Key(station: s.points[k].station, neighbour: s.points[k - 1].station), default: []]
                        .append(Found(service: service, point: k))
                    if k < s.points.count - 1 {
                        departures[Key(station: s.points[k].station, neighbour: s.points[k + 1].station), default: []]
                            .append(Found(service: service, point: k))
                    }
                }
            }
        }

        /// The points calling at `station` whose previous point is at
        /// `from`: those ``GameWorld/inferTrafficMeets(_:only:)`` meets.
        func arriving(_ plan: TrafficPlan, at station: StationID, from: StationID) -> [Found] {
            let found = arrivals[Key(station: station, neighbour: from)] ?? []
            if let audit = GameWorld.trafficMeetAudit {
                audit.lookups += 1
                var scanned: [Found] = []
                for (service, y) in plan.services.enumerated() where y.points.count >= 2 {
                    for k in 1..<y.points.count where y.points[k].station == station && y.points[k - 1].station == from && y.points[k].calls {
                        scanned.append(Found(service: service, point: k))
                    }
                }
                precondition(found == scanned, "the indexed arriving points are not the points the scan finds")
            }
            return found
        }

        /// The points calling at `station`, neither a service's first nor
        /// its last, whose next point is at `toward`: those
        /// ``GameWorld/inferTrafficDepartureMeets(_:only:)`` binds.
        func leaving(_ plan: TrafficPlan, at station: StationID, toward: StationID) -> [Found] {
            let found = departures[Key(station: station, neighbour: toward)] ?? []
            if let audit = GameWorld.trafficMeetAudit {
                audit.lookups += 1
                var scanned: [Found] = []
                for (service, y) in plan.services.enumerated() where y.points.count >= 3 {
                    for k in 1..<(y.points.count - 1) where y.points[k].station == station && y.points[k + 1].station == toward && y.points[k].calls {
                        scanned.append(Found(service: service, point: k))
                    }
                }
                precondition(found == scanned, "the indexed leaving points are not the points the scan finds")
            }
            return found
        }
    }

    /// Tests only (TICK-2, `docs/research/TICK_2_2026-11-13.md`): counts
    /// the lookups of ``TrafficMeetIndex`` and has every one checked
    /// against a scan of every point of every service. `nil` in the game.
    final class TrafficMeetAudit: @unchecked Sendable {
        var lookups = 0
    }

    @TaskLocal static var trafficMeetAudit: TrafficMeetAudit?

    /// inferMeetRun's hiMeet / 交會(趕它開) constraint. The sampling
    /// reference advances the passing train's profile; an authoritative
    /// game cannot promise an early arrival. Bind the opposing departure
    /// to that train's actual passage instead (decision 59).
    func inferTrafficDepartureMeets(_ plan: inout TrafficPlan, only id: TrainID?, meets known: TrafficMeetIndex? = nil) {
        // Decision 1235: the index the meets before it read, when given:
        // they anchored departures, and it reads none.
        let meets = known ?? TrafficMeetIndex(plan)
        for x in plan.services where id == nil || x.train.id == id {
            for j in 1..<x.points.count where !x.points[j].calls {
                let p = x.points[j], previous = x.points[j - 1]
                // TICK-2: only the points calling at this station that go on
                // to our previous one, in service and point order. A peer is
                // read once for each point of ours, before any of its points
                // is anchored, as the scan read it.
                var peer = x, loaded = -1
                for found in meets.leaving(plan, at: p.station, toward: previous.station)
                where plan.services[found.service].train.id != x.train.id {
                    let y = found.service, k = found.point
                    if y != loaded { peer = plan.services[y]; loaded = y }
                    guard peer.train.execution != nil else { continue }
                    do {
                        let q = peer.points[k]
                        let dwell = q.departure - q.arrival
                        guard dwell >= 30,
                              trafficHasSiding(at: q, train: peer.train, known: &plan.hasSiding),
                              min(Self.trafficDifference(p.arrival, q.arrival), Self.trafficDifference(p.arrival, q.departure)) <= 1800 else { continue }
                        let margin = min(30, dwell / 3)
                        let nextCall = ((k + 1)..<peer.points.count).first { peer.points[$0].calls }
                        guard let nextCall, p.arrival > q.departure - margin else { continue }
                        let start = (0..<j).reversed().first { x.points[$0].station == peer.points[nextCall].station }
                        guard trafficConflict(x.points, from: start ?? 0, to: j,
                                              otherFrom: peer.points[nextCall].arrival, otherTo: q.departure, exact: start != nil,
                                              tracks: &plan.tracks) else { continue }
                        let target = Self.saturating(GameTime(seconds: p.arrival), plus: margin).seconds
                        guard target - q.departure <= 300,
                              !plan.waits.contains(where: { $0.station == p.station && ($0.train == x.train.id || $0.train == peer.train.id) }),
                              trafficStopBuildable(peer, at: k, departure: target) else { continue }
                        plan.waits.append(ScheduledTrafficWait(train: peer.train.id, station: p.station, stop: q.stop, cycle: q.cycle,
                                                               other: x.train.id, otherStop: p.stop, otherCycle: p.cycle, kind: .meet,
                                                               departure: GameTime(seconds: target), clearance: margin))
                        applyTrafficAnchor(&plan.services[y], at: k, departure: target)
                    }
                }
            }
        }
    }

    /// inferMeetRun/conflictOn: inspect every single-track interval in
    /// the common run. Exact common endpoints use distance interpolation;
    /// an unmatched endpoint uses the source's conservative time envelope.
    func trafficConflict(_ points: [TrafficPoint], from a: Int, to b: Int, otherFrom: Int64, otherTo: Int64, exact: Bool,
                         tracks: inout [TrafficSection: Int]) -> Bool {
        guard a < b else { return false }
        let length = points[(a + 1)...b].reduce(Int64(0)) { $0 + $1.distance }
        var distance: Int64 = 0
        for i in a..<b {
            let nextDistance = distance + points[i + 1].distance
            defer { distance = nextDistance }
            let section = TrafficSection(from: points[i].station, to: points[i + 1].station)
            let count = tracks[section] ?? parallelTracks(between: section.from, and: section.to)
            tracks[section] = count
            guard count == 1 else { continue }
            let y0 = exact && length > 0 ? Self.trafficInterpolate(otherFrom, otherTo, nextDistance, length) : min(otherFrom, otherTo)
            let y1 = exact && length > 0 ? Self.trafficInterpolate(otherFrom, otherTo, distance, length) : max(otherFrom, otherTo)
            if (i == a ? points[a].departure : points[i].arrival) < y1 && y0 < points[i + 1].arrival { return true }
        }
        return false
    }

    static func trafficInterpolate(_ a: Int64, _ b: Int64, _ numerator: Int64, _ denominator: Int64) -> Int64 {
        let low = min(a, b), high = max(a, b)
        let width = UInt64(bitPattern: high) &- UInt64(bitPattern: low)
        let n = UInt64(a <= b ? numerator : denominator - numerator)
        let part = UInt64(denominator).dividingFullWidth(width.multipliedFullWidth(by: n)).quotient
        return Int64(bitPattern: UInt64(bitPattern: low) &+ part)
    }

    static func trafficDifference(_ a: Int64, _ b: Int64) -> Int64 {
        let (value, overflow) = max(a, b).subtractingReportingOverflow(min(a, b))
        return overflow ? .max : value
    }

    /// The curve limits from point `from` to point `to` of `points`, on
    /// one leg, measured from `from` (decision 217).
    static func trafficLimits(_ points: [TrafficPoint], from: Int, to: Int) -> [TrackSpeedLimit] {
        let start = points[from].calls ? 0 : points[from].along, end = points[to].along
        return points[to].legLimits.compactMap { limit in
            let (low, high) = (max(limit.start, start), min(limit.end, end))
            return low < high ? TrackSpeedLimit(start: low - start, end: high - start, speed: limit.speed) : nil
        }
    }

    /// overtakeRunBuildable: both new stopping runs must fit, with the W1
    /// alternatives tried by RunningCurve, under the curve limits of the
    /// way (decision 217). Existing calls are boundaries.
    func trafficStopBuildable(_ service: TrafficService, at j: Int, departure: Int64) -> Bool {
        let points = service.points
        var a = j - 1, b = j + 1
        while a > 0 && !points[a].calls && points[a].departure == points[a].arrival { a -= 1 }
        while b < points.count - 1 && !points[b].calls && points[b].departure == points[b].arrival { b += 1 }
        func can(_ from: Int, _ to: Int, _ seconds: Int64) -> Bool {
            let distance = points[(from + 1)...to].reduce(Int64(0)) { $0 + $1.distance }
            return distance > 0 && seconds > 0 && seconds <= RunningCurve.maximumSeconds
                && RunCurve(length: distance, duration: seconds * 1000, performance: service.train.performance,
                            limits: Self.trafficLimits(points, from: from, to: to)) != nil
        }
        return (j == 0 || can(a, j, points[j].arrival - points[a].departure)) && can(j, b, points[b].arrival - departure)
    }

    /// reanchorRunProfile/applyRunProfile adapted to an actual station
    /// stop: rebuild the outgoing W1 profile while keeping the next call's
    /// time fixed. Never propagate an arbitrary shift through the timetable.
    func applyTrafficAnchor(_ service: inout TrafficService, at j: Int, departure: Int64) {
        service.points[j].departure = max(service.points[j].departure, departure)
        var b = j + 1
        while b < service.points.count - 1 && !service.points[b].calls && service.points[b].arrival == service.points[b].departure { b += 1 }
        let distance = service.points[(j + 1)...b].reduce(Int64(0)) { $0 + $1.distance }
        let seconds = service.points[b].arrival - service.points[j].departure
        guard distance > 0, seconds > 0, seconds <= RunningCurve.maximumSeconds,
              let curve = RunCurve(length: distance, duration: seconds * 1000, performance: service.train.performance,
                                   limits: Self.trafficLimits(service.points, from: j, to: b))
        else { return }
        var covered: Int64 = 0
        for i in (j + 1)..<b {
            covered += service.points[i].distance
            let time = service.points[j].departure + trafficTime(on: curve, distance: covered)
            service.points[i].arrival = time
            service.points[i].departure = time
        }
    }

    /// Direct translation of proposal, rebuild and relied-on ordering.
    /// The game's slow trains may also use their existing dwell at a call.
    func planTrafficOvertakes(_ plan: inout TrafficPlan) -> Bool {
        var known = TrainLineIndex()
        return planTrafficOvertakes(&plan, lines: &known)
    }

    /// Decision 1199 (TICK-PERF): invariant pair and common-station run table
    /// shared across all up-to-8 passes of ``planTrafficOvertakes(_:context:)``.
    /// Anchoring only modifies arrival/departure times, never stations, lines,
    /// route preferences or common-station runs.
    struct TrafficOvertakeContext {
        struct Pair {
            var ia: Int
            var ib: Int
            let physical: Bool
            var timetabled: Bool
            let runs: [[(ai: Int, bi: Int)]]
        }
        let pairs: [Pair]
        /// Decision 1235: the plan's points by station (see
        /// ``TrafficPointIndex``), for all the passes.
        let index: TrafficPointIndex
    }

    /// Decision 2543: the pairs of the last plan worked out, by the runs
    /// of its services. What two services share reads their runs (their
    /// points and timetables), and the lines, which do not change while
    /// the table is kept (``TrafficParts``); when one train of a hundred
    /// goes on to its next run, the pairs of the other ninety-nine are as
    /// they were. Derived, never saved.
    struct TrafficPairTable {
        struct Service {
            var run: TrafficParts.Run
            var prefers: Bool
            /// The first point at each of its stations.
            var first: [StationID: Int]
            /// Its directed runs, once a pair has asked for them.
            var directed: TrafficRuns?
        }
        var services: [Service] = []
        /// For each service, its pairs with those after it, in order.
        var pairs: [[TrafficOvertakeContext.Pair]] = []
    }

    func trafficOvertakeContext(for plan: TrafficPlan, lines known: inout TrainLineIndex, index: TrafficPointIndex? = nil) -> TrafficOvertakeContext {
        var none = TrafficPairTable()
        let runs = plan.services.map { TrafficParts.Run($0.train, cycle: $0.points.first?.cycle ?? 0) }
        return trafficOvertakeContext(for: plan, runs: runs, kept: &none, lines: &known, index: index ?? TrafficPointIndex(plan))
    }

    /// ``trafficOvertakeContext(for:lines:index:)`` of a plan whose
    /// services are of `runs`, the pairs of two services that were both in
    /// the plan before, of the same runs, taken from `table` (decision
    /// 2543), which is then this plan's.
    func trafficOvertakeContext(for plan: TrafficPlan, runs: [TrafficParts.Run], kept table: inout TrafficPairTable,
                                lines known: inout TrainLineIndex, index: TrafficPointIndex) -> TrafficOvertakeContext {
        let count = plan.services.count
        // Where each service was in the plan before. Both are in the order
        // of the trains, which one walk along the two keeps to: one the
        // walk cannot place is worked out again.
        var was = [Int?](repeating: nil, count: count), now = [Int?](repeating: nil, count: table.services.count)
        var next = 0
        for s in 0..<count {
            while next < table.services.count, table.services[next].run.train < runs[s].train { next += 1 }
            guard next < table.services.count else { break }
            if table.services[next].run == runs[s] { (was[s], now[next]) = (next, s); next += 1 }
        }
        var services: [TrafficPairTable.Service] = []
        services.reserveCapacity(count)
        for s in 0..<count {
            if let old = was[s] { services.append(table.services[old]); continue }
            let service = plan.services[s]
            services.append(.init(
                run: runs[s],
                prefers: hasRoutePreferences(service.train, known: &known),
                first: service.points.indices.reversed().reduce(into: [:]) { $0[service.points[$1].station] = $1 }
            ))
        }
        let real = blockSections ? plan.services.map { followsRealTimetable($0.train) } : []
        func timetabled(_ ia: Int, _ ib: Int) -> Bool { blockSections && real[ia] && real[ib] }
        func worked(_ ia: Int, _ ib: Int) -> TrafficOvertakeContext.Pair? {
            let physical = services[ia].prefers || services[ib].prefers
            let rawRuns: [[(ai: Int, bi: Int)]]
            if physical {
                for s in [ia, ib] where services[s].directed == nil { services[s].directed = Self.trafficRuns(plan.services[s]) }
                rawRuns = preferredTrafficCommon(plan.services[ia], services[ia].directed!, plan.services[ib], services[ib].directed!)
            } else {
                var common: [(ai: Int, bi: Int)] = []
                for (j, p) in plan.services[ib].points.enumerated() {
                    if let i = services[ia].first[p.station] { common.append((i, j)) }
                }
                rawRuns = [common]
            }
            let valid = rawRuns.filter { common in
                common.count >= 2 && zip(common, common.dropFirst()).allSatisfy({ $0.ai < $1.ai })
            }
            return valid.isEmpty ? nil : .init(ia: ia, ib: ib, physical: physical, timetabled: timetabled(ia, ib), runs: valid)
        }
        var pairs = [[TrafficOvertakeContext.Pair]](repeating: [], count: count)
        let partners = Self.trafficPartners(services.map(\.first), new: was.map { $0 == nil }, at: index.points)
        for ia in 0..<count {
            var mine: [TrafficOvertakeContext.Pair] = []
            if let old = was[ia] {
                mine.reserveCapacity(table.pairs[old].count + partners[ia].count)
                for var pair in table.pairs[old] {
                    guard let ib = now[pair.ib] else { continue }
                    (pair.ia, pair.ib, pair.timetabled) = (ia, ib, timetabled(ia, ib))
                    mine.append(pair)
                }
            }
            let kept = mine.count
            for ib in partners[ia] { if let pair = worked(ia, ib) { mine.append(pair) } }
            if kept > 0, mine.count > kept { mine.sort { $0.ib < $1.ib } }
            pairs[ia] = mine
        }
        table = TrafficPairTable(services: services, pairs: pairs)
        return TrafficOvertakeContext(pairs: pairs.flatMap { $0 }, index: index)
    }

    /// ``planTrafficOvertakes(_:)``, the trains' lines looked up in `known`
    /// (decision 703).
    func planTrafficOvertakes(_ plan: inout TrafficPlan, lines known: inout TrainLineIndex) -> Bool {
        let context = trafficOvertakeContext(for: plan, lines: &known)
        return planTrafficOvertakes(&plan, context: context)
    }

    /// Decision 1199 (TICK-PERF): ``planTrafficOvertakes(_:lines:)`` reusing
    /// precomputed `context` and avoiding `TrafficService` copies on pairs
    /// without an order swap.
    func planTrafficOvertakes(_ plan: inout TrafficPlan, context: TrafficOvertakeContext) -> Bool {
        typealias Proposal = TrafficOvertakeProposal
        var proposals: [Proposal] = []
        for pair in context.pairs {
            let ia = pair.ia, ib = pair.ib, physical = pair.physical, timetabled = pair.timetabled
            for common in pair.runs {
                for n in 0..<(common.count - 1) {
                    let p = common[n], q = common[n + 1]
                    guard q.ai == p.ai + 1, q.bi == p.bi + 1 else { continue }
                    let d0 = plan.services[ia].points[p.ai].departure - plan.services[ib].points[p.bi].departure
                    let d1 = plan.services[ia].points[q.ai].arrival - plan.services[ib].points[q.bi].arrival
                    guard d0 != 0, d1 != 0, (d0 < 0) != (d1 < 0) else { continue }
                    // Same physical corridor, in the same direction.
                    if physical {
                        guard preferredTrafficSharesCorridor(&plan, ia, from: p.ai, to: q.ai, ib, from: p.bi, to: q.bi) else { continue }
                    } else {
                        guard sameTrafficCorridor(&plan, ia, p.ai, ib, p.bi),
                              sameTrafficCorridor(&plan, ia, q.ai, ib, q.bi) else { continue }
                    }
                    let slow = d0 < 0 ? ia : ib, fast = d0 < 0 ? ib : ia
                    let l = plan.services[slow], f = plan.services[fast]
                    guard l.train.execution != nil else { continue }
                    let perf = l.train.performance
                    let need = 30 + (perf.topSpeed * 1000 + perf.braking - 1) / perf.braking
                    var look: Int64 = 0
                    for c in stride(from: n, through: 0, by: -1) {
                        let lc = d0 < 0 ? common[c].ai : common[c].bi, fc = d0 < 0 ? common[c].bi : common[c].ai
                        if c < n, (common[c + 1].ai != common[c].ai + 1 || common[c + 1].bi != common[c].bi + 1) { break }
                        look += l.points[lc + 1].distance
                        if look > 25 * 64_000 { break }
                        let st = l.points[lc], fst = f.points[fc]
                        let dep = Self.saturating(GameTime(seconds: fst.departure), plus: 30).seconds
                        guard fst.arrival - st.arrival >= need, dep - st.arrival <= 600,
                              dep > st.departure, trafficHasSiding(at: st, train: l.train, known: &plan.hasSiding),
                              !plan.waits.contains(where: { $0.train == l.train.id && $0.station == st.station && $0.stop == st.stop && $0.cycle == st.cycle && $0.departure.seconds >= dep })
                        else { continue }
                        guard overtakeTrackFree(&plan, service: slow, at: lc, departure: dep, index: context.index) else { continue }
                        let proposal = Proposal(slow: slow, fast: fast, point: lc, fastPoint: fc, departure: dep, need: need)
                        if let old = proposals.firstIndex(where: { $0.slow == slow && $0.point == lc }) {
                            if proposals[old].departure < dep { proposals[old] = proposal }
                        } else { proposals.append(proposal) }
                        break
                    }
                }
                // Decision 294: the overtake a real timetable already
                // has, within the slow train's call.
                if timetabled {
                    for n in 0..<(common.count - 1) {
                        guard let proposal = timetabledOvertake(&plan, ia, ib, at: common[n], next: common[n + 1], physical: physical, index: context.index) else { continue }
                        if let old = proposals.firstIndex(where: { $0.slow == proposal.slow && $0.point == proposal.point }) {
                            if proposals[old].departure < proposal.departure { proposals[old] = proposal }
                        } else { proposals.append(proposal) }
                    }
                }
            }
        }
        proposals.sort { $0.slow != $1.slow ? $0.slow < $1.slow : $0.point < $1.point }
        var rebuilt: Set<Int> = [], relied: Set<Int> = []
        var changed = false
        for p in proposals {
            let l = plan.services[p.slow], f = plan.services[p.fast]
            let st = l.points[p.point], fst = f.points[p.fastPoint]
            guard !rebuilt.contains(p.fast), !relied.contains(p.slow),
                  (!rebuilt.contains(p.slow) || (p.departure - st.arrival <= 600 && fst.arrival - st.arrival >= p.need)),
                  overtakeTrackFree(&plan, service: p.slow, at: p.point, departure: p.departure, index: context.index),
                  trafficStopBuildable(l, at: p.point, departure: p.departure)
            else { continue }
            plan.waits.removeAll { $0.train == l.train.id && $0.station == st.station && $0.stop == st.stop && $0.cycle == st.cycle }
            plan.waits.append(ScheduledTrafficWait(train: l.train.id, station: st.station, stop: st.stop, cycle: st.cycle,
                                                   other: f.train.id, otherStop: fst.stop, otherCycle: fst.cycle,
                                                   kind: .overtake, departure: GameTime(seconds: p.departure), clearance: 30, hold: p.hold))
            applyTrafficAnchor(&plan.services[p.slow], at: p.point, departure: p.departure)
            rebuilt.insert(p.slow); relied.insert(p.fast); changed = true
            inferTrafficMeets(&plan, only: l.train.id, index: context.index)
        }
        return changed
    }

    /// Decision 878, later (TICK-TAIWAN): for each service (by its
    /// stations, `first`), the services after it that share two of its
    /// stations or more, in ascending order: the only pairs
    /// ``planTrafficOvertakes(_:lines:)`` can propose an overtake for.
    static func trafficPartners(_ first: [[StationID: Int]]) -> [[Int]] {
        var calling: [StationID: [TrafficMeetIndex.Found]] = [:]
        for (index, stations) in first.enumerated() {
            for (station, point) in stations { calling[station, default: []].append(.init(service: index, point: point)) }
        }
        return trafficPartners(first, new: Array(repeating: true, count: first.count)) { calling[$0]! }
    }

    /// ``trafficPartners(_:)``, of the pairs with a service that is `new`
    /// alone (decision 2543); `points` gives the services' points at a
    /// station, in service order.
    static func trafficPartners(_ first: [[StationID: Int]], new: [Bool], at points: (StationID) -> [TrafficMeetIndex.Found]) -> [[Int]] {
        var partners = [[Int]](repeating: [], count: first.count)
        var shared = [Int](repeating: 0, count: first.count)
        for a in first.indices where new[a] {
            for b in shared.indices { shared[b] = 0 }
            for station in first[a].keys {
                var last = -1
                for found in points(station) where found.service != last {
                    last = found.service
                    shared[last] += 1
                }
            }
            // A pair of two new ones is found once, from the earlier.
            for b in first.indices where shared[b] >= 2 && b != a && (b > a || !new[b]) {
                partners[min(a, b)].append(max(a, b))
            }
        }
        for a in partners.indices { partners[a].sort() }
        return partners
    }

    /// Decision 294: the overtake the timetables of the services at `ia`
    /// and `ib`, both of lines with runs, already have at their common
    /// point `at`: one calls there, arrives before the other comes and is
    /// due to leave after the other has left or passed, and both go on to
    /// the common point `next` along the same track. The one that calls
    /// waits there until the other has left or passed, and 30 seconds
    /// more, as ``planTrafficOvertakes(_:)`` has a slow train wait, when a
    /// siding keeps it clear of the other's way. ``planTrafficOvertakes(_:)``
    /// finds only trains that would meet between two points (decision 59),
    /// and a real timetable passes its slow trains at their calls. Asked
    /// only with block sections on.
    func timetabledOvertake(_ plan: inout TrafficPlan, _ ia: Int, _ ib: Int, at point: (ai: Int, bi: Int), next: (ai: Int, bi: Int),
                            physical: Bool, index: TrafficPointIndex? = nil) -> TrafficOvertakeProposal? {
        guard next.ai == point.ai + 1, next.bi == point.bi + 1 else { return nil }
        let pa = plan.services[ia].points[point.ai], pb = plan.services[ib].points[point.bi]
        let slow: Int, fast: Int, sp: Int, fp: Int
        if pa.calls, pa.arrival < pb.arrival, pa.departure > pb.departure {
            (slow, fast, sp, fp) = (ia, ib, point.ai, point.bi)
        } else if pb.calls, pb.arrival < pa.arrival, pb.departure > pa.departure {
            (slow, fast, sp, fp) = (ib, ia, point.bi, point.ai)
        } else { return nil }
        if physical {
            guard preferredTrafficSharesCorridor(&plan, ia, from: point.ai, to: next.ai, ib, from: point.bi, to: next.bi) else { return nil }
        } else {
            guard sameTrafficCorridor(&plan, ia, next.ai, ib, next.bi) else { return nil }
        }
        let l = plan.services[slow], f = plan.services[fast]
        guard l.train.execution != nil else { return nil }
        let st = l.points[sp], fst = f.points[fp]
        let departure = Self.saturating(GameTime(seconds: fst.departure), plus: 30).seconds
        guard departure > st.arrival, trafficHasSiding(at: st, train: l.train, known: &plan.hasSiding),
              !plan.waits.contains(where: { $0.train == l.train.id && $0.station == st.station && $0.stop == st.stop && $0.cycle == st.cycle && $0.departure.seconds >= departure }),
              overtakeTrackFree(&plan, service: slow, at: sp, departure: departure, index: index)
        else { return nil }
        return TrafficOvertakeProposal(slow: slow, fast: fast, point: sp, fastPoint: fp, departure: departure, need: 0, hold: Self.timetabledOvertakeHold)
    }

    func trafficHasSiding(at point: TrafficPoint, train: Train, known: inout [TrafficSidingQuery: Bool]) -> Bool {
        let next = point.calls ? point.stop + 1 : point.stop
        guard train.timetable.indices.contains(next) else { return false }
        let main = point.berth
        // A service already placed at its first call on the main cannot
        // change berth before waiting without an extra shunting movement.
        // Leave this case to V1/V2 instead of blocking a passing express.
        if point.calls, point.stop == 0, train.execution?.stop == 0,
           isStopped(train, at: point.station),
           case .onEdge(let actual, _)? = train.position, actual.edge == main.traversal.edge { return false }
        // The rest reads the network alone.
        let query = TrafficSidingQuery(station: point.station, main: main, next: train.timetable[next].station, length: train.length)
        if let answer = known[query] { return answer }
        let direction = network.edge(main.traversal.edge)!
        let outgoing = main.traversal.direction == .forward ? direction.to : direction.from
        let answer = berths(of: point.station, length: train.length).contains { berth in
            guard berth.traversal.edge != main.traversal.edge, let edge = network.edge(berth.traversal.edge),
                  (berth.traversal.direction == .forward ? edge.to : edge.from) != (main.traversal.direction == .forward ? direction.from : direction.to)
            else { return false }
            let position = TrainPosition.onEdge(berth.traversal, offset: berth.offset)
            return path(from: position, toStation: query.next, length: train.length) != nil
                || transitions(after: berth.traversal).contains(where: { network.edge($0.edge)?.to == outgoing })
        }
        known[query] = answer
        return answer
    }

    func trafficReleased(_ wait: ScheduledTrafficWait) -> GameTime? {
        guard let peer = train(id: wait.other) else { return clock.now }
        if let visit = peer.trafficVisits.first(where: { $0.station == wait.station && $0.stop == wait.otherStop && $0.cycle == wait.otherCycle }) {
            let event = wait.kind == .meet ? visit.arrival : visit.departure
            if let event { return Self.saturating(event, plus: wait.clearance) }
            // Its service ended there: it never leaves.
            return peer.execution == nil ? clock.now : nil
        }
        // Services already beyond a call in an older save have no visit
        // history: wait conservatively from their last actual arrival.
        if let execution = peer.execution,
           execution.cycle > wait.otherCycle || (execution.cycle == wait.otherCycle && execution.stop > wait.otherStop),
           let times = peer.times { return Self.saturating(times.arrival, plus: wait.clearance) }
        // A service that has ended (or stopped) will not come.
        return peer.execution == nil ? clock.now : nil
    }

    /// Decision 294: when `wait`, an overtake a real timetable has, stops
    /// keeping `train` (its train) however late the express is: its
    /// ``ScheduledTrafficWait/hold`` past when the train is due to leave.
    /// `nil` for any other wait, or before the train's departure is known.
    func trafficHoldEnd(_ wait: ScheduledTrafficWait, of train: Train) -> GameTime? {
        guard let hold = wait.hold, let due = departureDue(of: train) else { return nil }
        return Self.saturating(due, plus: hold)
    }

    /// The scheduled wait keeping `train` at its station, as the plan and
    /// the actual visits have it, before asking whether the train waited
    /// for can come at all (see ``currentTrafficWait(_:plan:memo:)``).
    func pendingTrafficWait(_ train: Train, plan: TrafficPlan) -> ScheduledTrafficWait? {
        guard isTrafficControlEnabled, let execution = train.execution, standingPoint(of: train) != nil else { return nil }
        return plan.waits.first { wait in
            guard wait.train == train.id, wait.stop == execution.stop, wait.cycle == execution.cycle,
                  isStopped(train, at: wait.station) else { return false }
            if let end = trafficHoldEnd(wait, of: train), clock.now >= end { return false }
            let released = trafficReleased(wait)
            return released == nil || clock.now < max(wait.departure, released!)
        }
    }

    /// The scheduled wait keeping `train` at its station (decision 59). A
    /// wait is only worth keeping for a train that is on its way: follow
    /// who waits for whom from `train`, and drop the wait when that comes
    /// back to a train already met (they would wait for each other for
    /// ever), or ends at a train that itself waits for a route (see
    /// ``waitingRoute(of:memo:)``) or, since decision 204, is due to leave
    /// a stop with no way to its next call (see ``isStranded(_:memo:)``).
    /// Traffic control then works as it does without a plan (decisions 57
    /// and 58), and a deadlock among them is found and reported as any
    /// other.
    func currentTrafficWait(_ train: Train, plan: TrafficPlan, memo: inout DirectionMemo) -> ScheduledTrafficWait? {
        guard let wait = pendingTrafficWait(train, plan: plan) else { return nil }
        var met: Set<TrainID> = [train.id]
        var other = wait.other
        while let next = self.train(id: other) {
            guard met.insert(other).inserted else { return nil }
            if let further = pendingTrafficWait(next, plan: plan) {
                other = further.other
                continue
            }
            if let request = waitingRoute(of: next, memo: &memo) {
                // Decision 1595: the chase below is for a single-track meet
                // only (`wait`, the train's own wait, decides at every step);
                // an overtake on double track lets go of its express held
                // short of the station, as decisions 59 and 294 have it.
                guard !request.departs, wait.kind == .meet else { return nil }
                // Decision 1363: a train following another into a siding holds
                // a partial reservation (`!request.departs`), not a stopped
                // departure; chase the train holding its remaining route only
                // when `next` is itself stopped short so a moving meet/overtake
                // service does not break its waiter's hold prematurely.
                let step = travelling(next, distance: 1, memo: &memo)
                guard step.position == next.position && step.cursor == next.movement.cursor else { return nil }
                let route = envelopeCover(of: next, memo: &memo)
                if let blocker = holder(of: route, except: next.id, holders: trackHolders(memo: &memo)),
                   let blockerTrain = self.train(id: blocker), blockerTrain.execution != nil {
                    other = blocker
                    continue
                }
                return nil
            }
            return !isStranded(next, memo: &memo) ? wait : nil
        }
        return wait
    }

    /// Decision 204: `train` is due to leave the stop it waits at and has
    /// no path to its next call, so it does not come until the track
    /// changes; a train waiting to meet it would wait for ever.
    func isStranded(_ train: Train, memo: inout DirectionMemo) -> Bool {
        guard case .waitingAtStop(let stop, let cycle)? = train.execution,
              let due = departureDue(of: train), due <= clock.now,
              case .noRoute = leaving(train, stop: stop, cycle: cycle, memo: &memo.paths) else { return false }
        return true
    }
}

extension GameWorld {
    /// §7 generalized costs. No defaults were readable in the binary.
    /// 400 m station cost; 800 m berth mismatch dominates a local turnout
    /// but never authorizes a route beyond V1's 400 m detour allowance.
    static let trafficStationPenalty: Int64 = 25_600
    static let trafficMismatchPenalty: Int64 = 51_200

    /// Decision 1235 (TICK-PERF-2): `memo` is the whole memo, not its
    /// paths alone, so that the way to a berth clear of an overtake reads
    /// the other trains' ways from it (see
    /// ``scheduledBerthPath(_:from:target:stop:normal:plan:berthPenalty:edgePenalty:memo:)``).
    func scheduledPath(for train: Train, from start: TrainPosition, to call: StationID, plan: TrafficPlan, memo: inout DirectionMemo) -> (path: TrainPath, seconds: Int64?)? {
        // Without a wait nothing is costed or retimed, so there is no
        // scheduled way to work out.
        guard !plan.waits.isEmpty, let execution = train.execution, let service = plan.services.first(where: { $0.train.id == train.id }),
              let normal = path(from: start, toStation: call, length: train.length, memo: &memo.paths) else { return nil }
        let stop: Int
        if case .waitingAtStop = execution { stop = train.call(after: execution.stop, cycle: execution.cycle)?.stop ?? execution.stop }
        else { stop = execution.stop }
        let waits = plan.waits.filter { $0.train == train.id && $0.stop == stop && $0.cycle == execution.cycle && $0.station != call }
        var target = call
        var targetPoint = service.points.first { $0.stop == stop && $0.calls }
        var bestDistance: Int64 = .max
        for wait in waits {
            if train.trafficVisits.contains(where: { $0.station == wait.station && $0.stop == stop && $0.cycle == wait.cycle && $0.departure != nil }) { continue }
            guard let to = path(from: start, toStation: wait.station, length: train.length, memo: &memo.paths), to.distance > 0,
                  to.distance < normal.distance, to.distance < bestDistance else { continue }
            bestDistance = to.distance
            target = wait.station
            targetPoint = service.points.first { $0.station == target && $0.stop == stop }
        }
        var berthPenalty: [Berth: Int64] = [:]
        var edgePenalty: [TrackEdgeID: Int64] = [:]
        var known = plan.hasSiding
        // Only stations with a scheduled conflict activate these costs.
        for station in Set(plan.waits.map(\.station)).sorted() {
            guard let j = service.points.firstIndex(where: { $0.station == station && ($0.stop == stop || $0.station == target) }) else { continue }
            let point = service.points[j]
            let stopsHere = point.calls || plan.waits.contains(where: { $0.train == train.id && $0.station == station && $0.stop == point.stop })
            // Decision 526: where keeping left (decision 202) takes the
            // nominal way off the straight one, the straight way is the
            // main: a train passing through keeps to it, and one that
            // stops leaves it for the loop it keeps to.
            let straight = trafficStraightBerth(service, at: j).traversal.edge
            let corridor = stopsHere ? point.berth.traversal.edge : straight
            for platform in network.platforms(of: station) {
                // The shortest nominal corridor is the main line;
                // a parallel platform edge is a loop, independent of ID.
                if platform.edge != corridor {
                    edgePenalty[platform.edge] = Self.trafficStationPenalty + (stopsHere ? 0 : Self.trafficMismatchPenalty)
                }
            }
            if station == target, stopsHere, trafficHasSiding(at: point, train: train, known: &known) {
                for berth in berths(of: station, length: train.length) where berth.traversal.edge == straight {
                    berthPenalty[berth] = Self.trafficMismatchPenalty
                }
            }
        }
        let timingChanged = service.points.contains { p in
            p.calls && p.stop == execution.stop && p.departure != train.scheduledDeparture(of: p.stop, cycle: p.cycle).seconds
        }
        guard timingChanged || !berthPenalty.isEmpty || !edgePenalty.isEmpty || target != call,
              let chosen = scheduledBerthPath(train, from: start, target: target, stop: stop, normal: normal, plan: plan, berthPenalty: berthPenalty, edgePenalty: edgePenalty, memo: &memo)
        else { return nil }
        let there = placement(TrainPlacement(position: start, trailEdges: train.trailEdges, length: train.length), after: chosen)
        let onward = target == call ? 0 : path(from: there.position, toStation: call, length: train.length, memo: &memo.paths)?.distance
        guard let onward, chosen.distance <= normal.distance + Self.detourAllowance - onward else { return nil }
        let seconds: Int64?
        if let point = targetPoint {
            let departure: Int64
            if case .waitingAtStop = execution {
                departure = service.points.first(where: { $0.calls && $0.stop == execution.stop })?.departure
                    ?? train.scheduledDeparture(of: execution.stop, cycle: execution.cycle).seconds
            } else if let last = service.points.first(where: { p in
                train.trafficVisits.contains(where: { $0.station == p.station && $0.stop == p.stop && $0.cycle == p.cycle && $0.departure != nil }) && isStopped(train, at: p.station)
            }) { departure = last.departure }
            else { departure = clock.now.seconds }
            seconds = max(0, point.arrival - departure)
        } else { seconds = nil }
        return (chosen, seconds)
    }

}
