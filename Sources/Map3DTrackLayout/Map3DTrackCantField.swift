import GameCore

// Decision 2349: the cant of a world's own track, everywhere on it. The 3D
// map's rails and the trains on them both ask this one field, on iOS
// (`GamePresentation`) and Android (`GameCoreC`), so a wheel stands on its
// rail whatever the curve. Worked out from the world alone; nothing of it is
// in a save.

/// Which country's railway rules a map's track is laid to.
public enum Map3DTrackCantRegion: Hashable, Sendable {
    case taiwan, hongKong, japan, finland

    /// The country round `anchor`, in the boxes `Map3DRegionLook` has;
    /// Taiwan for a map with no anchor.
    public init(anchor: GeoAnchor?) {
        guard let anchor else {
            self = .taiwan
            return
        }
        if 221_000_000...226_000_000 ~= anchor.latitude, 1_138_000_000...1_145_000_000 ~= anchor.longitude {
            self = .hongKong
        } else if 595_000_000...702_000_000 ~= anchor.latitude, 190_000_000...316_000_000 ~= anchor.longitude {
            self = .finland
        } else if 240_000_000...460_000_000 ~= anchor.latitude, 1_225_000_000...1_460_000_000 ~= anchor.longitude {
            self = .japan
        } else {
            self = .taiwan
        }
    }
}

extension Map3DTrackCant.CantProfile {
    /// What track of `gauge` is built to in `region`; `nil` for track that
    /// stays level: a guideway, the 762 mm forest railway, and the
    /// three-rail track of an old save, whose gauges would lean differently.
    public static func of(gauge: TrackGauge, system: TrackSystem = .conventional, region: Map3DTrackCantRegion) -> Self? {
        guard !system.isGuideway, gauge.rails.count == 1, let rail = gauge.rails.first else { return nil }
        switch rail {
        case .cape:
            // Finland's map lays track nothing set a gauge for at its own.
            return region == .finland ? .finlandVR : region == .japan ? .japanConventional : .tra
        case .standard:
            if gauge.loading == .shinkansen { return region == .japan ? .shinkansen : .thsr }
            return region == .japan ? .japanStandardGauge : .metro
        case .broad:
            return .finlandVR
        default:
            return nil
        }
    }
}

/// The cant all along a world's track (decision 2349).
///
/// Level: the track no line runs on (a depot, a yard, a loop), a tram's or a
/// people mover's, and every platform and turnout with a car's length round
/// it.
public struct Map3DTrackCantField: Sendable {
    public typealias Cant = Map3DTrackCant

    /// How far a platform's or a turnout's level track runs on past it,
    /// metres: one car, the longest drawn (Finland's 26.4 m coaches), so a
    /// car standing over its end stands level.
    public static let carMetres = 27.0
    /// How far from its node a turnout's two tracks still share a bed,
    /// metres: they stand 3.4 m apart 45 m along a curve of 300 m.
    public static let turnoutMetres = 45.0
    /// How far across from a track's middle a place is still on it, metres:
    /// a car's middle hangs 0.5 m inside a curve of 100 m, and the next
    /// track is 3.4 m away or more.
    static let reachMetres = 1.25
    /// How far over or under it, metres.
    static let riseMetres = 2.0
    /// How nearly the same way a place faces as the track (a cosine).
    static let sameWay = 0.9
    private static let cellMetres = 32.0
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// The cant at a place, positive leaning left of the way asked.
    public struct Lean: Hashable, Sendable {
        public let signedCantMm: Double
        public let profile: Cant.CantProfile

        public init(signedCantMm: Double, profile: Cant.CantProfile) {
            self.signedCantMm = signedCantMm
            self.profile = profile
        }

        /// How the track, and the car on it, stands: 1 : 1, as real track
        /// (the owner's decision: never exaggerated).
        public var pose: Cant.Pose { Cant.pose(signedCantMm: signedCantMm, profile: profile, exaggeration: 1) }
    }

    /// Canted track between two of a layout's stations: metres from the
    /// world's origin, x east, y south, z up; its cants positive leaning
    /// left from `a` to `b`.
    struct Piece: Sendable {
        let ax: Double, ay: Double, az: Double
        let bx: Double, by: Double, bz: Double
        let cantA: Double, cantB: Double
        let profile: Cant.CantProfile
    }

    private struct Cell: Hashable, Sendable {
        let column: Int
        let row: Int
    }

    let pieces: [Piece]
    private let cells: [Cell: [Int32]]

    /// Whether no track of it leans.
    public var isLevel: Bool { pieces.isEmpty }

    /// Level everywhere.
    public init() { self.init(pieces: []) }

    init(pieces: [Piece]) {
        var cells: [Cell: [Int32]] = [:]
        for (index, piece) in pieces.enumerated() {
            let low = Self.cell(min(piece.ax, piece.bx) - Self.reachMetres, min(piece.ay, piece.by) - Self.reachMetres)
            let high = Self.cell(max(piece.ax, piece.bx) + Self.reachMetres, max(piece.ay, piece.by) + Self.reachMetres)
            for row in low.row...high.row {
                for column in low.column...high.column { cells[Cell(column: column, row: row), default: []].append(Int32(index)) }
            }
        }
        self.pieces = pieces
        self.cells = cells
    }

    private static func cell(_ x: Double, _ y: Double) -> Cell {
        Cell(column: Int((x / cellMetres).rounded(.down)), row: Int((y / cellMetres).rounded(.down)))
    }

    // MARK: Asking

    /// How the track at a place leans, looking along (`dx`, `dy`); `nil`
    /// where it is level or there is none. World units, `y` south and `z`
    /// the track's own height.
    public func lean(x: Double, y: Double, z: Double, dx: Double, dy: Double) -> Lean? {
        guard !pieces.isEmpty, x.isFinite, y.isFinite, z.isFinite else { return nil }
        let size = (dx * dx + dy * dy).squareRoot()
        guard size > 0, size.isFinite else { return nil }
        let px = x / Self.metre, py = y / Self.metre, pz = z / Self.metre
        guard let near = cells[Self.cell(px, py)] else { return nil }
        var best = Self.reachMetres * Self.reachMetres, cant = 0.0
        var profile: Cant.CantProfile?
        for index in near {
            let piece = pieces[Int(index)]
            let ux = piece.bx - piece.ax, uy = piece.by - piece.ay
            let squared = ux * ux + uy * uy
            let way = (ux * dx + uy * dy) / (squared.squareRoot() * size)
            guard abs(way) >= Self.sameWay else { continue }
            let share = min(max(((px - piece.ax) * ux + (py - piece.ay) * uy) / squared, 0), 1)
            let ox = piece.ax + ux * share - px, oy = piece.ay + uy * share - py
            let off = ox * ox + oy * oy
            guard off < best, abs(piece.az + (piece.bz - piece.az) * share - pz) <= Self.riseMetres else { continue }
            best = off
            cant = piece.cantA + (piece.cantB - piece.cantA) * share
            if way < 0 { cant = -cant }
            profile = piece.profile
        }
        guard let profile, abs(cant) > 1e-6 else { return nil }
        return Lean(signedCantMm: cant, profile: profile)
    }

    /// The places (world units) where this and `other` lean differently by
    /// over a millimetre: what is drawn there is built again.
    public func differences(from other: Map3DTrackCantField) -> [(x: Double, y: Double)] {
        func missing(of one: Map3DTrackCantField, in two: Map3DTrackCantField) -> [(x: Double, y: Double)] {
            var places: [(x: Double, y: Double)] = []
            for piece in one.pieces {
                let x = (piece.ax + piece.bx) / 2 * Self.metre, y = (piece.ay + piece.by) / 2 * Self.metre
                let there = two.lean(x: x, y: y, z: (piece.az + piece.bz) / 2 * Self.metre, dx: piece.bx - piece.ax, dy: piece.by - piece.ay)
                if abs((there?.signedCantMm ?? 0) - (piece.cantA + piece.cantB) / 2) > 1 { places.append((x, y)) }
            }
            return places
        }
        return missing(of: self, in: other) + missing(of: other, in: self)
    }

    // MARK: Along a line

    /// How far apart the cant along a drawn line is read, metres.
    static let readMetres = 2.0
    /// How far from the field's the cant drawn between two points may be, mm.
    public static let toleranceMm = 1.0
    /// The same for a bed, whose top is well under the rails' feet: hardly a
    /// point more, for what is drawn at every distance.
    public static let bedToleranceMm = 10.0

    /// A drawn line where the track leans: its own points and those put in
    /// between, so that the cant drawn straight from point to point is the
    /// field's.
    public struct Leaning: Sendable {
        /// Where each point is on the line given: the piece it is in (from
        /// that point to the next) and its share of it; 0 for its own.
        public let places: [(piece: Int, share: Double)]
        /// The cant at each, mm, positive leaning left along the line.
        public let cants: [Double]
        public let profile: Cant.CantProfile

        public var poses: [Cant.Pose] { cants.map { Lean(signedCantMm: $0, profile: profile).pose } }
    }

    /// The cant along `line` (world units), no more than `tolerance` (mm) off
    /// between two points; `nil` where all of it is level, and then it is
    /// drawn as it always was.
    public func leaning(along line: [(x: Double, y: Double, z: Double)], tolerance: Double = toleranceMm) -> Leaning? {
        guard !pieces.isEmpty, line.count > 1 else { return nil }
        var profile: Cant.CantProfile?
        func cant(_ piece: Int, _ share: Double) -> Double {
            let a = line[piece], b = line[piece + 1]
            guard let lean = lean(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share, z: a.z + (b.z - a.z) * share,
                                  dx: b.x - a.x, dy: b.y - a.y) else { return 0 }
            profile = lean.profile
            return lean.signedCantMm
        }
        // The first point's from the first piece with a way to look along.
        let first = line.indices.dropLast().first { line[$0].x != line[$0 + 1].x || line[$0].y != line[$0 + 1].y } ?? 0
        var places: [(piece: Int, share: Double)] = [(0, 0)]
        var cants = [cant(first, 0)]
        for piece in 0..<(line.count - 1) {
            let a = line[piece], b = line[piece + 1]
            let metres = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot() / Self.metre
            let last = piece + 1 == line.count - 1
            guard metres > 0, metres.isFinite else {
                places.append(last ? (piece, 1) : (piece + 1, 0))
                cants.append(cants[cants.count - 1])
                continue
            }
            let steps = max(1, Int((metres / Self.readMetres).rounded(.up)))
            var read = [cants[cants.count - 1]]
            for step in 1...steps { read.append(cant(piece, Double(step) / Double(steps))) }
            var kept: [Int] = []
            Self.keep(read, from: 0, to: steps, tolerance: tolerance, into: &kept)
            for step in kept {
                places.append((piece, Double(step) / Double(steps)))
                cants.append(read[step])
            }
            places.append(last ? (piece, 1) : (piece + 1, 0))
            cants.append(read[steps])
        }
        guard let profile, cants.contains(where: { $0 != 0 }) else { return nil }
        return Leaning(places: places, cants: cants, profile: profile)
    }

    /// The readings between `low` and `high` a straight line from one to the
    /// other passes too far from, in order.
    private static func keep(_ read: [Double], from low: Int, to high: Int, tolerance: Double, into kept: inout [Int]) {
        guard high - low > 1 else { return }
        var worst = tolerance, at: Int?
        for step in (low + 1)..<high {
            let straight = read[low] + (read[high] - read[low]) * Double(step - low) / Double(high - low)
            if abs(read[step] - straight) > worst { (worst, at) = (abs(read[step] - straight), step) }
        }
        guard let at else { return }
        keep(read, from: low, to: at, tolerance: tolerance, into: &kept)
        kept.append(at)
        keep(read, from: at, to: high, tolerance: tolerance, into: &kept)
    }

    // MARK: Laying it

    /// The cant of `world`'s track.
    public init(world: GameWorld) {
        let speeds = Self.lineSpeeds(in: world)
        guard !speeds.isEmpty else {
            self.init()
            return
        }
        let region = Map3DTrackCantRegion(anchor: world.geoAnchor)
        let edges = world.network.edges
        let profiles = edges.map { Cant.CantProfile.of(gauge: $0.gauge, system: $0.system, region: region) }
        var meeting: [TrackNodeID: [(edge: Int, isFrom: Bool)]] = [:]
        for (index, edge) in edges.enumerated() {
            meeting[edge.from, default: []].append((index, true))
            meeting[edge.to, default: []].append((index, false))
        }
        /// The edge that runs on from `edge` through the node at its end,
        /// where the two are one track and nothing else meets them.
        func next(_ edge: Int, atFrom: Bool) -> (edge: Int, isFrom: Bool)? {
            let ends = meeting[atFrom ? edges[edge].from : edges[edge].to] ?? []
            guard ends.count == 2, let other = ends.first(where: { $0.edge != edge }), profiles[other.edge] == profiles[edge] else { return nil }
            return other
        }
        var laid = [Bool](repeating: false, count: edges.count)
        var pieces: [Piece] = []
        func lay(from first: Int, atFrom: Bool) {
            var chain: [(edge: Int, forward: Bool)] = [], at: (edge: Int, isFrom: Bool)? = (first, atFrom), isRing = false
            while let here = at {
                if laid[here.edge] { isRing = true; break }
                laid[here.edge] = true
                chain.append((here.edge, here.isFrom))
                at = next(here.edge, atFrom: !here.isFrom)
            }
            guard let profile = profiles[first] else { return }
            Self.lay(chain, isRing: isRing, edges: edges, profile: profile, speeds: speeds, world: world,
                     isOpenEnd: { (meeting[$0] ?? []).count == 1 }, into: &pieces)
        }
        // Each track from one of its ends, then the rings, which have none.
        for edge in edges.indices where !laid[edge] && profiles[edge] != nil {
            if next(edge, atFrom: true) == nil {
                lay(from: edge, atFrom: true)
            } else if next(edge, atFrom: false) == nil {
                lay(from: edge, atFrom: false)
            }
        }
        for edge in edges.indices where !laid[edge] && profiles[edge] != nil { lay(from: edge, atFrom: true) }
        self.init(pieces: pieces)
    }

    /// Lays one track: `chain`, its edges in order and which way each is run.
    private static func lay(_ chain: [(edge: Int, forward: Bool)], isRing: Bool, edges: [TrackEdge], profile: Cant.CantProfile,
                            speeds: [TrackEdgeID: Double], world: GameWorld, isOpenEnd: (TrackNodeID) -> Bool, into pieces: inout [Piece]) {
        guard chain.contains(where: { (speeds[edges[$0.edge].id] ?? 0) > 0 }) else { return }
        var points: [Cant.Point] = [], heights: [(at: Double, z: Double)] = []
        var places: [Double] = [], zones: [Cant.ZeroZone] = []
        var starts: [(at: Double, speed: Double)] = []
        var reached = 0.0
        for (index, forward) in chain {
            let edge = edges[index]
            guard let geometry = world.trackGeometry(of: edge.id), geometry.points.count > 1 else { return }
            // The metres along each edge are read off its own points, from
            // its `from` node, so an edit elsewhere on the track moves
            // nothing here.
            var travelled = [0.0]
            for (a, b) in zip(geometry.points, geometry.points.dropFirst()) {
                let dx = Double(b.x - a.x) / metre, dy = Double(b.y - a.y) / metre
                travelled.append(travelled[travelled.count - 1] + (dx * dx + dy * dy).squareRoot())
            }
            let length = travelled[travelled.count - 1], start = reached
            guard length > 0 else { continue }
            func along(_ metres: Double) -> Double { start + (forward ? metres : length - metres) }
            for at in forward ? Array(geometry.points.indices) : geometry.points.indices.reversed() {
                let point = geometry.points[at]
                points.append(Cant.Point(x: Double(point.x) / metre, y: Double(point.y) / metre))
                heights.append((along(travelled[at]), Double(point.z) / metre))
            }
            for step in 0...Int((length / Cant.stepMetres).rounded(.down)) { places.append(along(Double(step) * Cant.stepMetres)) }
            places.append(along(length))
            let scale = length / max(Double(geometry.length), 1)
            for platform in world.network.platforms(on: edge.id) {
                let a = along(Double(platform.start) * scale), b = along(Double(platform.end) * scale)
                zones.append(Cant.ZeroZone(start: min(a, b) - carMetres, end: max(a, b) + carMetres))
            }
            starts.append((start, speeds[edge.id] ?? 0))
            reached += length
        }
        guard reached > 0, let first = chain.first, let last = chain.last else { return }
        // A turnout, a diamond or another railway's track at either end;
        // nothing where the track just stops. A ring's seam is level.
        let head = first.forward ? edges[first.edge].from : edges[first.edge].to
        let tail = last.forward ? edges[last.edge].to : edges[last.edge].from
        let reach = isRing ? 0 : turnoutMetres + carMetres
        if isRing || !isOpenEnd(head) { zones.append(Cant.ZeroZone(start: 0, end: reach)) }
        if isRing || !isOpenEnd(tail) { zones.append(Cant.ZeroZone(start: reached - reach, end: reached)) }

        let path = Cant.Path(points)
        let layout = Cant.layout(along: path, places: places, profile: profile, zeroZones: zones) { distance in
            var low = 0, high = starts.count
            while high - low > 1 {
                let middle = (low + high) / 2
                if starts[middle].at <= distance { low = middle } else { high = middle }
            }
            return starts[low].speed
        }
        func height(at distance: Double) -> Double {
            var low = 0, high = heights.count - 1
            while high - low > 1 {
                let middle = (low + high) / 2
                if heights[middle].at <= distance { low = middle } else { high = middle }
            }
            let a = heights[low], b = heights[high]
            return b.at > a.at ? a.z + (b.z - a.z) * min(max((distance - a.at) / (b.at - a.at), 0), 1) : a.z
        }
        let cants = steadied(layout.stations)
        for index in cants.indices.dropFirst() where cants[index - 1] != 0 || cants[index] != 0 {
            let start = layout.stations[index - 1].distance, end = layout.stations[index].distance
            let from = path.point(at: start), to = path.point(at: end)
            guard from != to else { continue }
            pieces.append(Piece(ax: from.x, ay: from.y, az: height(at: start), bx: to.x, by: to.y, bz: height(at: end),
                                cantA: cants[index - 1], cantB: cants[index], profile: profile))
        }
    }

    /// The stations' cants with the steps to and fro of one laying step
    /// (``Map3DTrackCant/quantumMm``), which a curve drawn by points gives as
    /// its radius wavers from one to the next, run straight: real track keeps
    /// one cant round a curve. Level stations stay level, nothing ramps
    /// faster than it did, and nothing is over the system's most.
    private static func steadied(_ stations: [Cant.Station]) -> [Double] {
        var cants = stations.map(\.cantMm), start = 0
        while start < cants.count {
            guard cants[start] != 0 else { start += 1; continue }
            var end = start
            while end + 1 < cants.count, cants[end + 1] != 0, (cants[end + 1] > 0) == (cants[start] > 0) { end += 1 }
            // From the level station before it to the one after, by distance.
            let low = max(0, start - 1), high = min(cants.count - 1, end + 1)
            var ends = [low, high], kept = [low, high]
            while let to = ends.popLast(), let from = ends.popLast() {
                let run = stations[to].distance - stations[from].distance
                guard to - from > 1, run > 0 else { continue }
                var worst = Cant.quantumMm, at: Int?
                for index in (from + 1)..<to {
                    let straight = stations[from].cantMm + (stations[to].cantMm - stations[from].cantMm) * (stations[index].distance - stations[from].distance) / run
                    let off = abs(stations[index].cantMm - straight)
                    if off > worst { (worst, at) = (off, index) }
                }
                guard let at else { continue }
                kept.append(at)
                ends += [from, at, at, to]
            }
            kept.sort()
            for (from, to) in zip(kept, kept.dropFirst()) {
                let run = stations[to].distance - stations[from].distance
                guard run > 0 else { continue }
                for index in max(from, start)...min(to, end) {
                    cants[index] = stations[from].cantMm + (stations[to].cantMm - stations[from].cantMm) * (stations[index].distance - stations[from].distance) / run
                }
            }
            start = end + 1
        }
        return cants
    }

    // MARK: The lines

    /// The line speed of each edge a line runs on, km/h: the fastest line's.
    /// 0 for an edge a tram or a people mover runs on, which stays level.
    static func lineSpeeds(in world: GameWorld) -> [TrackEdgeID: Double] {
        var speeds: [TrackEdgeID: Double] = [:], level = Set<TrackEdgeID>()
        for line in world.lines {
            let isStreet = isStreetRun(line, in: world), speed = Double(line.performance.topSpeed)
            var journeys = [world.lineJourney(line.id)]
            for pattern in line.patterns.indices { journeys.append(world.lineJourney(line.id, pattern: pattern)) }
            // Decision 1908: a ring's other lap runs on the other track.
            if line.isRing { journeys.append(world.ringJourney(line.id, way: .outer)) }
            for case let journey? in journeys {
                guard case .onEdge(let start, _) = journey.start else { continue }
                for edge in [start.edge] + journey.legs.flatMap({ $0.path.traversals.map(\.edge) }) {
                    speeds[edge] = max(speeds[edge] ?? 0, speed)
                    if isStreet { level.insert(edge) }
                }
            }
        }
        for edge in level { speeds[edge] = 0 }
        return speeds
    }

    /// Whether `line` runs a light rail's trams or a rubber-tyred people
    /// mover.
    static func isStreetRun(_ line: ServiceLine, in world: GameWorld) -> Bool {
        line.assignedTrains.contains { id in
            let type = world.train(id: id)?.type
            return type == .c || type == .apm
        }
    }
}

/// What of a world's lines its track's cant is worked out from (decision
/// 2349), for the 3D map's scene key.
public struct Map3DTrackCantSignature: Hashable, Sendable {
    private struct Line: Hashable, Sendable {
        let line: LineID
        let stops: [StationID]
        let isRing: Bool
        let topSpeed: Int64
        let isStreetRun: Bool
        let services: Int
    }

    private let lines: [Line]

    public init(world: GameWorld) {
        lines = world.lines.map { line in
            var hasher = Hasher()
            hasher.combine(line.routePreferences)
            for pattern in line.patterns {
                hasher.combine(pattern.calls)
                hasher.combine(pattern.routePreferences)
            }
            return Line(line: line.id, stops: line.stops, isRing: line.isRing, topSpeed: line.performance.topSpeed,
                        isStreetRun: Map3DTrackCantField.isStreetRun(line, in: world), services: hasher.finalize())
        }
    }
}
