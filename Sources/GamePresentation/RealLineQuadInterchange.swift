import Foundation
import GameCore

// QUAD-TRACK-PHASE2B-B6-INTERCHANGE-CLEARANCE (decision 1373): where a
// four-track line (decisions 1307, 1336) meets other lines: the stations
// it shares, the lines it crosses over or under, and the shared track it
// may not quietly run onto.
//
// Three checks, each answering with ``QuadClearanceDiagnostic``s (an
// empty list is a pass):
//
// - ``QuadInterchangeChecker/validateSharedCorridorExclusion(line:stations:context:corridors:drawn:stretches:hosting:reach:)``:
//   a four-track line that would run on, or carry, another line's track
//   (``SharedCorridorSpec``) is refused unless the host's lane, the way
//   and the merge point are named. None is in the second stage.
// - ``QuadInterchangeChecker/check(_:context:)``: every pair of the four
//   tracks (six) and each of them against every other line's track,
//   found through a grid of the segments' boxes and measured at the
//   segments' nearest points: one level side by side at least the
//   track spacing apart (4 m, ``RailwayNetwork/trackSpacing``); over or
//   under each other the crossing clearance rail to rail (8 m,
//   ``TrackStructure/clearance``) across the whole width the upper
//   structure and the lower train overlap, a shallow crossing's long
//   skewed strip included, with no node shared and no exit between
//   levels; and under the upper deck's girder (the bed's 0.35 m and its
//   depth, ``Map3DViaduct``) room for the lower train, and on a wired
//   line for its contact wire hung under the girder
//   (``Map3DScene/Builder/bridgeContactDrop``) no lower than
//   ``Map3DScene/Builder/lowestContact``. A third-rail line (the
//   Midosuji Line) is not given wires it does not have.
// - Osaka, Shin-Osaka and Kyoto (``QuadInterchangeChecker/osaka(_:context:)``,
//   ``QuadInterchangeChecker/shinOsaka(_:context:)``,
//   ``QuadInterchangeChecker/kyoto(_:context:)``): the station
//   boundaries decisions 1273, 1300 and 1301 set, kept with four tracks.
//
// Rules and measurement only: nothing here lays track, changes a world
// or is asked by a purchase yet (no real line declares four tracks,
// ``QuadTrackSpec/declared``). Other lines' tracks come in as fixed
// pieces.
//
// Neither reference checks a four-track line's clearances: native.

// MARK: - Inputs

/// How a track is powered: what a structure over it leaves room for.
enum QuadInterchangeTraction: String, Hashable, Sendable {
    /// Overhead wires (JR West's lines, the Shinkansen).
    case overhead
    /// A third rail beside the track (the Midosuji Line): no wires.
    case thirdRail
    /// Nothing the structure has to clear.
    case none
}

/// What carries a track where it is checked.
enum QuadInterchangeStructure: Hashable, Sendable {
    case ground
    case viaduct(Map3DViaduct)
    case tunnel

    /// From the rail top down to the underside of what carries it,
    /// metres: the bed (``Map3DScene/Builder/bedDrop``) and the girder of
    /// its viaduct; on the ground or in a tunnel an ordinary railway
    /// girder's, as a bridge over the line below would have.
    var depthUnderRail: Double {
        let bed = Double(Map3DScene.Builder.bedDrop)
        switch self {
        case .viaduct(let kind): return bed + Double(kind.look().girderDepth)
        case .ground, .tunnel: return bed + Double(Map3DViaduct.railwayLook.girderDepth)
        }
    }

    /// Half the width of what carries one track, metres: its viaduct's
    /// deck, or the ballast bed's foot.
    var halfWidth: Double {
        switch self {
        case .viaduct(let kind): return Double(kind.look().deckWidth) / 2
        case .ground, .tunnel: return Double(Map3DScene.Builder.bedBottom) / 2
        }
    }

    var name: String {
        switch self {
        case .ground: return "ground"
        case .tunnel: return "tunnel"
        case .viaduct(.railway): return "viaduct:railway"
        case .viaduct(.highSpeed): return "viaduct:highSpeed"
        case .viaduct(.metro): return "viaduct:metro"
        }
    }
}

/// The space a train takes over its rails, metres: half its width and
/// its height with the pantograph down. The game's own sizes (decision
/// 1373), not a gauge of any railway.
struct QuadInterchangeEnvelope: Hashable, Sendable {
    let halfWidth: Double
    let height: Double

    /// A narrow-gauge train: the 1.9 m half width the station landmarks
    /// keep clear.
    static let conventional = QuadInterchangeEnvelope(halfWidth: 1.9, height: 4.1)
    static let shinkansen = QuadInterchangeEnvelope(halfWidth: 1.7, height: 4.0)
    static let metro = QuadInterchangeEnvelope(halfWidth: 1.45, height: 3.75)
}

/// A node of a track: a turnout's or a crossover's end.
struct QuadInterchangeNode: Hashable, Sendable {
    /// The same id on two tracks is one node they share.
    let id: String
    let at: WorldVector
    /// The tracks (``QuadInterchangeTrack/key``) a train may turn onto
    /// here.
    let exits: [String]

    init(id: String, at: WorldVector, exits: [String] = []) {
        self.id = id
        self.at = at
        self.exits = exits
    }
}

/// One track as the checks see it: its centre line in the plan (world
/// units) and its rail tops at each point (metres over one datum).
struct QuadInterchangeTrack: Hashable, Sendable {
    /// The line (``RealBranchLine/id``) and the track's name on it.
    let line: String
    let track: String
    let points: [WorldVector]
    let railTops: [Double]
    /// How far along the track each point is, metres.
    let chainage: [Double]
    let structure: QuadInterchangeStructure
    let traction: QuadInterchangeTraction
    let envelope: QuadInterchangeEnvelope
    let nodes: [QuadInterchangeNode]

    init(
        line: String, track: String, points: [WorldVector], railTops: [Double], structure: QuadInterchangeStructure,
        traction: QuadInterchangeTraction = .overhead, envelope: QuadInterchangeEnvelope = .conventional, nodes: [QuadInterchangeNode] = []
    ) {
        let count = min(points.count, railTops.count)
        self.line = line
        self.track = track
        self.points = Array(points.prefix(count))
        self.railTops = Array(railTops.prefix(count))
        var chainage: [Double] = count > 0 ? [0] : []
        for index in 1..<max(1, count) {
            chainage.append(chainage[index - 1] + (points[index] - points[index - 1]).length / QuadInterchangeChecker.metre)
        }
        self.chainage = chainage
        self.structure = structure
        self.traction = traction
        self.envelope = envelope
        self.nodes = nodes
    }

    var key: String { "\(line)/\(track)" }
    var length: Double { chainage.last ?? 0 }
    var segmentCount: Int { max(0, points.count - 1) }

    /// The rail top `t` of the way along segment `segment`.
    func railTop(segment: Int, t: Double) -> Double {
        railTops[segment] + (railTops[segment + 1] - railTops[segment]) * t
    }

    /// The point and rail top `distance` metres along it.
    func place(at distance: Double) -> (point: WorldVector, railTop: Double) {
        let distance = min(max(distance, 0), length)
        for segment in 0..<segmentCount where chainage[segment + 1] >= distance {
            let span = chainage[segment + 1] - chainage[segment]
            let t = span > 0 ? (distance - chainage[segment]) / span : 0
            return (points[segment] + (points[segment + 1] - points[segment]) * t, railTop(segment: segment, t: t))
        }
        return (points.last ?? WorldVector(x: 0, y: 0), railTops.last ?? 0)
    }

    /// Its point nearest `point`: how far off it is (metres) and its
    /// rail top there.
    func nearest(_ point: WorldVector) -> (away: Double, railTop: Double)? {
        var best: (away: Double, railTop: Double)?
        for segment in 0..<segmentCount {
            let a = points[segment], along = points[segment + 1] - a
            let squared = along.dot(along)
            let t = squared > 0 ? max(0, min(1, (point - a).dot(along) / squared)) : 0
            let away = (a + along * t - point).length / QuadInterchangeChecker.metre
            if away < (best?.away ?? .infinity) { best = (away, railTop(segment: segment, t: t)) }
        }
        return best
    }
}

/// A platform face as laid at a station.
struct QuadInterchangePlatform: Hashable, Sendable {
    let line: String
    /// The track it serves (``QuadInterchangeTrack/track``) and its
    /// owner's line.
    let track: String
    let station: StationID
    /// Its public number, where it has one.
    let number: Int?
    /// Its middle line from end to end (world units), its width and the
    /// rail top beside it (metres).
    let from: WorldVector
    let to: WorldVector
    let width: Double
    let railTop: Double
}

/// A station where a four-track line meets others: which game station
/// each line's stop is, their tracks and their platforms.
struct QuadInterchangeStation: Sendable {
    struct Stop: Hashable, Sendable {
        let line: String
        /// Its real name.
        let name: String
        let station: StationID
    }

    let stops: [Stop]
    let tracks: [QuadInterchangeTrack]
    let platforms: [QuadInterchangePlatform]
    /// The ground its storeys stand over (the highest under its lines'
    /// stations), metres.
    let ground: Double
    /// Each line's pull-out and turn-back tracks there, by track name.
    let sidings: [String: [String]]

    init(stops: [Stop], tracks: [QuadInterchangeTrack], platforms: [QuadInterchangePlatform], ground: Double = 0, sidings: [String: [String]] = [:]) {
        self.stops = stops
        self.tracks = tracks
        self.platforms = platforms
        self.ground = ground
        self.sidings = sidings
    }
}

/// How a four-track line would come onto another's track: the host's
/// lane, the way its trains run and where they merge. A future stage's
/// declaration; the second stage has none.
struct QuadInterchangeHosting: Hashable, Sendable {
    let line: String
    let host: String
    let hostLane: RunLane?
    /// Whether the line's trains run up the host's way.
    let up: Bool?
    /// The station past which they come onto it.
    let merge: String?

    /// What it leaves unsaid.
    var missing: [String] {
        var missing: [String] = []
        if hostLane == nil { missing.append("hostLane") }
        if up == nil { missing.append("direction") }
        if (merge ?? "").isEmpty { missing.append("merge") }
        return missing
    }
}

/// Which layout and which purchase a check is of.
struct QuadInterchangeContext: Hashable, Sendable {
    /// The four-track line; `nil` checks every pair given.
    let line: String?
    let version: String
    let purchaseOrder: [String]

    init(line: String?, version: String, purchaseOrder: [String] = []) {
        self.line = line
        self.version = version
        self.purchaseOrder = purchaseOrder
    }
}

// MARK: - Diagnostics

/// A clearance or a boundary a four-track line does not keep (decision
/// 1373): what, where and by how much.
struct QuadClearanceDiagnostic: Hashable, Sendable {
    enum Issue: Hashable, Sendable {
        /// Two tracks on one level nearer than the track spacing.
        case tooClose
        /// Two tracks cross in the plan on one level with no junction.
        case flatCrossing
        /// Over or under each other, rail to rail less than the crossing
        /// clearance somewhere in their overlap.
        case railClearance
        /// Two tracks on different levels share a node.
        case sharedNodeAcrossLevels
        /// A node of one has an exit onto the other on another level.
        case exitAcrossLevels
        /// The contact wire hung under the upper girder would be lower
        /// than a pantograph works at.
        case contactWire
        /// The lower train does not fit under the upper girder.
        case envelope
        /// The line runs on, or carries, a shared corridor without the
        /// host's lane, way and merge point named.
        case sharedCorridor(missing: [String])
        /// Lines that stand side by side at a station are not on one
        /// level.
        case levelMismatch
        /// A line's platforms are outside its storey's band.
        case storeyOutOfBand
        /// A line's own platforms are not level.
        case unevenPlatforms
        /// Two lines' platforms take the same place or number.
        case overlappingPlatform
        /// A crossover or a shared node joins two lines at a station
        /// where each keeps its own track.
        case crossLineCrossover
        /// Stations that are separate real stations are one.
        case mergedStations
        /// Lines that share a station stop at different ones.
        case splitStation
        /// The line uses another line's platform, siding or track.
        case borrowedTrack

        /// A name to sort and print by.
        var tag: String {
            switch self {
            case .tooClose: "tooClose"
            case .flatCrossing: "flatCrossing"
            case .railClearance: "railClearance"
            case .sharedNodeAcrossLevels: "sharedNodeAcrossLevels"
            case .exitAcrossLevels: "exitAcrossLevels"
            case .contactWire: "contactWire"
            case .envelope: "envelope"
            case .sharedCorridor: "sharedCorridor"
            case .levelMismatch: "levelMismatch"
            case .storeyOutOfBand: "storeyOutOfBand"
            case .unevenPlatforms: "unevenPlatforms"
            case .overlappingPlatform: "overlappingPlatform"
            case .crossLineCrossover: "crossLineCrossover"
            case .mergedStations: "mergedStations"
            case .splitStation: "splitStation"
            case .borrowedTrack: "borrowedTrack"
            }
        }
    }

    let issue: Issue
    /// The layout version and the purchase order checked.
    let version: String
    let purchaseOrder: [String]
    /// The lines, tracks (``QuadInterchangeTrack/key``) and their
    /// segments (edges) concerned, each in the same order.
    let lines: [String]
    let tracks: [String]
    let segments: [Int]
    /// How far along each track, metres.
    let chainage: [Double]
    /// The stations concerned, by name.
    let stations: [String]
    /// Where it is in the plan.
    let point: WorldVector?
    /// What carries the upper (or first) track there.
    let structure: String
    /// What was measured and what is required, metres.
    let measured: Double
    let required: Double
    /// The underside of the upper girder over the lower rails, metres,
    /// where a structure was measured.
    let soffit: Double?
    /// What it runs into.
    let obstacle: String

    /// How much room is left: negative where it is refused.
    var margin: Double { measured - required }

    init(
        _ issue: Issue, context: QuadInterchangeContext, lines: [String], tracks: [String] = [], segments: [Int] = [], chainage: [Double] = [],
        stations: [String] = [], point: WorldVector? = nil, structure: String = "", measured: Double = 0, required: Double = 0,
        soffit: Double? = nil, obstacle: String = ""
    ) {
        self.issue = issue
        self.version = context.version
        self.purchaseOrder = context.purchaseOrder
        self.lines = lines
        self.tracks = tracks
        self.segments = segments
        self.chainage = chainage
        self.stations = stations
        self.point = point
        self.structure = structure
        self.measured = measured
        self.required = required
        self.soffit = soffit
        self.obstacle = obstacle
    }

    /// The same, but for the version and purchase order: what two orders
    /// of one purchase compare by.
    var placeKey: String {
        "\(issue.tag)|\(lines.joined(separator: ","))|\(tracks.joined(separator: ","))|\(stations.joined(separator: ","))"
    }
}

/// What ``QuadInterchangeChecker/check(_:context:)`` found.
struct QuadInterchangeReport: Hashable, Sendable {
    let diagnostics: [QuadClearanceDiagnostic]
    /// Every pair of tracks it measured, by key.
    let examined: [[String]]

    var passes: Bool { diagnostics.isEmpty }
}

// MARK: - The checker

/// The clearances of a four-track line against itself and other lines,
/// and its interchange stations' boundaries (decision 1373).
struct QuadInterchangeChecker: Sendable {
    static let metre = RealLineAcquisition.metre

    /// The least distance between two tracks on one level that do not
    /// meet: 4 m.
    var spacing = Double(RailwayNetwork.trackSpacing) / QuadInterchangeChecker.metre
    /// The least height, rail to rail, between two tracks that cross: 8 m.
    var railClearance = Double(TrackStructure.clearance) / QuadInterchangeChecker.metre
    /// Two rail tops this near count as one level.
    var sameLevel = 0.5
    /// How far under a girder the contact wire hangs, and the lowest it
    /// may (``Map3DScene/Builder/lowestContact``).
    var contactDrop = Double(Map3DScene.Builder.bridgeContactDrop)
    var lowestContact = Double(Map3DScene.Builder.lowestContact)
    /// What is kept between a train's top and a girder over it.
    var margin = Double(Map3DScene.Builder.bridgeClear)
    /// The grid cell the segments are indexed by, metres.
    var cell = 64.0
    /// How far apart along a track two findings of one kind on one pair
    /// are still one, metres.
    var cluster = 50.0

    static let standard = QuadInterchangeChecker()

    // MARK: Shared corridors

    /// The shared corridors line `line` (its stations `stations`) runs on
    /// or carries, refused where its hosting (`hosting`) does not name
    /// the host's lane, the way and the merge point. A corridor overlaps
    /// where it names the line as its own or its host, or, with the
    /// line's drawn way `drawn` and the corridor's stretch in
    /// `stretches`, where the two come within `reach`.
    static func validateSharedCorridorExclusion(
        line: String, stations: [String], context: QuadInterchangeContext,
        corridors: [SharedCorridorSpec] = SharedCorridorSpec.declared, drawn: DrawnLine? = nil,
        stretches: [SharedCorridorSpec: WorldPath] = [:], hosting: [QuadInterchangeHosting] = [],
        reach: Double = RealLineLaying.sharedEndReach
    ) -> [QuadClearanceDiagnostic] {
        var found: [QuadClearanceDiagnostic] = []
        let step = 10 * metre
        for corridor in corridors.sorted(by: { ($0.line, $0.host) < ($1.line, $1.host) }) {
            let named = corridor.line == line || corridor.host == line
            // Where the line's way runs within reach of the stretch.
            var spans: [ClosedRange<Double>] = []
            if let drawn, let stretch = stretches[corridor], drawn.path.length > 0, stretch.points.count > 1 {
                var start: Double?, last = 0.0, along = 0.0
                while along <= drawn.path.length {
                    if stretch.nearest(drawn.path.point(at: along)).away <= reach {
                        if start == nil { start = along }
                        last = along
                    } else if let begun = start {
                        spans.append(begun...last)
                        start = nil
                    }
                    along += step
                }
                if let begun = start { spans.append(begun...last) }
            }
            guard named || !spans.isEmpty else { continue }
            var shared = Set<String>()
            if named { shared.formUnion((corridor.calls + corridor.junctionStops).filter(stations.contains)) }
            if let drawn {
                for stop in drawn.stops {
                    let along = drawn.path.nearest(stop.point).along
                    if spans.contains(where: { $0.contains(along) }) { shared.insert(stop.name) }
                }
            }
            let other = corridor.line == line ? corridor.host : corridor.host == line ? corridor.line : corridor.host
            let declared = hosting.first { $0.line == line && $0.host == other }
            let missing = declared?.missing ?? ["hostLane", "direction", "merge"]
            guard !missing.isEmpty else { continue }
            let length = spans.map { ($0.upperBound - $0.lowerBound) / metre }.reduce(0, +)
            let span = spans.first.map { [$0.lowerBound / metre, $0.upperBound / metre] } ?? []
            found.append(QuadClearanceDiagnostic(
                .sharedCorridor(missing: missing), context: context, lines: [line, other], chainage: span,
                stations: stations.filter(shared.contains) + shared.subtracting(stations).sorted(),
                point: drawn.flatMap { drawn in spans.first.map { drawn.path.point(at: $0.lowerBound) } },
                measured: length, required: 0,
                obstacle: named ? "\(corridor.line) on \(corridor.host): declared" : "\(corridor.line) on \(corridor.host): within \(Int(reach / metre)) m"
            ))
        }
        return found
    }

    /// The same for a four-track stretch `spec`, its stations by name.
    static func validateSharedCorridorExclusion(
        _ spec: QuadTrackSpec, context: QuadInterchangeContext, corridors: [SharedCorridorSpec] = SharedCorridorSpec.declared,
        drawn: DrawnLine? = nil, stretches: [SharedCorridorSpec: WorldPath] = [:], hosting: [QuadInterchangeHosting] = []
    ) -> [QuadClearanceDiagnostic] {
        let widest = spec.stations.map { $0.section(express: spec.express).extent }.reduce(spec.plain.extent) { a, b in
            min(a.lowerBound, b.lowerBound)...max(a.upperBound, b.upperBound)
        }
        return validateSharedCorridorExclusion(
            line: spec.line, stations: spec.stations.map(\.name), context: context, corridors: corridors, drawn: drawn,
            stretches: stretches, hosting: hosting, reach: RealLineLaying.sharedEndReach(for: widest)
        )
    }

    // MARK: Clearances

    private struct Cell: Hashable {
        let x: Int
        let y: Int
    }

    private struct Candidate: Hashable, Comparable {
        let a: Int, segmentA: Int, b: Int, segmentB: Int

        static func < (l: Candidate, r: Candidate) -> Bool {
            (l.a, l.b, l.segmentA, l.segmentB) < (r.a, r.b, r.segmentA, r.segmentB)
        }
    }

    /// Every pair of `tracks` with at least one of the context's line (all
    /// pairs without one), measured: the pairs, and what they do not keep.
    func check(_ tracks: [QuadInterchangeTrack], context: QuadInterchangeContext) -> QuadInterchangeReport {
        let metre = Self.metre
        // Sorted, so the purchase order does not change the answer.
        let tracks = tracks.sorted { $0.key < $1.key }
        func counts(_ i: Int, _ j: Int) -> Bool {
            guard let line = context.line else { return true }
            return tracks[i].line == line || tracks[j].line == line
        }
        var examined: [[String]] = []
        for i in tracks.indices {
            for j in tracks.indices where j > i && counts(i, j) { examined.append([tracks[i].key, tracks[j].key]) }
        }
        // The segments by grid cell, each box grown by the widest any
        // two can reach each other.
        let widest = tracks.map { max($0.structure.halfWidth, $0.envelope.halfWidth) }.max() ?? 0
        let pad = (max(spacing, 2 * widest) + margin) * metre
        let size = cell * metre
        var grid: [Cell: [(track: Int, segment: Int)]] = [:]
        for (i, track) in tracks.enumerated() {
            for k in 0..<track.segmentCount {
                let p = track.points[k], q = track.points[k + 1]
                let x0 = Int(((min(p.x, q.x) - pad) / size).rounded(.down)), x1 = Int(((max(p.x, q.x) + pad) / size).rounded(.down))
                let y0 = Int(((min(p.y, q.y) - pad) / size).rounded(.down)), y1 = Int(((max(p.y, q.y) + pad) / size).rounded(.down))
                for x in x0...x1 {
                    for y in y0...y1 { grid[Cell(x: x, y: y), default: []].append((i, k)) }
                }
            }
        }
        var candidates = Set<Candidate>()
        for entries in grid.values {
            for (m, first) in entries.enumerated() {
                for second in entries.dropFirst(m + 1) where first.track != second.track {
                    let (a, b) = first.track < second.track ? (first, second) : (second, first)
                    guard counts(a.track, b.track) else { continue }
                    candidates.insert(Candidate(a: a.track, segmentA: a.segment, b: b.track, segmentB: b.segment))
                }
            }
        }
        var raw: [QuadClearanceDiagnostic] = []
        for candidate in candidates.sorted() {
            if let found = measure(tracks[candidate.a], candidate.segmentA, tracks[candidate.b], candidate.segmentB, context: context) {
                raw.append(found)
            }
        }
        return QuadInterchangeReport(diagnostics: merged(raw), examined: examined)
    }

    /// Of findings of one kind on one pair within ``cluster`` of each
    /// other along the first track, the worst.
    private func merged(_ raw: [QuadClearanceDiagnostic]) -> [QuadClearanceDiagnostic] {
        let sorted = raw.sorted { a, b in
            let ka = a.issue.tag + a.tracks.joined(separator: ","), kb = b.issue.tag + b.tracks.joined(separator: ",")
            return ka != kb ? ka < kb : (a.chainage.first ?? 0) < (b.chainage.first ?? 0)
        }
        var kept: [QuadClearanceDiagnostic] = []
        var lastAlong: Double = 0
        for finding in sorted {
            let along = finding.chainage.first ?? 0
            if let previous = kept.last, previous.issue == finding.issue, previous.tracks == finding.tracks, along - lastAlong <= cluster {
                if finding.margin < previous.margin { kept[kept.count - 1] = finding }
                lastAlong = along
                continue
            }
            kept.append(finding)
            lastAlong = along
        }
        return kept.sorted { ($0.tracks.joined(separator: ","), $0.chainage.first ?? 0, $0.issue.tag) < ($1.tracks.joined(separator: ","), $1.chainage.first ?? 0, $1.issue.tag) }
    }

    /// Segment `k` of `a` against segment `l` of `b` at their nearest.
    private func measure(
        _ a: QuadInterchangeTrack, _ k: Int, _ b: QuadInterchangeTrack, _ l: Int, context: QuadInterchangeContext
    ) -> QuadClearanceDiagnostic? {
        let metre = Self.metre
        let p = a.points[k], r = a.points[k + 1] - p
        let q = b.points[l], s = b.points[l + 1] - q
        guard r.length > 0, s.length > 0 else { return nil }
        // Their nearest points: where they cross, or else the nearest of
        // either's ends to the other.
        var u = 0.0, v = 0.0, apart = 0.0, crosses = false
        let denominator = r.x * s.y - r.y * s.x
        if denominator != 0 {
            let tu = ((q.x - p.x) * s.y - (q.y - p.y) * s.x) / denominator
            let tv = ((q.x - p.x) * r.y - (q.y - p.y) * r.x) / denominator
            if (0...1).contains(tu), (0...1).contains(tv) { (u, v, crosses) = (tu, tv, true) }
        }
        if !crosses {
            func project(_ point: WorldVector, _ origin: WorldVector, _ along: WorldVector) -> Double {
                max(0, min(1, (point - origin).dot(along) / along.dot(along)))
            }
            let options: [(Double, Double)] = [(0, project(p, q, s)), (1, project(p + r, q, s)), (project(q, p, r), 0), (project(q + s, p, r), 1)]
            let best = options.min { ((p + r * $0.0) - (q + s * $0.1)).length < ((p + r * $1.0) - (q + s * $1.1)).length }!
            (u, v) = best
            apart = ((p + r * u) - (q + s * v)).length / metre
        }
        let at = p + r * u
        let heightA = a.railTop(segment: k, t: u), heightB = b.railTop(segment: l, t: v)
        let rise = abs(heightA - heightB)
        let alongA = a.chainage[k] + u * (a.chainage[k + 1] - a.chainage[k])
        let alongB = b.chainage[l] + v * (b.chainage[l + 1] - b.chainage[l])
        let (upper, lower) = heightA >= heightB ? (a, b) : (b, a)
        func finding(_ issue: QuadClearanceDiagnostic.Issue, measured: Double, required: Double, soffit: Double? = nil, obstacle: String) -> QuadClearanceDiagnostic {
            QuadClearanceDiagnostic(
                issue, context: context, lines: [a.line, b.line], tracks: [a.key, b.key], segments: [k, l], chainage: [alongA, alongB],
                point: at, structure: upper.structure.name, measured: measured, required: required, soffit: soffit, obstacle: obstacle
            )
        }
        // Nodes near the place: shared, or one's exits onto the other.
        let near = max(spacing, upper.structure.halfWidth + lower.envelope.halfWidth) * metre
        let nodesA = a.nodes.filter { ($0.at - at).length <= near }, nodesB = b.nodes.filter { ($0.at - at).length <= near }
        let sharedNode = nodesA.contains { node in nodesB.contains { $0.id == node.id } }
        let exit = nodesA.contains { $0.exits.contains(b.key) } || nodesB.contains { $0.exits.contains(a.key) }
        if rise <= sameLevel {
            // One level: a junction they share is theirs; else the spacing.
            if sharedNode || exit { return nil }
            guard apart < spacing else { return nil }
            return finding(crosses ? .flatCrossing : .tooClose, measured: apart, required: spacing, obstacle: b.key)
        }
        if sharedNode { return finding(.sharedNodeAcrossLevels, measured: rise, required: 0, obstacle: b.key) }
        if exit { return finding(.exitAcrossLevels, measured: rise, required: 0, obstacle: b.key) }
        // On different levels: clear where the upper's structure and the
        // lower's train do not overlap in the plan and the spacing is kept.
        let overlap = upper.structure.halfWidth + lower.envelope.halfWidth
        guard apart < max(spacing, overlap) else { return nil }
        guard rise >= sameLevel, apart < overlap || rise < railClearance else { return nil }
        // The least rise over the whole strip they overlap in: a crossing
        // at angle θ overlaps over `overlap / sin θ` either way of it.
        let sine = abs(denominator) / (r.length * s.length)
        let window = min(overlap / max(sine, 0.05), 2_000)
        let upperAlong = upper.key == a.key ? alongA : alongB
        var least = rise
        var distance = max(0, upperAlong - window)
        while distance <= min(upper.length, upperAlong + window) {
            let place = upper.place(at: distance)
            if let below = lower.nearest(place.point), below.away <= overlap {
                least = min(least, place.railTop - below.railTop)
            }
            distance += 0.5
        }
        if least < railClearance {
            return finding(.railClearance, measured: least, required: railClearance, obstacle: lower.key)
        }
        // Under the upper girder: room for the lower train, and on a wired
        // line for its contact wire.
        let soffit = least - upper.structure.depthUnderRail
        if lower.traction == .overhead, soffit - contactDrop < lowestContact {
            return finding(.contactWire, measured: soffit - contactDrop, required: lowestContact, soffit: soffit, obstacle: "\(upper.key) girder over \(lower.key) wires")
        }
        if soffit < lower.envelope.height + margin {
            return finding(.envelope, measured: soffit, required: lower.envelope.height + margin, soffit: soffit, obstacle: "\(upper.key) girder over \(lower.key)")
        }
        return nil
    }

    // MARK: Interchange stations

    /// The Osaka Loop Line, and the two real stations beside Osaka that
    /// stay stations of their own.
    static let osakaLoop = "jrwest:O"
    static let midosuji = "osakametro:M"
    static let hankyu = "hankyu:HK"
    static let sanyo = "sanyoshinkansen:SYK"
    static let tokaido = "tokaidoshinkansen:TK"
    /// The Shinkansen's tracks at Shin-Osaka (decision 1301): 20–21 the
    /// Sanyo's turning back, 22–25 the Tokaido's and through.
    static let shinkansenPlatforms = 20...25

    /// The height bands of Shin-Osaka's storeys over its ground, metres
    /// (decision 1273): the four-track line on the ground (a cutting or
    /// a bank as any station's), the Midosuji Line's viaduct
    /// (``VerticalInterchangeRule/elevated``) and the Shinkansen's a
    /// crossing's clearance over it.
    var groundBand: ClosedRange<Double> { -10...sameLevel }
    var viaductStorey: Double { VerticalInterchangeRule.standard.elevated / Self.metre }
    var upperStorey: Double { viaductStorey + railClearance }

    /// The four-track line `context.line` (JR's Kyoto and Kobe Lines) at
    /// Osaka beside the Loop Line: one station, one level, side by side
    /// with no platform, crossover or track of theirs shared, whichever
    /// is bought first; Umeda and Osaka-umeda stations of their own.
    func osaka(_ station: QuadInterchangeStation, context: QuadInterchangeContext) -> [QuadClearanceDiagnostic] {
        let line = context.line ?? "jrwest:A", loop = Self.osakaLoop
        var found = stationIdentity(station, shared: [line, loop], name: "大阪", context: context)
        found += separateStations(station, names: ["大阪", "梅田", "大阪梅田"], context: context)
        // One level, as decision 1273 declares both.
        if let a = RealTrackLevel.declared(line: line, station: "大阪"), let o = RealTrackLevel.declared(line: loop, station: "大阪"), a != o {
            found.append(QuadClearanceDiagnostic(.levelMismatch, context: context, lines: [line, loop], stations: ["大阪"], obstacle: "declared \(a.level)/\(a.tier) and \(o.level)/\(o.tier)"))
        }
        let heights = station.tracks.filter { $0.line == line || $0.line == loop }.flatMap(\.railTops)
        if let low = heights.min(), let high = heights.max(), high - low > sameLevel {
            found.append(QuadClearanceDiagnostic(.levelMismatch, context: context, lines: [line, loop], stations: ["大阪"], measured: high - low, required: sameLevel, obstacle: "rail tops"))
        }
        found += crossLine(station, line: line, others: [loop], context: context)
        found += overlappingPlatforms(station, lines: [line, loop], context: context)
        found += Self.validateSharedCorridorExclusion(line: line, stations: ["大阪"], context: context, corridors: SharedCorridorSpec.declared.filter {
            Set([$0.line, $0.host]) == Set([line, loop])
        })
        found += check(station.tracks, context: context).diagnostics
        return found
    }

    /// The four-track line at Shin-Osaka: one station of three storeys
    /// (the line on the ground, the Midosuji Line's viaduct 10 m and the
    /// Shinkansen's 18 m over it), every crossing at least the clearance,
    /// and none of the Shinkansen's platforms or sidings used.
    func shinOsaka(_ station: QuadInterchangeStation, context: QuadInterchangeContext) -> [QuadClearanceDiagnostic] {
        let line = context.line ?? "jrwest:A"
        var found = stationIdentity(station, shared: [line, Self.midosuji, Self.sanyo, Self.tokaido], name: "新大阪", context: context)
        found += storey(station, line: line, band: groundBand, context: context, name: "新大阪")
        let viaduct = viaductStorey, upper = upperStorey
        found += storey(station, line: Self.midosuji, band: (viaduct - sameLevel)...(viaduct + sameLevel), context: context, name: "新大阪")
        for shinkansen in [Self.sanyo, Self.tokaido] {
            found += storey(station, line: shinkansen, band: (upper - sameLevel)...(upper + sameLevel), context: context, name: "新大阪")
        }
        // Not the Shinkansen's platforms, sidings or tracks.
        let theirs = Set(station.tracks.filter { $0.line == Self.sanyo || $0.line == Self.tokaido }.map(\.key))
            .union([Self.sanyo, Self.tokaido].flatMap { owner in (station.sidings[owner] ?? []).map { "\(owner)/\($0)" } })
        let own = Set(station.tracks.filter { $0.line == line }.map(\.track))
        for platform in station.platforms where platform.line == line {
            if let number = platform.number, Self.shinkansenPlatforms.contains(number) {
                found.append(QuadClearanceDiagnostic(.borrowedTrack, context: context, lines: [line], tracks: ["\(line)/\(platform.track)"], stations: ["新大阪"], measured: Double(number), obstacle: "Shinkansen platform \(number)"))
            } else if !own.contains(platform.track) {
                found.append(QuadClearanceDiagnostic(.borrowedTrack, context: context, lines: [line], tracks: ["\(line)/\(platform.track)"], stations: ["新大阪"], obstacle: "a platform on a track not its own"))
            }
        }
        for track in station.tracks where track.line == line {
            for node in track.nodes {
                for exit in node.exits.sorted() where theirs.contains(exit) {
                    found.append(QuadClearanceDiagnostic(.borrowedTrack, context: context, lines: [line], tracks: [track.key, exit], stations: ["新大阪"], point: node.at, obstacle: "exit onto \(exit)"))
                }
            }
        }
        found += check(station.tracks, context: QuadInterchangeContext(line: nil, version: context.version, purchaseOrder: context.purchaseOrder)).diagnostics
        return found
    }

    /// The four-track line at Kyoto beside the Tokaido Shinkansen's
    /// viaduct: one station, the line on the ground, the two measured by
    /// their tracks, not excused by their levels' names.
    func kyoto(_ station: QuadInterchangeStation, context: QuadInterchangeContext) -> [QuadClearanceDiagnostic] {
        let line = context.line ?? "jrwest:A"
        var found = stationIdentity(station, shared: [line, Self.tokaido], name: "京都", context: context)
        found += storey(station, line: line, band: groundBand, context: context, name: "京都")
        found += crossLine(station, line: line, others: [Self.tokaido], context: context)
        found += check(station.tracks, context: context).diagnostics
        return found
    }

    /// Lines `shared` stopping at `name` stop at one station.
    private func stationIdentity(_ station: QuadInterchangeStation, shared: [String], name: String, context: QuadInterchangeContext) -> [QuadClearanceDiagnostic] {
        let stops = station.stops.filter { shared.contains($0.line) && $0.name == name }.sorted { $0.line < $1.line }
        guard Set(stops.map(\.station)).count > 1 else { return [] }
        return [QuadClearanceDiagnostic(
            .splitStation, context: context, lines: stops.map(\.line), stations: [name],
            obstacle: stops.map { "\($0.line)=\($0.station.rawValue)" }.joined(separator: ",")
        )]
    }

    /// Real stations `names` stay stations of their own.
    private func separateStations(_ station: QuadInterchangeStation, names: [String], context: QuadInterchangeContext) -> [QuadClearanceDiagnostic] {
        var found: [QuadClearanceDiagnostic] = []
        let byName = Dictionary(grouping: station.stops.filter { names.contains($0.name) }, by: \.name)
        let ordered = names.filter { byName[$0] != nil }
        for (index, first) in ordered.enumerated() {
            for second in ordered.dropFirst(index + 1) {
                let a = Set(byName[first]?.map(\.station) ?? []), b = Set(byName[second]?.map(\.station) ?? [])
                guard !a.isDisjoint(with: b) else { continue }
                found.append(QuadClearanceDiagnostic(
                    .mergedStations, context: context, lines: ((byName[first] ?? []) + (byName[second] ?? [])).map(\.line).sorted(), stations: [first, second],
                    obstacle: "one station for \(first) and \(second)"
                ))
            }
        }
        return found
    }

    /// `line`'s platforms at `name` within `band` over the station's
    /// ground, and level.
    private func storey(_ station: QuadInterchangeStation, line: String, band: ClosedRange<Double>, context: QuadInterchangeContext, name: String) -> [QuadClearanceDiagnostic] {
        let heights = station.platforms.filter { $0.line == line }.map { $0.railTop - station.ground }
        guard let low = heights.min(), let high = heights.max() else { return [] }
        var found: [QuadClearanceDiagnostic] = []
        if low < band.lowerBound || high > band.upperBound {
            let measured = low < band.lowerBound ? low : high
            found.append(QuadClearanceDiagnostic(
                .storeyOutOfBand, context: context, lines: [line], stations: [name], measured: measured,
                required: low < band.lowerBound ? band.lowerBound : band.upperBound, obstacle: "band \(band.lowerBound)...\(band.upperBound) m"
            ))
        }
        if high - low > sameLevel {
            found.append(QuadClearanceDiagnostic(.unevenPlatforms, context: context, lines: [line], stations: [name], measured: high - low, required: sameLevel, obstacle: "platform rail tops"))
        }
        return found
    }

    /// No crossover between `line` and `others`, and no node shared.
    private func crossLine(_ station: QuadInterchangeStation, line: String, others: [String], context: QuadInterchangeContext) -> [QuadClearanceDiagnostic] {
        var found: [QuadClearanceDiagnostic] = []
        let tracks = station.tracks.sorted { $0.key < $1.key }
        let theirs = tracks.filter { others.contains($0.line) }
        let theirKeys = Set(theirs.map(\.key))
        for track in tracks where track.line == line {
            for node in track.nodes {
                for exit in node.exits.sorted() where theirKeys.contains(exit) {
                    found.append(QuadClearanceDiagnostic(.crossLineCrossover, context: context, lines: [line, exit.split(separator: "/").first.map(String.init) ?? exit], tracks: [track.key, exit], point: node.at, obstacle: "exit \(node.id)"))
                }
                for other in theirs where other.nodes.contains(where: { $0.id == node.id }) {
                    found.append(QuadClearanceDiagnostic(.crossLineCrossover, context: context, lines: [line, other.line], tracks: [track.key, other.key], point: node.at, obstacle: "shared node \(node.id)"))
                }
            }
        }
        for other in theirs {
            for node in other.nodes {
                for exit in node.exits.sorted() where exit.hasPrefix("\(line)/") {
                    found.append(QuadClearanceDiagnostic(.crossLineCrossover, context: context, lines: [line, other.line], tracks: [exit, other.key], point: node.at, obstacle: "exit \(node.id)"))
                }
            }
        }
        return found
    }

    /// No two of `lines`' platforms at one place on one level, or with one
    /// number.
    private func overlappingPlatforms(_ station: QuadInterchangeStation, lines: [String], context: QuadInterchangeContext) -> [QuadClearanceDiagnostic] {
        let metre = Self.metre
        let platforms = station.platforms.filter { lines.contains($0.line) }
            .sorted { ($0.line, $0.track, $0.number ?? -1) < ($1.line, $1.track, $1.number ?? -1) }
        var found: [QuadClearanceDiagnostic] = []
        for (index, a) in platforms.enumerated() {
            for b in platforms.dropFirst(index + 1) where a.line != b.line {
                let numbered = a.number != nil && a.number == b.number && a.station == b.station
                let gap = min(
                    a.from.distance(toSegment: b.from, b.to), a.to.distance(toSegment: b.from, b.to),
                    b.from.distance(toSegment: a.from, a.to), b.to.distance(toSegment: a.from, a.to)
                ) / metre
                let crossing = !FlatCrossing.crossings(of: WorldPath([a.from, a.to]), with: WorldPath([b.from, b.to])).isEmpty
                let reach = (a.width + b.width) / 2
                let overlapping = (crossing || gap < reach) && abs(a.railTop - b.railTop) <= railClearance
                guard numbered || overlapping else { continue }
                found.append(QuadClearanceDiagnostic(
                    .overlappingPlatform, context: context, lines: [a.line, b.line], tracks: ["\(a.line)/\(a.track)", "\(b.line)/\(b.track)"],
                    point: a.from, measured: crossing ? 0 : gap, required: reach,
                    obstacle: numbered ? "both number \(a.number ?? 0)" : "platform faces overlap"
                ))
            }
        }
        return found
    }
}
