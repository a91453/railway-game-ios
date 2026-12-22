// Railway noise (ARCHITECTURE decision 1805): how loud the trains of the
// world's lines are on each 64 m cell near the track, in "game decibels",
// and how many of the trains near a station burn fuel. Worked out when
// asked from the track, the lines and the land; never saved, and nothing in
// the simulation reads it yet.
//
// Everything is whole numbers: levels are tenths of a decibel (`640` is
// 64.0 dB), distances world units (64 a metre), and levels are added and
// divided through one table of energies (``RailNoise/energy``), so every
// platform gives the same grid.
//
// A cell hears each edge of track once, from the nearest of its 16 m
// pricing lengths:
//
//     level = L25 of its trains              (the traction, freight, speed
//                                             and the trains a day)
//           + the structure there            (cutting −5, viaduct +3 dB, …)
//           − the noise barrier on that side
//           − 10·log10(d / 25 m)             (15· over soft ground)
//
// and the energies of the edges add up. The track is a line source, so each
// doubling of the distance takes 3 dB, or 4.5 dB over soft ground. The
// values are game values that keep the order real measurements have;
// `docs/decisions/1805.md` says where each comes from.

extension TrainTraction {
    /// How loud 100 trains a day are 25 m from the middle of the track, in
    /// tenths of a game decibel.
    public var l25: Int32 {
        switch self {
        case .rubberTyre: 600
        case .electricMultiple: 640
        case .electricLocoHauled: 670
        case .highSpeed: 680
        case .dieselMultiple: 690
        case .dieselLocoHauled: 720
        case .steam: 730
        }
    }
}

/// How much of a noise barrier a side of the track has: one scale of five
/// for every structure. No track has one yet; ``GameWorld/railNoiseGrid(barrierProvider:)``
/// asks its caller.
public enum NoiseBarrierRank: Int, CaseIterable, Comparable, Hashable, Sendable {
    case none
    /// A 1.1 m parapet, which does not hide the train.
    case lowParapet110cm
    /// A 2.4 m absorbing wall.
    case absorptiveWall240cm
    /// A 3.6 m wall leaning over the track.
    case semiEnclosedHood360cm
    /// A tube round the track.
    case fullAcousticTube

    public static func < (lhs: NoiseBarrierRank, rhs: NoiseBarrierRank) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// The tenths of a decibel it takes off: 0, 30, 80, 110 and 150. The
    /// upper floors of a high-rise look over the two lower walls, which take
    /// off half there.
    public func insertionLoss(highRise: Bool = false) -> Int32 {
        switch self {
        case .none: 0
        case .lowParapet110cm: highRise ? 15 : 30
        case .absorptiveWall240cm: highRise ? 40 : 80
        case .semiEnclosedHood360cm: 110
        case .fullAcousticTube: 150
        }
    }
}

/// The bands noise maps are drawn in, those of the European Union's
/// Environmental Noise Directive (2002/49/EC, annex VI).
public enum NoiseBand: Int, CaseIterable, Comparable, Hashable, Sendable {
    case below55
    case from55
    case from60
    case from65
    case from70
    case from75

    /// The band of a level in tenths of a decibel.
    public init(decibels: Int32) {
        self = switch decibels {
        case ..<550: .below55
        case ..<600: .from55
        case ..<650: .from60
        case ..<700: .from65
        case ..<750: .from70
        default: .from75
        }
    }

    public static func < (lhs: NoiseBand, rhs: NoiseBand) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// The rules and the arithmetic of railway noise (decision 1805).
public enum RailNoise {
    // MARK: - Energies

    /// The highest level the table holds, 120.0 dB.
    static let highestLevel: Int32 = 1_200
    /// The highest level one edge adds to a cell, 100.0 dB.
    static let highestEdgeLevel: Int32 = 1_000

    /// `energy[x]` is 10^(x / 100) × 10^6 for a level of `x` tenths of a
    /// decibel, 0 to ``highestLevel``. Each is the one before × 1.023293
    /// (10^0.01), rounded down, multiplied in two parts so that it never
    /// overflows; the last is some 10^18.
    static let energy: [Int64] = {
        var table: [Int64] = []
        table.reserveCapacity(Int(highestLevel) + 1)
        var value: Int64 = 1_000_000
        for _ in 0...highestLevel {
            table.append(value)
            value = value / 1_000_000 * 1_023_293 + value % 1_000_000 * 1_023_293 / 1_000_000
        }
        return table
    }()

    /// The level whose energy is `value`, rounded down: 0 for anything
    /// below the table, ``highestLevel`` for anything above.
    static func decibels(ofEnergy value: Int64) -> Int32 {
        // The first level of more energy than `value`.
        var low = 0, high = energy.count
        while low < high {
            let middle = (low + high) / 2
            if energy[middle] <= value { low = middle + 1 } else { high = middle }
        }
        return Int32(max(0, low - 1))
    }

    /// 10·log10(numerator / denominator) in tenths, rounded toward 0, so
    /// that half as much is as far below as twice as much is above. Both
    /// must be positive; beyond ±120 dB it stays there.
    static func tenLog(_ numerator: Int64, over denominator: Int64) -> Int32 {
        precondition(numerator > 0 && denominator > 0, "a level needs two positive amounts")
        guard numerator >= denominator else { return -tenLog(denominator, over: numerator) }
        let (high, low) = numerator.magnitude.multipliedFullWidth(by: 1_000_000)
        guard high < denominator.magnitude else { return highestLevel }
        return decibels(ofEnergy: Int64(clamping: denominator.magnitude.dividingFullWidth((high, low)).quotient))
    }

    /// Two energies together, at most `Int64.max`.
    static func sum(_ a: Int64, _ b: Int64) -> Int64 {
        let (sum, overflow) = a.addingReportingOverflow(b)
        return overflow ? .max : sum
    }

    // MARK: - The trains

    /// The trains of one kind that pass a place in a day.
    public struct Source: Hashable, Sendable {
        public let traction: TrainTraction
        /// Whether they carry freight (``ServiceLine/isFreight``).
        public let isFreight: Bool
        /// Whether they are planned faster than ``fastSpeed`` where the
        /// track lets them.
        public let isFast: Bool
        /// Thousandths of trains a day by day (06:00 to 22:00) and by night.
        public let dayTrains: Int64
        public let nightTrains: Int64

        public init(traction: TrainTraction, isFreight: Bool = false, isFast: Bool = false, dayTrains: Int64, nightTrains: Int64) {
            self.traction = traction
            self.isFreight = isFreight
            self.isFast = isFast
            self.dayTrains = dayTrains
            self.nightTrains = nightTrains
        }

        /// How loud they are at ``referenceDistance`` on the ground, in
        /// tenths of a decibel, or `nil` without a train; `slowed` where
        /// the track keeps them to ``fastSpeed`` or less. A few trains of a
        /// quiet kind may be below 0.
        public func level(slowed: Bool = false) -> Int32? {
            let trains = dayTrains + RailNoise.nightWeight * nightTrains
            guard trains > 0 else { return nil }
            return traction.l25 + (isFreight ? RailNoise.freightTerm : 0) + (isFast && !slowed ? RailNoise.fastTerm : 0)
                + RailNoise.tenLog(trains, over: RailNoise.referenceTrains)
        }
    }

    /// The trains a day ``TrainTraction/l25`` is for, in thousandths.
    static let referenceTrains: Int64 = 100_000
    /// How many trains by day one by night counts as.
    static let nightWeight: Int64 = 3
    /// The day's minutes, 06:00 to 22:00; the rest is night.
    static let dayMinutes = 360..<1_320
    static let freightTerm: Int32 = 30
    static let fastTerm: Int32 = 30
    /// Trains planned faster than this, in km/h, are louder.
    static let fastSpeed: Int64 = 250

    /// How loud `sources` are together at ``referenceDistance``, or `nil`
    /// without a train.
    static func level(of sources: [Source], slowed: Bool) -> Int32? {
        let levels = sources.compactMap { $0.level(slowed: slowed) }
        guard !levels.isEmpty else { return nil }
        return decibels(ofEnergy: levels.reduce(0) { sum($0, energy[Int(min(max(0, $1), highestEdgeLevel))]) })
    }

    /// The trains that pass over an edge in a day, a source for each kind.
    public struct EdgeTraffic: Hashable, Sendable {
        public let edge: TrackEdgeID
        /// By traction, then passengers before freight, then slower first.
        public let sources: [Source]
    }

    // MARK: - The way to the listener

    /// Where levels are measured from: 25 m from the middle of the track.
    static let referenceDistance: Int64 = 1_600
    /// A cell is never nearer than 12.5 m, however its middle lies.
    static let nearestDistance: Int64 = 800
    /// How far noise is worked out: 512 m.
    public static let reach: Int64 = 32_768
    /// How far a viaduct or bridge is louder than the ground: 100 m.
    static let deckReach: Int64 = 6_400

    /// What carries the track adds, in tenths of a decibel, `distance`
    /// away; `nil` for a tunnel, which is not heard but at its portals,
    /// where the last 16 m count as 16 m on the ground, 3 dB louder.
    static func structureTerm(_ kind: TrackSectionKind, isPortal: Bool, distance: Int64) -> Int32? {
        switch kind {
        case .surface, .embankment: 0
        case .cutting: -50
        case .viaduct, .bridge: distance <= deckReach ? 30 : 0
        case .tunnel: isPortal ? 30 : nil
        }
    }

    /// The tenths of a decibel lost over `distance` from
    /// ``referenceDistance``: negative, so louder, nearer than that.
    static func distanceLoss(_ distance: Int64, overSoftGround soft: Bool) -> Int32 {
        (soft ? 15 : 10) * tenLog(max(nearestDistance, distance), over: referenceDistance) / 10
    }

    /// How loud track whose trains are `emission` at ``referenceDistance``
    /// is `distance` away: 0 where it is not heard.
    static func receivedLevel(
        emission: Int32, kind: TrackSectionKind = .surface, isPortal: Bool = false, distance: Int64,
        overSoftGround soft: Bool = false, barrier: NoiseBarrierRank = .none, highRise: Bool = false
    ) -> Int32 {
        guard distance <= reach, let structure = structureTerm(kind, isPortal: isPortal, distance: distance) else { return 0 }
        let level = emission + structure - barrier.insertionLoss(highRise: highRise) - distanceLoss(distance, overSoftGround: soft)
        return min(max(0, level), highestEdgeLevel)
    }

    // MARK: - The grid

    /// A side of an edge, looking from its `from` node to its `to` node.
    public enum Side: Hashable, Sendable {
        case left, right
    }

    /// Where a noise barrier may stand: beside one of an edge's pricing
    /// lengths (``ConstructionCosts/trackPricingLength``, counted from 0 at
    /// its `from` node).
    public struct BarrierSite: Hashable, Sendable {
        public let edge: TrackEdgeID
        public let length: Int
        public let side: Side
    }

    /// How loud the trains are on one cell.
    public struct Cell: Hashable, Sendable {
        public let position: CellPosition
        /// In tenths of a game decibel, at least 1.
        public let decibels: Int32

        public var band: NoiseBand { NoiseBand(decibels: decibels) }
    }

    /// How loud the trains are on every cell that hears them.
    public struct Grid: Hashable, Sendable {
        /// By row and then column.
        public let cells: [Cell]

        /// The level on the cell at `row`, `column`, in tenths of a game
        /// decibel; 0 where no train is heard.
        public func decibels(row: Int, column: Int) -> Int32 {
            let position = CellPosition(row: row, column: column)
            var low = 0, high = cells.count
            while low < high {
                let middle = (low + high) / 2
                if cells[middle].position < position { low = middle + 1 } else { high = middle }
            }
            return low < cells.count && cells[low].position == position ? cells[low].decibels : 0
        }
    }

    /// How many of the trains near a station burn fuel.
    public struct DieselShare: Hashable, Sendable {
        public let station: StationID
        /// In thousandths, 0 to 1,000; 0 without a train.
        public let permille: Int64
    }
}

// MARK: - The trains on each edge

extension GameWorld {
    /// The trains the lines send over each edge on an average day, by
    /// ascending edge (decision 1805); edges with none are left out. Read
    /// only.
    ///
    /// - A line at a headway sends out a train every headway of each
    ///   ``ServiceLevel`` its window is open at, as far apart as the trains
    ///   it has need; each passes the edges of the line's journey out and
    ///   back (``lineJourney(_:pattern:)``), or round a ring.
    /// - A line with runs sends each run it sends out, on its days of the
    ///   week, over the legs between its calls, by day or by night as each
    ///   leg leaves.
    /// - A line whose trains are of several kinds shares its trains a day
    ///   among them by their number. A line without trains sends none, and
    ///   neither do empty runs or trains on no line.
    ///
    /// Costs a search for every leg of every line, so ask when a line or
    /// the track has changed, not every frame.
    public func railTraffic() -> [RailNoise.EdgeTraffic] {
        var tally = RailTrafficTally()
        var paths = PathMemo()
        let trainIndex = Dictionary(trains.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        for line in lines {
            func fleet(_ ids: [TrainID]) -> [RailTrafficTally.Kind: Int64] {
                ids.reduce(into: [:]) { kinds, id in
                    guard let index = trainIndex[id] else { return }
                    let train = trains[index]
                    let speed = min(line.performance.topSpeed, train.performance.topSpeed)
                    kinds[.init(traction: train.traction, isFreight: line.isFreight, isFast: speed > RailNoise.fastSpeed), default: 0] += 1
                }
            }
            if line.hasRuns {
                tallyRuns(of: line, fleet: fleet(line.trains), into: &tally, paths: &paths)
            } else {
                tallyHeadways(of: line, fleet: fleet, into: &tally)
            }
        }
        return network.edges.compactMap { edge in
            tally.sources(on: edge.id).map { RailNoise.EdgeTraffic(edge: edge.id, sources: $0) }
        }
    }

    /// Adds the trains `line` sends out at its headways to `tally`.
    private func tallyHeadways(of line: ServiceLine, fleet: ([TrainID]) -> [RailTrafficTally.Kind: Int64], into tally: inout RailTrafficTally) {
        guard !line.assignedTrains.isEmpty else { return }
        // The minutes of the day the line is open at each level.
        var open: [ServiceLevel: (day: Int64, night: Int64)] = [:]
        for minute in 0..<Int(GameTime.minutesPerDay) where line.window.contains(minuteOfDay: minute) {
            let level = serviceDay.level(atMinuteOfDay: minute)
            if RailNoise.dayMinutes.contains(minute) {
                open[level, default: (0, 0)].day += 1
            } else {
                open[level, default: (0, 0)].night += 1
            }
        }
        let journeys = (0..<line.serviceCount).map { journey(of: line, service: $0) }
        let capacities = capacityProfiles(of: line, journeys: journeys)
        let plans = ServiceLevel.allCases.map { level in
            line.services(at: level, roundTrips: journeys.map { $0?.roundTripMinutes }, capacities: capacities).plans
        }
        for stream in line.dispatchStreams {
            let ids = line.trains(of: stream)
            let driven = stream.direction == .outer ? journey(of: line, service: stream.service, direction: .outer) : journeys[stream.service]
            guard !ids.isEmpty, let driven else { continue }
            var day: Int64 = 0, night: Int64 = 0
            for (level, plan) in zip(ServiceLevel.allCases, plans) {
                guard let minutes = open[level], let plan = plan[stream.service] else { continue }
                // A plan's trains are both ways' on a ring.
                let running = min(ids.count, line.isRing ? plan.trains / 2 : plan.trains)
                guard running > 0 else { continue }
                let headway = max(plan.headway, ServiceLine.dividedRoundingUp(driven.roundTripMinutes, by: Int64(running)))
                day += minutes.day * 1_000 / headway
                night += minutes.night * 1_000 / headway
            }
            let legs = edgesPassed(from: driven.start, along: driven.legs.map(\.path), isLap: driven.isRing) { leg in
                !driven.isRing && leg == driven.legs.count / 2 || driven.intermediateTurnbacks.contains(leg)
            }
            tally.add(day: day, night: night, of: fleet(ids), over: legs.joined())
        }
    }

    /// Adds the runs `line` sends out to `tally`.
    private func tallyRuns(of line: ServiceLine, fleet: [RailTrafficTally.Kind: Int64], into tally: inout RailTrafficTally, paths: inout PathMemo) {
        guard !fleet.isEmpty else { return }
        struct Way: Hashable {
            let calls: [Int]
            let lane: RunLane?
        }
        // The trains a week over each leg of each way, counted before they
        // are made a day's and shared, so that is rounded once.
        var weeks: [Way: [(day: Int64, night: Int64)]] = [:]
        var ways: [Way] = []
        for run in line.runs where line.sends(run) {
            let way = Way(calls: line.calls(of: run), lane: run.lane)
            if weeks[way] == nil { ways.append(way) }
            var legs = weeks[way] ?? Array(repeating: (0, 0), count: max(0, way.calls.count - 1))
            for (leg, time) in zip(legs.indices, run.times) {
                let minute = Int(time.departure / GameTime.secondsPerMinute % GameTime.minutesPerDay)
                if RailNoise.dayMinutes.contains(minute) {
                    legs[leg].day += Int64(run.days.nonzeroBitCount)
                } else {
                    legs[leg].night += Int64(run.days.nonzeroBitCount)
                }
            }
            weeks[way] = legs
        }
        for way in ways {
            for (leg, edges) in zip(weeks[way] ?? [], edgesPassed(by: line, calling: way.calls, lane: way.lane, paths: &paths)) {
                tally.add(day: leg.day * 1_000 / 7, night: leg.night * 1_000 / 7, of: fleet, over: edges)
            }
        }
    }

    /// The edges a train of no length passes on each leg of `line` calling
    /// at `calls` one way in `lane`: from the berth of the first call with
    /// the shortest way, the first among equals, turning round between its
    /// calls only where the track makes it, as a run is driven. None when no
    /// berth has a way.
    private func edgesPassed(by line: ServiceLine, calling calls: [Int], lane: RunLane?, paths: inout PathMemo) -> [[TrackEdgeID]] {
        let routes = line.routes(ofService: 0)
        var best: (distance: Int64, legs: [[TrackEdgeID]])?
        for berth in berths(of: line.stops[calls[0]], length: 0) {
            let start = TrainPosition.onEdge(berth.traversal, offset: berth.offset)
            var placement = TrainPlacement(position: start, trailEdges: [], length: 0)
            var driven: [TrainPath] = []
            var turnbacks: Set<Int> = []
            for (from, to) in zip(calls, calls.dropFirst()) {
                var path = linePath(line, from: from, to: to, start: placement.position, length: 0, routes: routes, lane: lane, memo: &paths)
                if path == nil, isTrafficControlEnabled, !driven.isEmpty {
                    placement = turnedRound(placement)
                    path = linePath(line, from: from, to: to, start: placement.position, length: 0, routes: routes, lane: lane, memo: &paths)
                    turnbacks.insert(driven.count)
                }
                guard let path else { break }
                driven.append(path)
                placement = self.placement(placement, after: path)
            }
            guard driven.count == calls.count - 1 else { continue }
            let distance = driven.reduce(0) { $0 + $1.distance }
            if best.map({ distance < $0.distance }) ?? true {
                best = (distance, edgesPassed(from: start, along: driven, isLap: false) { turnbacks.contains($0) })
            }
        }
        return best?.legs ?? []
    }

    /// The edges a train passes on each of `paths`, driven one after the
    /// other from `start`, turning round before those `turnsBefore` names.
    /// A path lists the edges it enters, not the one it sets off on: that
    /// one counts where the pass over it begins, at the start (but on a lap,
    /// which comes back to it) and where the train turns round.
    private func edgesPassed(from start: TrainPosition, along paths: [TrainPath], isLap: Bool, turnsBefore: (Int) -> Bool) -> [[TrackEdgeID]] {
        guard case .onEdge(let first, let offset) = start else { return [] }
        let leavesFirst = !isLap && offset < network.edge(first.edge)?.length ?? 0
        var current = first.edge
        return paths.enumerated().map { index, path in
            var edges = path.traversals.map(\.edge)
            if path.distance > 0, index == 0 && leavesFirst || turnsBefore(index) {
                edges.insert(current, at: 0)
            }
            current = path.traversals.last?.edge ?? current
            return edges
        }
    }
}

/// The trains counted on each edge, by kind.
private struct RailTrafficTally {
    struct Kind: Hashable {
        let traction: TrainTraction
        let isFreight: Bool
        let isFast: Bool

        /// The order of ``RailNoise/EdgeTraffic/sources``.
        var rank: Int { traction.rawValue * 4 + (isFreight ? 2 : 0) + (isFast ? 1 : 0) }
    }

    private var trains: [TrackEdgeID: [Kind: (day: Int64, night: Int64)]] = [:]

    /// Counts `day` and `night` thousandths of trains, shared among `fleet`
    /// by its numbers, on each of `edges` each time it is listed.
    mutating func add(day: Int64, night: Int64, of fleet: [Kind: Int64], over edges: some Sequence<TrackEdgeID>) {
        let total = fleet.values.reduce(0, +)
        guard total > 0, day + night > 0 else { return }
        let shares = fleet.mapValues { (day: day * $0 / total, night: night * $0 / total) }
        for edge in edges {
            for (kind, share) in shares {
                trains[edge, default: [:]][kind, default: (0, 0)].day += share.day
                trains[edge, default: [:]][kind, default: (0, 0)].night += share.night
            }
        }
    }

    /// The sources on `edge`, in order, or `nil` for none.
    func sources(on edge: TrackEdgeID) -> [RailNoise.Source]? {
        trains[edge].map { kinds in
            kinds.sorted { $0.key.rank < $1.key.rank }.map { kind, count in
                RailNoise.Source(traction: kind.traction, isFreight: kind.isFreight, isFast: kind.isFast, dayTrains: count.day, nightTrains: count.night)
            }
        }
    }
}

// MARK: - Queries

extension GameWorld {
    /// How loud the lines' trains are on each cell of the world within
    /// ``RailNoise/reach`` of their track, by row and then column (decision
    /// 1805). Read only: it changes nothing and is never saved.
    ///
    /// Each edge is heard from the pricing length nearest to the cell's
    /// middle, so a cell whose nearest length is inside a tunnel does not
    /// hear that edge. The ground is soft where there is a farm, a park or
    /// nothing, and hard on every other cell and over water. A cell with a
    /// D4 city building is a high-rise.
    ///
    /// `barrierProvider` says which noise barrier stands beside a length of
    /// track, on the side the cell lies: none unless given.
    ///
    /// Costs ``railTraffic()`` and a look at the cells round every 16 m of
    /// track with trains, so ask when the track or a line has changed, not
    /// every frame.
    public func railNoiseGrid(barrierProvider: (RailNoise.BarrierSite) -> NoiseBarrierRank = { _ in .none }) -> RailNoise.Grid {
        // Only looked up and added to; the cells are sorted before they
        // leave.
        var energies: [CellPosition: Int64] = [:]
        let covered = coveredByCompanyBuildings()
        for traffic in railTraffic() {
            guard let edge = network.edge(traffic.edge), let geometry = trackGeometry(of: traffic.edge),
                  let full = RailNoise.level(of: traffic.sources, slowed: false), let slowed = RailNoise.level(of: traffic.sources, slowed: true)
            else { continue }
            let lengths = noiseLengths(of: edge)
            for heard in nearestLengths(of: geometry) {
                let length = lengths[heard.length]
                guard length.kind != .tunnel || length.isPortal else { continue }
                let row = heard.cell.row, column = heard.cell.column
                let level = RailNoise.receivedLevel(
                    emission: length.isSlow ? slowed : full, kind: length.kind, isPortal: length.isPortal, distance: heard.distance,
                    overSoftGround: isSoftGround(row: row, column: column, covered: covered),
                    barrier: barrierProvider(RailNoise.BarrierSite(edge: edge.id, length: heard.length, side: heard.side)),
                    highRise: buildings.building(row: row, column: column)?.density == .d4
                )
                guard level > 0 else { continue }
                energies[heard.cell] = RailNoise.sum(energies[heard.cell] ?? 0, RailNoise.energy[Int(level)])
            }
        }
        return RailNoise.Grid(cells: energies.sorted { $0.key < $1.key }.map { cell, energy in
            RailNoise.Cell(position: cell, decibels: RailNoise.decibels(ofEnergy: energy))
        })
    }

    /// How many of the trains in station `id`'s catchment
    /// (``Land/catchmentRadius``) burn fuel, in thousandths (decision 1805);
    /// 0 without a train there, `nil` for a station that does not exist.
    ///
    /// Each train counts by how far it runs inside the catchment, a pricing
    /// length by its middle, so the share does not depend on how the track
    /// is cut into edges. Night and day count alike.
    public func townDieselSharePermille(of id: StationID) -> Int64? {
        station(id: id).flatMap { dieselShares(at: [$0]).first?.permille }
    }

    /// ``townDieselSharePermille(of:)`` of every station but the depots, by
    /// ascending station, the trains counted once for all of them.
    public func townDieselSharesPermille() -> [RailNoise.DieselShare] {
        dieselShares(at: stations.filter { !$0.isDepot }.sorted { $0.id < $1.id })
    }

    private func dieselShares(at stations: [Station]) -> [RailNoise.DieselShare] {
        guard !stations.isEmpty else { return [] }
        var all = Array(repeating: Int64(0), count: stations.count), burning = all
        let reach = Land.catchmentRadius
        for traffic in railTraffic() {
            guard let geometry = trackGeometry(of: traffic.edge) else { continue }
            let trains = traffic.sources.reduce(0) { $0 + $1.dayTrains + $1.nightTrains }
            let diesel = traffic.sources.reduce(0) { $1.traction.isDieselOrSteam ? $0 + $1.dayTrains + $1.nightTrains : $0 }
            let priced = ConstructionCosts.trackPricingLength
            for start in stride(from: 0, to: geometry.length, by: Int(priced)) {
                let end = min(geometry.length, start + priced)
                let middle = geometry.location(at: (start + end) / 2).position.plan
                for (index, station) in stations.enumerated() {
                    let dx = middle.x - station.location.x, dy = middle.y - station.location.y
                    guard abs(dx) < reach, abs(dy) < reach, dx * dx + dy * dy < reach * reach else { continue }
                    all[index] += trains * (end - start)
                    burning[index] += diesel * (end - start)
                }
            }
        }
        return stations.indices.map { index in
            RailNoise.DieselShare(station: stations[index].id, permille: all[index] > 0 ? burning[index] * 1_000 / all[index] : 0)
        }
    }

    // MARK: - The track and the ground

    /// What one pricing length of an edge is to a listener.
    private struct NoiseLength {
        let kind: TrackSectionKind
        /// Whether it is the last of a tunnel before daylight.
        let isPortal: Bool
        /// Whether the track keeps trains to ``RailNoise/fastSpeed`` there.
        let isSlow: Bool
    }

    private func noiseLengths(of edge: TrackEdge) -> [NoiseLength] {
        let priced = ConstructionCosts.trackPricingLength
        let count = Int(max(1, (edge.length + priced - 1) / priced))
        let kinds = edge.sectionSpans.flatMap { span in
            Array(repeating: span.kind, count: Int((span.end - span.start + priced - 1) / priced))
        }
        func kind(_ index: Int) -> TrackSectionKind { kinds[min(index, kinds.count - 1)] }
        let limits = curveSpeedLimits ? edge.speedLimits.filter { $0.speed <= RailNoise.fastSpeed } : []
        return (0..<count).map { index in
            let isTunnel = kind(index) == .tunnel
            let opensBefore = index == 0 ? network.isTunnelPortal(edge.from) : kind(index - 1) != .tunnel
            let opensAfter = index == count - 1 ? network.isTunnelPortal(edge.to) : kind(index + 1) != .tunnel
            let middle = (Int64(index) * priced + min(edge.length, Int64(index + 1) * priced)) / 2
            return NoiseLength(
                kind: kind(index), isPortal: isTunnel && (opensBefore || opensAfter),
                isSlow: limits.contains { $0.start <= middle && middle < $0.end }
            )
        }
    }

    /// The pricing length of `geometry` nearest to each cell of the world
    /// within ``RailNoise/reach``, how far it is from the cell's middle and
    /// on which side of the track the cell lies; by row and then column.
    private func nearestLengths(of geometry: TrackGeometry) -> [(cell: CellPosition, length: Int, distance: Int64, side: RailNoise.Side)] {
        let priced = ConstructionCosts.trackPricingLength, reach = RailNoise.reach
        let count = Int(max(1, (geometry.length + priced - 1) / priced))
        let ends = (0...count).map { geometry.location(at: min(geometry.length, Int64($0) * priced)).position.plan }
        let lastRow = Land.rows(in: bounds) - 1, lastColumn = Land.columns(in: bounds) - 1
        var nearest: [CellPosition: (length: Int, distance: Int64, side: RailNoise.Side)] = [:]
        for index in 0..<count {
            let a = ends[index], b = ends[index + 1]
            let along = b.vector(from: a)
            let squaredLength = along.dot(along)
            let firstRow = max(0, Land.cellIndex(min(a.y, b.y) - reach)), finalRow = min(lastRow, Land.cellIndex(max(a.y, b.y) + reach))
            let firstColumn = max(0, Land.cellIndex(min(a.x, b.x) - reach)), finalColumn = min(lastColumn, Land.cellIndex(max(a.x, b.x) + reach))
            guard firstRow <= finalRow, firstColumn <= finalColumn else { continue }
            for row in firstRow...finalRow {
                for column in firstColumn...finalColumn {
                    let middle = PlanPoint(x: Int64(column) * Land.cellLength + Land.cellLength / 2, y: Int64(row) * Land.cellLength + Land.cellLength / 2)
                    let fromA = middle.vector(from: a), fromB = middle.vector(from: b)
                    let reached = along.dot(fromA)
                    // Behind this length's start the one before is as near,
                    // and past its end, on the next one's way, that is
                    // nearer: most cells are asked of one length only.
                    if index > 0, reached < 0 { continue }
                    if index + 1 < count, reached > squaredLength, ends[index + 2].vector(from: b).dot(fromB) > 0 { continue }
                    let cross = along.cross(fromA)
                    let squared = reached <= 0 ? fromA.dot(fromA) : reached >= squaredLength ? fromB.dot(fromB) : cross * cross / squaredLength
                    guard squared <= reach * reach else { continue }
                    let distance = FixedPoint.squareRoot(squared)
                    let cell = CellPosition(row: row, column: column)
                    if let known = nearest[cell], known.distance <= distance { continue }
                    // The world's y grows southward, so a positive cross
                    // product is to the right.
                    nearest[cell] = (index, distance, cross < 0 ? .left : .right)
                }
            }
        }
        return nearest.sorted { $0.key < $1.key }.map { ($0.key, $0.value.length, $0.value.distance, $0.value.side) }
    }

    /// The cells a building of the company stands on part of, but for its
    /// parks and farms.
    private func coveredByCompanyBuildings() -> Set<CellPosition> {
        var cells: Set<CellPosition> = []
        for building in placedBuildings where building.kind.use != .park && building.kind.use != .agricultural {
            for row in Land.cellIndex(building.minY)...Land.cellIndex(building.maxY - 1) {
                for column in Land.cellIndex(building.minX)...Land.cellIndex(building.maxX - 1) {
                    cells.insert(CellPosition(row: row, column: column))
                }
            }
        }
        return cells
    }

    private func isSoftGround(row: Int, column: Int, covered: Set<CellPosition>) -> Bool {
        guard !covered.contains(CellPosition(row: row, column: column)), !terrain.isWater(row: row, column: column) else { return false }
        guard let use = land.cell(row: row, column: column)?.use else { return true }
        return use == .park || use == .agricultural
    }
}
