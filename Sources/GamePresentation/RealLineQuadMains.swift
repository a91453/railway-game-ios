import Foundation
import GameCore
import Map3DTrackLayout

// QUAD-TRACK-PHASE2B-A1-A3-CORE (decision 1336): the four main tracks of
// a four-track line (decisions 1304, 1307) laid along a real way over the
// ground: each track a way of its own from one end to the other, moved
// out to each station's cross-section and back, all four at one height
// over the highest ground under any of them, climbing no steeper than the
// line's grade on any edge of any of the four.
//
// Decision 1307 lays a made-up four-track line on flat ground
// (``QuadTrackLaying``). This is the part a real way needs before a real
// line is declared: the heights (``TrackRise``) over the ground and the
// water of all four tracks, level along each station; TRACK-GRADE-CAP
// (decision 1045) with the four tracks' steep edges solved together, the
// gentlest share where they overlap; the real line's short bridges under
// all four (decision 950); platforms of each station's own length; and
// what is refused rather than laid tighter: a ramp too short for its
// move, two tracks nearer than GameCore's spacing, an edge left steeper
// than the grade.
//
// Nothing here is reached by a line sold: it lays only under
// ``QuadMainTracks/enabled`` (a test's flag). Decision 2549 lays the real
// line that declares four tracks another way (``QuadExpressPair``).
//
// Neither reference lays four tracks: native.

/// How a four-track line's tracks stand across its way all along it: at
/// each station its cross-section, along the platforms and a margin
/// either side (its hold); between stations the line's spacing; and from
/// one to the other over a ramp, eased (3t² − 2t³).
struct QuadOffsetProfile: Sendable {
    typealias Track = QuadTrackLaying.Track

    /// The tracks, right to left as they stand between stations.
    let tracks: [Track]
    /// Each station's hold, by distance along the way.
    let holds: [ClosedRange<Double>]
    /// Where each station's ramp in starts and its ramp out ends: its
    /// hold's own end where the station's tracks stand at the line's
    /// spacing, or at an end of the line.
    let rampStart: [Double]
    let rampEnd: [Double]
    private let plain: [Double]
    private let stations: [[Double]]

    /// The tightest the two reverse curves of a ramp may turn: a
    /// crossover's radius (``QuadGeometry/crossoverRadius``).
    static let tightestRamp = QuadGeometry.crossoverRadius

    /// The shortest ramp that moves a track `offset` across no tighter
    /// than ``tightestRamp``: its curve bends at most 6 · offset ÷ length².
    static func shortestRamp(offset: Double) -> Double { (6 * abs(offset) * tightestRamp).squareRoot() }

    /// The profile of `spec` with its stations at the distances `at` along
    /// a way `length` long and platforms `platformLengths` long (one for
    /// each station). `nil` where a station's hold does not lie within
    /// the way or clear of the next, or `station` (by its index) has no
    /// room for a ramp of its move toward the next or the one before.
    init?(_ spec: QuadTrackSpec, at: [Double], platformLengths: [Int64], length: Double, crowded station: inout Int?) {
        let n = spec.stations.count
        guard n >= 2, at.count == n, platformLengths.count == n else { return nil }
        let sections = spec.stations.map { $0.section(express: spec.express) }
        let flat = spec.plain
        let tracks = flat.tracks.map { Track(lane: $0.lane, up: $0.up) }
        func offsets(_ section: QuadCrossSection) -> [Double]? {
            let found = tracks.compactMap { section.track(lane: $0.lane, up: $0.up)?.offset }
            return found.count == tracks.count ? found : nil
        }
        guard tracks.count == 4, let plain = offsets(flat) else { return nil }
        var stations: [[Double]] = []
        for section in sections {
            guard let found = offsets(section) else { return nil }
            stations.append(found)
        }
        let holds = (0..<n).map { i -> ClosedRange<Double> in
            let half = Double(platformLengths[i]) / 2 + RealWorldDemo.platformMargin
            return (at[i] - half)...(at[i] + half)
        }
        guard holds[0].lowerBound > 0 else {
            station = 0
            return nil
        }
        guard holds[n - 1].upperBound < length else {
            station = n - 1
            return nil
        }
        let shifts = stations.map { own in zip(own, plain).map { abs($0 - $1) }.max() ?? 0 }
        var rampStart = holds.map(\.lowerBound), rampEnd = holds.map(\.upperBound)
        for i in 0..<(n - 1) {
            let upper = holds[i].upperBound, lower = holds[i + 1].lowerBound, gap = lower - upper
            guard gap >= RealWorldDemo.shortestEdge else {
                station = i
                return nil
            }
            // Each as long as its move asks, no more than half the
            // stretch; where what is left between them is too short for
            // an edge of its own, the ramp out runs on to meet the ramp
            // in (or, where only one of the two stations moves its
            // tracks, its ramp takes the whole stretch).
            var out = shifts[i] > 0 ? QuadGeometry.reach(offset: shifts[i], within: gap) : 0
            var back = shifts[i + 1] > 0 ? QuadGeometry.reach(offset: shifts[i + 1], within: gap) : 0
            let meets = gap - out - back < RealWorldDemo.shortestEdge
            if meets {
                if out > 0, back > 0 { out = gap - back } else if out > 0 { out = gap } else if back > 0 { back = gap }
            }
            if out > 0, out < Self.shortestRamp(offset: shifts[i]) {
                station = i
                return nil
            }
            if back > 0, back < Self.shortestRamp(offset: shifts[i + 1]) {
                station = i + 1
                return nil
            }
            // The same number where two meet: one node, not two a hair
            // apart.
            rampStart[i + 1] = back == 0 ? lower : meets && out == 0 ? upper : lower - back
            rampEnd[i] = out == 0 ? upper : meets ? rampStart[i + 1] : upper + out
        }
        self.tracks = tracks
        self.holds = holds
        self.rampStart = rampStart
        self.rampEnd = rampEnd
        self.plain = plain
        self.stations = stations
    }

    /// How far `track` stands off the way `distance` along it (positive
    /// on the right going up the way).
    func offset(of track: Track, at distance: Double) -> Double {
        guard let k = tracks.firstIndex(of: track) else { return 0 }
        func step(_ t: Double) -> Double {
            let t = min(1, max(0, t))
            return t * t * (3 - 2 * t)
        }
        let n = holds.count
        if distance <= holds[0].upperBound { return stations[0][k] }
        if distance >= holds[n - 1].lowerBound { return stations[n - 1][k] }
        for i in 0..<n where holds[i].contains(distance) { return stations[i][k] }
        guard let i = (0..<(n - 1)).first(where: { holds[$0].upperBound < distance && distance < holds[$0 + 1].lowerBound }) else { return plain[k] }
        let flat = plain[k]
        if distance < rampEnd[i] {
            return flat + (stations[i][k] - flat) * (1 - step((distance - holds[i].upperBound) / (rampEnd[i] - holds[i].upperBound)))
        }
        if distance > rampStart[i + 1] {
            return flat + (stations[i + 1][k] - flat) * step((distance - rampStart[i + 1]) / (holds[i + 1].lowerBound - rampStart[i + 1]))
        }
        return flat
    }

    /// Each station's yard along the way: its hold and its ramps, where
    /// its tracks stand off the line's spacing.
    var yards: [ClosedRange<Double>] { holds.indices.map { rampStart[$0]...rampEnd[$0] } }

    /// Each ramp, in order along the way.
    var ramps: [ClosedRange<Double>] {
        holds.indices.flatMap { i -> [ClosedRange<Double>] in
            (rampStart[i] < holds[i].lowerBound ? [rampStart[i]...holds[i].lowerBound] : [])
                + (rampEnd[i] > holds[i].upperBound ? [holds[i].upperBound...rampEnd[i]] : [])
        }
    }

    /// How far the tracks stand to either side of the way `distance`
    /// along it.
    func extent(at distance: Double) -> ClosedRange<Double> {
        let offsets = tracks.map { offset(of: $0, at: distance) }
        return min(0, offsets.min() ?? 0)...max(0, offsets.max() ?? 0)
    }
}

/// A four-track line's four main tracks laid along its way over the
/// ground (decision 1336).
struct QuadMainTracks {
    typealias Track = QuadTrackLaying.Track

    /// Whether four main tracks are laid at all: a test's flag
    /// (`QuadMainTracks.$enabled.withValue(true)`), off in the game until a
    /// line's purchase is wired to it.
    @TaskLocal static var enabled = false

    /// An edge left steeper than the line's grade.
    struct Steep: Hashable, Sendable {
        let track: Track
        /// Its stretch of the way.
        let range: ClosedRange<Double>
    }

    /// Why a line's four tracks are not laid.
    enum Problem: Error, Hashable, Sendable {
        /// ``QuadMainTracks/enabled`` is off.
        case disabled
        /// The stretch does not fit the line (``QuadTrackSpec/issues(stops:)``),
        /// is not by direction, or does not name these stations.
        case spec([String])
        /// A station (by its name) whose platforms, ramps or neighbours
        /// leave no room along the way.
        case noRoom(String)
        /// No heights along the way keep to the grade.
        case noRise
        /// Edges still steeper than the grade after every relay.
        case steep([Steep])
        /// Two tracks nearer than GameCore lets tracks that do not join
        /// stand (``RailwayNetwork/trackSpacing``): which, where along the
        /// way, and how far apart.
        case close(Track, Track, at: Double, apart: Double)
    }

    let profile: QuadOffsetProfile
    /// The way's own plan: the nodes every track's stand beside.
    let reference: RealWorldDemo.TrackPlan
    /// Each track's plan, in the profile's order (right to left).
    let plans: [RealWorldDemo.TrackPlan]
    /// The grade no edge is steeper than.
    let grade: Double
    /// How many times the track was laid again, gentler (TRACK-GRADE-CAP).
    let relays: Int
    /// The real line's short bridges, by distance along the way.
    let shortBridges: [ClosedRange<Double>]
    /// Each station's platforms: which tracks have one, and how long.
    let platformTracks: [[Track]]
    let platformLengths: [Int64]
    /// Where each station stands along the way.
    let at: [Double]

    var tracks: [Track] { profile.tracks }

    func plan(of track: Track) -> RealWorldDemo.TrackPlan? {
        tracks.firstIndex(of: track).map { plans[$0] }
    }

    /// How far along its own track `track` is where the way is `distance`
    /// along: the lengths of its edges up to there, the edge `distance`
    /// lies on by the share of it passed. Never shorter further on.
    func along(_ track: Track, at distance: Double) -> Double? {
        guard let plan = plan(of: track), plan.distances.count >= 2 else { return nil }
        let own = plan.ownDistances
        guard own.count == plan.distances.count else { return nil }
        let index = max(0, min(plan.distances.count - 2, plan.distances.lastIndex { $0 <= distance } ?? 0))
        let a = plan.distances[index], b = plan.distances[index + 1]
        let share = b > a ? min(1, max(0, (distance - a) / (b - a))) : 0
        return own[index] + (own[index + 1] - own[index]) * share
    }

    /// The four tracks as a purchase's pieces, in the profile's order,
    /// each with its lane and way (``RealLineAcquisition/Piece/lane``);
    /// with `world`, its edges over the real line's short bridges laid as
    /// bridges where its ground lets them be (decision 950).
    func pieces(in world: GameWorld? = nil) -> [RealLineAcquisition.Piece] {
        zip(tracks, plans).map { track, plan in
            let nodes = plan.nodes.indices.map { WorldCoordinate(x: plan.nodes[$0].point.x, y: plan.nodes[$0].point.y, z: plan.heights[$0]) }
            let ground = plan.curves.indices.flatMap { index -> [PlanPoint] in
                let surveyed = TrackGeometry(from: nodes[index], to: nodes[index + 1], curve: plan.curves[index]).map(NetworkBuilding.groundCover(of:)) ?? []
                return [nodes[index].plan, nodes[index + 1].plan] + surveyed
            }
            var piece = RealLineAcquisition.Piece(
                nodes: nodes, start: nil, end: nil, curves: plan.curves, distances: plan.distances, structure: plan.structure, together: false, ground: ground
            )
            piece.lane = track.lane
            piece.up = track.up
            if let world {
                piece.structures = RealLineAcquisition.shortBridgeStructures(
                    nodes: nodes, curves: plan.curves, distances: plan.distances, bridges: shortBridges, structure: plan.structure, in: world
                )
            }
            return piece
        }
    }

    /// Each station's platforms, by ``pieces(in:)``'s pieces: one on each
    /// of its tracks that has one, about the station's middle.
    var platforms: [RealLineAcquisition.Platform] {
        at.indices.flatMap { stop in
            platformTracks[stop].compactMap { track in
                tracks.firstIndex(of: track).map { piece in
                    RealLineAcquisition.Platform(
                        stop: stop, at: RealLineAcquisition.PieceAt(piece: piece, distance: at[stop] - Double(platformLengths[stop]) / 2), length: platformLengths[stop]
                    )
                }
            }
        }
    }
}

extension RealLineLaying {
    /// Decision 1336: the four main tracks of the stretch `spec`, its
    /// stations `stops` at the distances `at` along `path`, each with
    /// platforms as long as `platformLengths` says, over `ground` and
    /// `water`, the real line's structures `carried`, no edge of any of
    /// the four steeper than `grade`.
    ///
    /// The way's own plan has a node at each end of every station's hold
    /// and ramp, of every short bridge, of every long structure where one
    /// may stand, and at each of `forced` (a turnout's or a crossover's,
    /// for whoever lays them), and none within `avoiding`; each track's
    /// nodes stand beside them (``quadPlans(beside:tracks:offset:)``), so
    /// a ramp is one edge and the four tracks' nodes are abreast.
    ///
    /// The heights are one line's for all four (a station's tracks on one
    /// level, the tracks between abreast on one bed): over the highest
    /// ground under any of the four and over water under any, level along
    /// each station's hold within ``RealWorldDemo/stationReach`` of the
    /// ground at its middle, and along `levels`. Where an edge of any of
    /// the four is steeper than `grade` along its own length (the track
    /// inside a bend is shorter than the way), the heights are laid
    /// again, gentler along that stretch by the least share any of the
    /// four asks, up to ``RealLineAcquisition/gradeRelays`` times; an edge
    /// still steeper then refuses the line
    /// (``QuadMainTracks/Problem/steep(_:)``), as does one track within
    /// ``RailwayNetwork/trackSpacing`` of another, a ramp too short for
    /// its move, and a platform's edge shorter than its platform.
    static func quadMainTracks(
        _ spec: QuadTrackSpec, stops: [String], at: [Double], along path: WorldPath, platformLengths: [Int64],
        ground: (WorldVector) -> Double = { _ in 0 }, water: (WorldVector) -> Bool = { _ in false }, carried: [TrackRise.Carried] = [],
        grade: Double = RealWorldDemo.rulingGrade, levels: [TrackRise.Level] = [], forced: [Double] = [], avoiding: [ClosedRange<Double>] = [],
        structure: TrackStructure = .automatic
    ) -> Result<QuadMainTracks, QuadMainTracks.Problem> {
        guard QuadMainTracks.enabled else { return .failure(.disabled) }
        var issues = spec.issues(stops: stops)
        if spec.arrangement != .directional { issues.append("four tracks by line are two lines, each laid as its own") }
        if stops != spec.stations.map(\.name) { issues.append("the stations are not the stretch's, from \(spec.from) to \(spec.to)") }
        if at.count != stops.count || platformLengths.count != stops.count || !zip(at, at.dropFirst()).allSatisfy({ $0 < $1 }) {
            issues.append("the stations are not in order along the way")
        }
        guard issues.isEmpty else { return .failure(.spec(issues)) }
        var crowded: Int?
        guard let profile = QuadOffsetProfile(spec, at: at, platformLengths: platformLengths, length: path.length, crowded: &crowded) else {
            return .failure(.noRoom(stops[crowded ?? 0]))
        }
        let tracks = profile.tracks
        let sections = spec.stations.map { $0.section(express: spec.express) }
        let platformTracks = sections.map { section in
            tracks.filter { track in section.track(lane: track.lane, up: track.up)?.platform == true }
        }

        // The ground and the water under all four: at the way's own
        // point, and abreast of it where each track stands.
        let near = WorldPath.Near(path, reach: 32 * RealLineAcquisition.metre)
        func abreast(_ point: WorldVector) -> [WorldVector] {
            let along = near.nearest(point)?.along ?? path.nearest(point).along
            let normal = path.tangent(at: along).normal
            return [point] + tracks.map { point + normal * profile.offset(of: $0, at: along) }
        }
        func groundUnder(_ point: WorldVector) -> Double { abreast(point).map(ground).max() ?? ground(point) }
        func waterUnder(_ point: WorldVector) -> Bool { abreast(point).contains(where: water) }
        let stationLevels = profile.holds.indices.map { stop -> TrackRise.Level in
            let height = groundUnder(path.point(at: at[stop]))
            return TrackRise.Level(profile.holds[stop], from: height - RealWorldDemo.stationReach, to: height + RealWorldDemo.stationReach)
        }
        func rise(_ gentler: [(range: ClosedRange<Double>, share: Double)]) -> TrackRise? {
            TrackRise(
                path: path, ground: groundUnder, water: waterUnder, levels: stationLevels + levels, grade: grade, carried: carried, sunk: true, taut: true,
                gentler: gentler
            )
        }

        // A node at each end of every hold and ramp, none within them.
        let keepOut = profile.holds + profile.ramps
        let ends = [0, path.length] + keepOut.flatMap { [$0.lowerBound, $0.upperBound] } + forced
        let zones = (keepOut + avoiding).map { ($0.lowerBound - RealWorldDemo.platformMargin)...($0.upperBound + RealWorldDemo.platformMargin) }
        func laid(_ rise: TrackRise) -> (reference: RealWorldDemo.TrackPlan, plans: [RealWorldDemo.TrackPlan], bridges: [ClosedRange<Double>]) {
            let bridges = RealLineAcquisition.shortBridges(carried, length: path.length, forced: ends, keepOut: keepOut + avoiding, rise: rise)
            var nodes = ends + bridges.flatMap { [$0.lowerBound, $0.upperBound] }
            // And where a long structure of the real line starts and
            // ends (a tunnel's mouth, a viaduct's end), where a node may
            // stand clear of the others.
            for end in carried.filter(\.isLong).flatMap({ [$0.range.lowerBound, $0.range.upperBound] }).sorted() {
                guard end > 0, end < path.length, rise.allowsNode(at: end), !zones.contains(where: { $0.contains(end) }),
                      !nodes.contains(where: { abs($0 - end) < RealWorldDemo.shortestEdge }) else { continue }
                nodes.append(end)
            }
            var reference = RealWorldDemo.TrackPlan(path, forced: nodes, avoiding: keepOut + avoiding, rise: rise, structure: structure)
            reference.shortBridges = bridges
            let beside = tracks.filter { track in reference.distances.contains { profile.offset(of: track, at: $0) != 0 } }
            let moved = quadPlans(beside: reference, tracks: beside) { profile.offset(of: $0, at: $1) }
            let plans = tracks.map { track -> RealWorldDemo.TrackPlan in
                guard let index = beside.firstIndex(of: track) else { return reference }
                var plan = moved[index]
                plan.shortBridges = bridges
                return plan
            }
            return (reference, plans, bridges)
        }
        func steep(_ plans: [RealWorldDemo.TrackPlan]) -> [(track: QuadMainTracks.Track, stretch: (range: ClosedRange<Double>, share: Double))] {
            zip(tracks, plans).flatMap { track, plan in RealLineAcquisition.steeperThan(grade, plan).map { (track, $0) } }
        }

        // TRACK-GRADE-CAP, the four tracks together: every steep edge of
        // any of them makes its stretch gentler for all, the least share
        // where they overlap (``TrackRise`` takes the least).
        guard var heights = rise([]) else { return .failure(.noRise) }
        var gentler: [(range: ClosedRange<Double>, share: Double)] = []
        var current = laid(heights)
        var relays = 0
        for _ in 0..<RealLineAcquisition.gradeRelays {
            let over = steep(current.plans).map(\.stretch)
            guard !over.isEmpty, let again = rise(gentler + over) else { break }
            gentler += over
            heights = again
            current = laid(heights)
            relays += 1
        }
        // Each edge as GameCore will measure it, its nodes' heights whole
        // units and its length its own.
        let left = steep(current.plans)
        guard left.isEmpty else { return .failure(.steep(left.map { QuadMainTracks.Steep(track: $0.track, range: $0.stretch.range) })) }

        // No two of the four nearer than tracks that never join may be.
        if let close = closest(current.plans), close.apart < Double(RailwayNetwork.trackSpacing) {
            return .failure(.close(tracks[close.first], tracks[close.second], at: close.at, apart: close.apart))
        }
        // Each platform on one edge of its track, long enough for it.
        for stop in stops.indices {
            for track in platformTracks[stop] {
                guard let plan = tracks.firstIndex(of: track).map({ current.plans[$0] }),
                      let a = plan.distances.firstIndex(where: { abs($0 - profile.holds[stop].lowerBound) < 1 }), a + 1 < plan.distances.count,
                      abs(plan.distances[a + 1] - profile.holds[stop].upperBound) < 1, plan.lengths.indices.contains(a),
                      plan.lengths[a] >= platformLengths[stop], plan.heights[a] == plan.heights[a + 1]
                else { return .failure(.noRoom(stops[stop])) }
            }
        }
        return .success(QuadMainTracks(
            profile: profile, reference: current.reference, plans: current.plans, grade: grade, relays: relays, shortBridges: current.bridges,
            platformTracks: platformTracks, platformLengths: platformLengths, at: at
        ))
    }

    /// The two of `plans` (tracks whose nodes stand abreast, edge for
    /// edge) that come nearest each other, where along the way, and how
    /// near, in plan: each edge sampled every 8 m against the other
    /// track's edge beside it and the edges either side of that.
    static func closest(_ plans: [RealWorldDemo.TrackPlan]) -> (first: Int, second: Int, at: Double, apart: Double)? {
        let step = Int64(8 * RealLineAcquisition.metre)
        let sampled: [[[WorldVector]]] = plans.map { plan in
            plan.curves.indices.map { index -> [WorldVector] in
                let a = plan.nodes[index].point, b = plan.nodes[index + 1].point
                guard let geometry = TrackGeometry(
                    from: WorldCoordinate(x: a.x, y: a.y), to: WorldCoordinate(x: b.x, y: b.y), curve: plan.curves[index]
                ) else { return [WorldVector(a), WorldVector(b)] }
                let count = max(1, Int((geometry.length + step - 1) / step))
                return (0...count).map { WorldVector(geometry.location(at: geometry.length * Int64($0) / Int64(count)).position.plan) }
            }
        }
        var best: (first: Int, second: Int, at: Double, apart: Double)?
        for first in plans.indices {
            for second in plans.indices where second > first {
                guard sampled[first].count == sampled[second].count else { continue }
                for edge in sampled[first].indices {
                    let beside = (max(0, edge - 1)...min(sampled[second].count - 1, edge + 1)).flatMap { sampled[second][$0] }
                    for (number, point) in sampled[first][edge].enumerated() {
                        var apart = Double.infinity
                        for (p, q) in zip(beside, beside.dropFirst()) { apart = min(apart, point.distance(toSegment: p, q)) }
                        guard apart < best?.apart ?? .infinity else { continue }
                        let a = plans[first].distances[edge], b = plans[first].distances[edge + 1]
                        best = (first, second, a + (b - a) * Double(number) / Double(max(1, sampled[first][edge].count - 1)), apart)
                    }
                }
            }
        }
        return best
    }

    /// Decision 1336: how far along its way either side of its middle a
    /// four-track station's tracks stand off the line's spacing: half its
    /// platforms, their margin, and the longest ramp its cross-section's
    /// widest move asks (``QuadGeometry/reach(offset:)``). So the search
    /// for the company's track beside a station (``sharedEnds(of:points:through:alongReach:shared:extent:yard:sunk:raised:storey:)``)
    /// covers its whole throat. `nil` for a station of no four-track
    /// stretch, as every station sold is.
    static func quadStationYard(of line: String, name: String, platformLength: Int64) -> Double? {
        guard let spec = QuadTrackSpec.declared(of: line), let station = spec.stations.first(where: { $0.name == name }) else { return nil }
        let section = station.section(express: spec.express), plain = spec.plain
        let shift = section.tracks.compactMap { track in plain.track(lane: track.lane, up: track.up).map { abs(track.offset - $0.offset) } }.max() ?? 0
        return Double(platformLength) / 2 + RealWorldDemo.platformMargin + (shift > 0 ? QuadGeometry.reach(offset: shift) : 0)
    }
}
