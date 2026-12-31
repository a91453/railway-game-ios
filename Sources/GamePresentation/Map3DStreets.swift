import GameCore

// Decision 263: the streets of a map with no base map. The city's lots
// stand on the world's 64 m grid, so its streets run along the grid's
// lines; which line is a main road, a street or a lane, and where two lots
// share a block with no street between them, is seeded from the line's
// place in the world, the same every time. The kinds and widths are the
// real map's (decision 241: `Map3DBaseMap.RoadKind`), so a seeded street
// looks, is furnished (decision 244) and carries traffic (decision 259)
// as a real one does. The track comes first: a street gives way where it
// would run along the track or a platform, and where it crosses track
// laid on the ground it crosses it at a level crossing (平交道).

/// Which grid edges beside the city's lots are streets, and of what kind.
struct Map3DSeededStreets: Sendable {
    /// One 64 m side of a grid cell: on the horizontal line `line`
    /// (between rows `line − 1` and `line`) at column `along`, or on the
    /// vertical line `line` (between columns) at row `along`.
    struct Edge: Hashable, Comparable, Sendable {
        let horizontal: Bool
        let line: Int
        let along: Int

        static func < (a: Edge, b: Edge) -> Bool {
            (a.horizontal ? 0 : 1, a.line, a.along) < (b.horizontal ? 0 : 1, b.line, b.along)
        }
    }

    let edges: [Edge: Map3DBaseMap.RoadKind]

    /// The streets beside `built`, the city's built lots by cell and their
    /// density: every edge with a built lot on either side, of its line's
    /// kind; a lane next to dense lots widened to a street; now and then a
    /// lane between two low lots left out, so they share a block.
    ///
    /// Decision 400: every side of a cell in `roads` (the world's road
    /// grid) is a street too, of its line's kind, never left out.
    init(built: [Map3DScene.ChunkKey: Int], roads: Set<Map3DScene.ChunkKey> = []) {
        var edges: [Edge: Map3DBaseMap.RoadKind] = [:]
        for cell in roads {
            for edge in [Edge(horizontal: true, line: cell.row, along: cell.column), Edge(horizontal: true, line: cell.row + 1, along: cell.column),
                         Edge(horizontal: false, line: cell.column, along: cell.row), Edge(horizontal: false, line: cell.column + 1, along: cell.row)] {
                edges[edge] = Self.kind(ofLine: edge.line, horizontal: edge.horizontal)
            }
        }
        for (cell, _) in built {
            let sides = [Edge(horizontal: true, line: cell.row, along: cell.column), Edge(horizontal: true, line: cell.row + 1, along: cell.column),
                         Edge(horizontal: false, line: cell.column, along: cell.row), Edge(horizontal: false, line: cell.column + 1, along: cell.row)]
            for edge in sides where edges[edge] == nil {
                let (first, second) = Self.cells(beside: edge)
                let densities = [built[first], built[second]]
                var kind = Self.kind(ofLine: edge.line, horizontal: edge.horizontal)
                if kind == .minor, densities.contains(where: { ($0 ?? 0) >= 3 }) { kind = .tertiary }
                if kind == .minor, densities.allSatisfy({ ($0 ?? 99) <= 2 }),
                   map3DRandom(Int32(truncatingIfNeeded: edge.line), Int32(truncatingIfNeeded: edge.along), salt: edge.horizontal ? 2631 : 2632) < 0.25 {
                    continue
                }
                edges[edge] = kind
            }
        }
        // A main road or a street (not a lane: lanes end at the railway)
        // goes on across a short stretch with no lot either side (the
        // cells the track takes, a plaza): up to three edges between two of
        // the same line's, so the track does not cut it in two; its level
        // crossing joins it.
        var lines: [Edge: [Int]] = [:]
        for edge in edges.keys { lines[Edge(horizontal: edge.horizontal, line: edge.line, along: 0), default: []].append(edge.along) }
        for (line, alongs) in lines {
            let sorted = alongs.sorted()
            for (a, b) in zip(sorted, sorted.dropFirst()) where b - a > 1 && b - a <= 4 {
                let gap = (a + 1)..<b
                let open = gap.allSatisfy { along in
                    let (first, second) = Self.cells(beside: Edge(horizontal: line.horizontal, line: line.line, along: along))
                    return built[first] == nil && built[second] == nil
                }
                let kind = Self.kind(ofLine: line.line, horizontal: line.horizontal)
                guard open, Self.crossesTrack(line: line.line, horizontal: line.horizontal) else { continue }
                for along in gap { edges[Edge(horizontal: line.horizontal, line: line.line, along: along)] = kind }
            }
        }
        self.edges = edges
    }

    /// The two cells an edge lies between.
    static func cells(beside edge: Edge) -> (Map3DScene.ChunkKey, Map3DScene.ChunkKey) {
        edge.horizontal
            ? (Map3DScene.ChunkKey(column: edge.along, row: edge.line - 1), Map3DScene.ChunkKey(column: edge.along, row: edge.line))
            : (Map3DScene.ChunkKey(column: edge.line - 1, row: edge.along), Map3DScene.ChunkKey(column: edge.line, row: edge.along))
    }

    /// A grid line's kind: a main road every four to six lines each way
    /// (250–380 m, a Taiwanese town's 路 between its 街), the rest a
    /// street or a lane (巷) at about even odds.
    static func kind(ofLine line: Int, horizontal: Bool) -> Map3DBaseMap.RoadKind {
        let axis: Int32 = horizontal ? 1 : 2
        let period = 4 + min(Int(map3DRandom(axis, 0, salt: 2633) * 3), 2)
        let offset = min(Int(map3DRandom(axis, 0, salt: 2634) * Float(period)), period - 1)
        if ((line - offset) % period + period) % period == 0 { return .primary }
        return map3DRandom(Int32(truncatingIfNeeded: line), axis, salt: 2635) < 0.55 ? .tertiary : .minor
    }

    /// Whether a grid line's street goes on over the railway: every main
    /// road, half the streets (seeded), no lane; the rest end at it.
    static func crossesTrack(line: Int, horizontal: Bool) -> Bool {
        switch kind(ofLine: line, horizontal: horizontal) {
        case .primary: true
        case .tertiary: map3DRandom(Int32(truncatingIfNeeded: line), horizontal ? 1 : 2, salt: 2636) < 0.5
        default: false
        }
    }

    /// How far from a street's middle its pavement reaches, metres: where a
    /// house's front may stand.
    static func clearance(_ kind: Map3DBaseMap.RoadKind) -> Float {
        kind.width(ramp: false) / 2 + Map3DScene.Builder.sidewalk(of: kind)
    }
}

/// Decision 263: a level crossing (平交道): where a street crosses track
/// laid on the ground, a deck over the rails, ramps up to it, stop lines
/// and the barriers.
struct Map3DLevelCrossing: Sendable {
    /// On the street's middle line over the track (between its tracks,
    /// where it crosses more than one), at the rails' height.
    let point: Map3DPoint
    /// The street's way, level.
    let along: Map3DPoint
    let kind: Map3DBaseMap.RoadKind
    /// Decision 267: the track's way, level, and how far apart along the
    /// street its outermost tracks are crossed (0 for one track).
    var trackWay: Map3DPoint = Map3DPoint(0, 0, 1)
    var spread: Float = 0
    /// Decision 941: where its two barriers' posts stand, on the side the
    /// street comes from (`end` −1) and the other (+1), for their booms
    /// (``Map3DCrossingBooms``); empty until laid.
    var gateFeet: [(end: Float, foot: Map3DPoint)] = []
    /// Decision 1092 (`REF-TRA-OFFICIAL-CROSSINGS`): official TRA crossing
    /// metadata attached when calibrated against ``TraOfficialCrossings``.
    var officialName: String? = nil
    var officialTracks: Int? = nil
    var electrified: Bool? = nil
    /// Decision 1901: over a light rail's or a street tram's track, which
    /// has no barriers, no warning post and no bells: only its paint, on
    /// the street's own surface where the rails lie in it (`isFlush`), or
    /// on the deck over them where they stand on a bed of their own.
    var isLightRail = false
    var isFlush = false
    /// Decision 1936: whose map it is on, for its lamps
    /// (``Map3DCrossingBooms``).
    var region = Map3DStreetRegion.taiwan
    /// Decision 1936: whether it has the railway's posts, booms, cabinet
    /// and paint: not a light rail's (decision 1901), and none in Hong
    /// Kong, where only the deck is laid, so a road the player's track
    /// cuts does not run through its bed.
    var isGated: Bool { !isLightRail && region.hasRailwayCrossings }
    /// Decision 1960: whether the yellow cross-hatching (網狀線) is painted
    /// on it: Taiwan's own marking, on a railway's crossing and a light
    /// rail's alike. Japan's, Finland's and Hong Kong's keep the road's
    /// colour, their panels and their white stop lines.
    var isHatched: Bool { region == .taiwan && (isGated || isLightRail) }

    /// Across the street, to its left.
    var across: Map3DPoint { Map3DPoint(-along.z, 0, along.x) }

    /// Half the deck along the street over one track crossed square on,
    /// and how far past the deck the ramps reach the road again: long and
    /// gentle, about 1 in 13 over the track's raised bed
    /// (``Map3DScene/railLift``). Decision 941: the deck level 3.2 m past
    /// the track, the reference's `FLAT` (``Map3DLevelCrossingDeck/flat``;
    /// decision 263's 2.6 covered only the 4.6 m bed).
    static let deckHalf: Float = Map3DLevelCrossingDeck.flat
    static let ramp: Float = 9.4
    /// Decision 1901: how far past the tracks' own room the paint reaches
    /// along the street where the rails lie in it, with no ramps to cross:
    /// a car's length.
    static let flushApproach: Float = 5
    /// The most tracks a deck covers apart, metres along the street: a
    /// double track's two (4 m apart) and a little more.
    static let mostSpread: Float = 8
    /// The longest half deck, for a sharply slanting crossing.
    static let longestDeckHalf: Float = 9
    /// The deck's top over the rails' line (``Map3DScene/railLift``):
    /// just over the rail heads.
    static let deckRise: Float = 0.22
    /// Where the barriers stand from the track's middle, across the track
    /// (the stop lines stand a metre past the ramps).
    static let barrier: Float = 3.8

    /// Decision 1901: the street's own surface where the rails lie in it.
    var deckTop: Float { isFlush ? point.y : point.y + Self.deckRise }
    /// Half the street's width with its pavements.
    var halfWidth: Float { Map3DSeededStreets.clearance(kind) }
    /// The sine of the angle between the street and the track: 1 square
    /// on.
    var crossingSine: Float { max(abs(along.x * trackWay.z - along.z * trackWay.x), 0.5) }
    /// Decision 267: half the deck along the street: longer the more the
    /// street slants across the track (the bed's width over the sine), and
    /// over all its tracks.
    var deckHalfLength: Float { min(Self.deckHalf / crossingSine + spread / 2, Self.longestDeckHalf) }
    /// Where the ramps reach the road again, from the middle.
    /// Decision 1901: the paint's end where the rails lie in the street.
    var rampEnd: Float { deckHalfLength + (isFlush ? Self.flushApproach : Self.ramp) }

    /// How much higher than its road a point is over the deck or its
    /// ramps, given the road's surface there; 0 off the crossing.
    func rise(x: Float, z: Float, road: Float) -> Float {
        guard !isFlush else { return 0 }
        let dx = x - point.x, dz = z - point.z
        let d = abs(dx * along.x + dz * along.z), side = abs(dx * along.z - dz * along.x)
        guard side <= halfWidth + 0.5, d < rampEnd else { return 0 }
        let full = max(deckTop - road, 0)
        return d <= deckHalfLength ? full : full * (rampEnd - d) / (rampEnd - deckHalfLength)
    }

    /// Decision 267: where a thing stands `fromTrack` metres from the
    /// track's middle (across the track, on the side the street comes from
    /// for `end` −1, the other for +1) on the line `fromMiddle` metres to
    /// the street's right of its middle line: so a barrier stands clear of
    /// the bed whatever the angle.
    func spot(end: Float, fromTrack: Float, fromMiddle: Float) -> Map3DPoint {
        let across = Map3DPoint(-along.z, 0, along.x)
        // The track's normal, pointing the way the street goes on.
        var normal = Map3DPoint(-trackWay.z, 0, trackWay.x)
        if normal.dot(along) < 0 { normal = -normal }
        let level = Map3DPoint(point.x, 0, point.z)
        let distance = end * (fromTrack + spread / 2)
        let t = (distance - fromMiddle * across.dot(normal)) / max(along.dot(normal), 0.3)
        return level + across * fromMiddle + along * t
    }
}

extension Map3DScene.Builder {
    /// Decision 976: the seeded streets and their level crossings, kept
    /// while the scene is built (``LayerStates/streets``).
    struct StreetState {
        /// Decision 263: the seeded streets kept and the level crossings.
        var streetEdges: [Map3DSeededStreets.Edge: Map3DBaseMap.RoadKind] = [:]
        var crossings: [Map3DLevelCrossing] = []
        /// Decision 1037: Taipei City's outline in world units on a map of
        /// Taiwan, for its lanes' share of scooters.
        var taipeiOutline: [(x: Double, y: Double)]?
        /// Decision 2336: whether the map is Kyushu's, and whether it is a
        /// summer month of Finland's (``Map3DStreetLife/Lane/kyushu``).
        var kyushu = false
        var summer = false
        /// Decision 1176: the streets' surveyed levels, on a map with them.
        var levels: Map3DStreetLevels?
        /// Decision 2489: whether `addStreetLife` captures unlifted road
        /// segments so incremental rebuilds can re-evaluate only the roads
        /// touching rebuilt chunks.
        var recordsRoadSources = false
        var roadBatches: [Map3DStreetLife.RoadBatch] = []
        var currentRoadBatch: Map3DStreetLife.RoadBatch?
    }

    /// Decision 263: how high a level crossing lifts a street's traffic at
    /// scene point (`x`, `z`), over the street's own height there.
    mutating func crossingLift(x: Float, z: Float) -> Float {
        guard !state.streets.crossings.isEmpty else { return 0 }
        var lift: Float = 0
        for crossing in state.streets.crossings where abs(crossing.point.x - x) < 20 && abs(crossing.point.z - z) < 20 {
            let base = roadGround(at: Map3DBaseMap.Point(x: Double(x), z: Double(z)), onDeck: false)
            lift = max(lift, crossing.rise(x: x, z: z, road: base + Self.lift(of: crossing.kind)))
        }
        return lift
    }

    /// What the track does to a street from `a` to `b` (level scene points)
    /// reaching `half` metres each side: nothing; keeps it off (it would
    /// run along the track, under a viaduct's piers or over a platform, or
    /// cross a bank or a cutting); or crosses it at a level crossing.
    enum TrackMeeting: Equatable {
        case clear, blocked
        /// Over the track at `point` (the middle of the tracks crossed, at
        /// the rails' height), the track running `way`, its outermost
        /// tracks `spread` metres apart along the street. Decision 1901:
        /// `lightRail` when every one of them is a light rail's.
        case crossing(Map3DPoint, way: Map3DPoint, spread: Float, lightRail: Bool = false)
    }

    /// A level piece of the track (or, `isPlatform`, a platform's track)
    /// at the rails' height.
    struct TrackSegment {
        let p: Map3DPoint
        let q: Map3DPoint
        let kind: TrackSectionKind
        let isPlatform: Bool
        /// Decision 1901: a light rail's or a street tram's.
        var isLightRail = false
    }

    func trackMeeting(from a: Map3DPoint, to b: Map3DPoint, half: Float, segments: [TrackSegment], index: [Int64: [Int]]) -> TrackMeeting {
        let low = (x: min(a.x, b.x) - half - 12, z: min(a.z, b.z) - half - 12)
        let high = (x: max(a.x, b.x) + half + 12, z: max(a.z, b.z) + half + 12)
        var seen = Set<Int>()
        // Decision 267: every track crossed on the ground (a double track's
        // two), within ``Map3DLevelCrossing/mostSpread`` of one another.
        var hits: [(point: Map3DPoint, way: Map3DPoint)] = []
        var lightRail = true
        // Pieces too near the street, decided once a crossing is known: the
        // track's pieces next to its own crossing are near it too.
        var near: [(p: Map3DPoint, q: Map3DPoint, reach: Float)] = []
        let along = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized ?? Map3DPoint(1, 0, 0)
        for key in Self.trackCells(low: low, high: high) {
            for segment in index[key] ?? [] where seen.insert(segment).inserted {
                let (p, q, kind, isPlatform) = (segments[segment].p, segments[segment].q, segments[segment].kind, segments[segment].isPlatform)
                let clearance: Float = isPlatform ? Self.platformEdge + Self.platformWidth + 1 : Self.bedBottom / 2 + 1
                // No street over a platform, nor beside one.
                if isPlatform, Self.intersection(a, b, p, q) != nil || Self.distance(a, b, p, q) < half + clearance { return .blocked }
                if let hit = Self.intersection(a, b, p, q) {
                    // Crossing at a slant of less than 30° runs along it.
                    let way = Map3DPoint(q.x - p.x, 0, q.z - p.z).normalized ?? along
                    let slant = abs(way.x * along.z - way.z * along.x)
                    // A piece's end shared with the next: one place.
                    if hits.contains(where: { abs($0.point.x - hit.x) < 1 && abs($0.point.z - hit.z) < 1 }) { continue }
                    switch kind {
                    case .tunnel: continue
                    // Under a viaduct or a bridge, where no pier stands in it.
                    case .viaduct where !isPlatform && slant > 0.5, .bridge where !isPlatform && slant > 0.5:
                        if state.elevated.piers.contains(where: { abs($0.x - hit.x) < half + 2 && abs($0.z - hit.z) < half + 2 }) { return .blocked }
                        continue
                    case .surface where !isPlatform && slant > 0.5:
                        let t = Map3DStreetLife.Path([p, q]).map { path in
                            min(max((Map3DPoint(hit.x - p.x, 0, hit.z - p.z)).length / path.length, 0), 1)
                        } ?? 0
                        hits.append((Map3DPoint(hit.x, p.y + (q.y - p.y) * t, hit.z), way))
                        if !segments[segment].isLightRail { lightRail = false }
                    default:
                        return .blocked
                    }
                } else if kind != .tunnel {
                    // Beside a viaduct, clear of its piers; beside anything
                    // else, clear of its bed or platform.
                    let elevated = (kind == .viaduct || kind == .bridge) && !isPlatform
                    let reach = half + (elevated ? Self.pierAcross / 2 + 0.5 : clearance)
                    if Self.distance(a, b, p, q) < reach { near.append((p, q, reach)) }
                }
            }
        }
        guard let first = hits.first else { return near.isEmpty ? .clear : .blocked }
        // Along the street, the tracks crossed; too far apart for one deck,
        // none.
        let distances = hits.map { Map3DPoint($0.point.x - a.x, 0, $0.point.z - a.z).dot(along) }
        guard let low = distances.min(), let high = distances.max(), high - low <= Map3DLevelCrossing.mostSpread else { return .blocked }
        for piece in near {
            // Within a crossing's own reach, it is the track crossing.
            if hits.contains(where: { Self.distance($0.point, $0.point, piece.p, piece.q) < piece.reach + 16 }) { continue }
            return .blocked
        }
        let middle = (low + high) / 2
        let height = hits.map(\.point.y).reduce(0, +) / Float(hits.count)
        let at = a + along * middle
        return .crossing(Map3DPoint(at.x, height, at.z), way: first.way, spread: high - low, lightRail: lightRail)
    }

    /// The track's and the platforms' segments, and their numbers by the
    /// 32 m squares they touch, for ``trackMeeting(from:to:half:segments:index:)``.
    func trackSegments() -> (segments: [TrackSegment], index: [Int64: [Int]]) {
        var segments: [TrackSegment] = []
        for (number, line) in state.track.trackLines.enumerated() where line.points.count > 1 {
            let isLightRail = state.track.lightRailTrackLines.contains(number)
            for i in 1..<line.points.count {
                segments.append(TrackSegment(p: line.points[i - 1], q: line.points[i], kind: line.kind, isPlatform: false, isLightRail: isLightRail))
            }
        }
        for line in state.platforms.platformLines where line.count > 1 {
            for i in 1..<line.count { segments.append(TrackSegment(p: line[i - 1], q: line[i], kind: .surface, isPlatform: true)) }
        }
        var index: [Int64: [Int]] = [:]
        for (number, segment) in segments.enumerated() {
            let (p, q) = (segment.p, segment.q)
            for key in Self.trackCells(low: (min(p.x, q.x), min(p.z, q.z)), high: (max(p.x, q.x), max(p.z, q.z))) {
                index[key, default: []].append(number)
            }
        }
        return (segments, index)
    }

    static func trackCells(low: (x: Float, z: Float), high: (x: Float, z: Float)) -> [Int64] {
        let columns = Int((low.x / 32).rounded(.down))...Int((high.x / 32).rounded(.down))
        let rows = Int((low.z / 32).rounded(.down))...Int((high.z / 32).rounded(.down))
        return rows.flatMap { row in columns.map { junctionKey($0, row) } }
    }

    /// Where level segments `a`–`b` and `p`–`q` cross, if they do.
    static func intersection(_ a: Map3DPoint, _ b: Map3DPoint, _ p: Map3DPoint, _ q: Map3DPoint) -> Map3DPoint? {
        let r = (x: b.x - a.x, z: b.z - a.z), s = (x: q.x - p.x, z: q.z - p.z)
        let denominator = r.x * s.z - r.z * s.x
        guard abs(denominator) > 1e-6 else { return nil }
        let t = ((p.x - a.x) * s.z - (p.z - a.z) * s.x) / denominator
        let u = ((p.x - a.x) * r.z - (p.z - a.z) * r.x) / denominator
        guard t >= 0, t <= 1, u >= 0, u <= 1 else { return nil }
        return Map3DPoint(a.x + r.x * t, 0, a.z + r.z * t)
    }

    /// The least level distance between segments `a`–`b` and `p`–`q`
    /// that do not cross.
    static func distance(_ a: Map3DPoint, _ b: Map3DPoint, _ p: Map3DPoint, _ q: Map3DPoint) -> Float {
        func toSegment(_ point: Map3DPoint, _ from: Map3DPoint, _ to: Map3DPoint) -> Float {
            let dx = to.x - from.x, dz = to.z - from.z
            let length = dx * dx + dz * dz
            let t = length > 0 ? min(max(((point.x - from.x) * dx + (point.z - from.z) * dz) / length, 0), 1) : 0
            let x = from.x + dx * t - point.x, z = from.z + dz * t - point.z
            return (x * x + z * z).squareRoot()
        }
        return min(toSegment(a, p, q), toSegment(b, p, q), toSegment(p, a, b), toSegment(q, a, b))
    }

    /// Decision 263: the seeded streets between `skyline`'s lots (a map with
    /// no base map), clear of the cells in `cleared` that the track takes
    /// unless a street crosses it there, then laid as a real map's roads
    /// are, with their level crossings. Decision 659: with `laying` false,
    /// only which edges are streets (``streetEdges``), all the 2D map
    /// draws: laying them, their meshes, paint, props and traffic, was
    /// nearly all the time and the 2D map threw it away.
    mutating func addSeededStreets(_ skyline: CitySkyline, clearOf cleared: Set<Map3DScene.ChunkKey>, laying: Bool = true) {
        var built: [Map3DScene.ChunkKey: Int] = [:]
        for lot in skyline.lots(in: region) where !lot.isOpenGround {
            let cell = Map3DScene.ChunkKey(column: lot.column, row: lot.row)
            guard !cleared.contains(cell), contains(x: (Double(lot.column) + 0.5) * Double(Land.cellLength),
                                                     y: (Double(lot.row) + 0.5) * Double(Land.cellLength)) else { continue }
            built[cell] = lot.density
        }
        var roadCells = Set<Map3DScene.ChunkKey>()
        for cell in world.roads?.allCells ?? [] where !cleared.contains(Map3DScene.ChunkKey(column: cell.column, row: cell.row))
            && contains(x: (Double(cell.column) + 0.5) * Double(Land.cellLength), y: (Double(cell.row) + 0.5) * Double(Land.cellLength)) {
            roadCells.insert(Map3DScene.ChunkKey(column: cell.column, row: cell.row))
        }
        let streets = Map3DSeededStreets(built: built, roads: roadCells)
        let (segments, index) = trackSegments()
        var kept: [Map3DSeededStreets.Edge: Map3DBaseMap.RoadKind] = [:]
        var crossingsOn: [Map3DSeededStreets.Edge: Map3DLevelCrossing] = [:]
        for (edge, kind) in streets.edges.sorted(by: { $0.key < $1.key }) {
            let (a, b) = edgeEnds(edge)
            // None under a station's building, which stands first.
            guard !nearHouse(a, b, reach: Map3DSeededStreets.clearance(kind)) else { continue }
            switch trackMeeting(from: a, to: b, half: Map3DSeededStreets.clearance(kind), segments: segments, index: index) {
            case .clear: kept[edge] = kind
            case .blocked: continue
            case .crossing(let at, let way, let spread, let lightRail):
                // A lane, and half the streets, end at the railway.
                guard Map3DSeededStreets.crossesTrack(line: edge.line, horizontal: edge.horizontal),
                      let along = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized else { continue }
                kept[edge] = kind
                crossingsOn[edge] = Map3DLevelCrossing(point: at, along: along, kind: kind, trackWay: way, spread: spread, isLightRail: lightRail)
            }
        }
        // A crossing only where the street goes on both sides of it, never
        // a stub over the track.
        for edge in crossingsOn.keys.sorted() {
            let before = Map3DSeededStreets.Edge(horizontal: edge.horizontal, line: edge.line, along: edge.along - 1)
            let after = Map3DSeededStreets.Edge(horizontal: edge.horizontal, line: edge.line, along: edge.along + 1)
            if kept[before] == nil || kept[after] == nil {
                kept[edge] = nil
                crossingsOn[edge] = nil
            }
        }
        state.streets.streetEdges = kept
        guard laying else { return }
        // The level crossings first: their decks lift the traffic.
        state.streets.crossings = crossingsOn.sorted(by: { $0.key < $1.key }).map(\.value)
        // Each line's edges next to one another of one kind, one road.
        var roads: [Map3DBaseMap.Road] = []
        let regionBounds = Map3DBaseMap.Bounds(minX: (region.minX - originX) / Self.metre, minZ: (region.minY - originY) / Self.metre,
                                               maxX: (region.maxX - originX) / Self.metre, maxZ: (region.maxY - originY) / Self.metre)
        var run: [Map3DSeededStreets.Edge] = []
        func flush() {
            guard let first = run.first, let last = run.last, let kind = kept[first] else { return }
            let start = edgeEnds(first).0, end = edgeEnds(last).1
            let length = (end - start).length
            guard let along = (end - start).normalized else { return }
            // Every 16 m, and round each crossing where its deck and ramps
            // begin and end.
            var distances = Set(stride(from: Float(0), through: length, by: 16).map { $0 })
            distances.insert(length)
            for edge in run {
                guard let crossing = crossingsOn[edge] else { continue }
                let d = Map3DPoint(crossing.point.x - start.x, 0, crossing.point.z - start.z).dot(along)
                for offset in [-crossing.rampEnd, -crossing.deckHalfLength, 0, crossing.deckHalfLength, crossing.rampEnd]
                    where d + offset > 0 && d + offset < length {
                    distances.insert(d + offset)
                }
            }
            let points = distances.sorted().map { d in
                Map3DBaseMap.Point(x: Double(start.x + along.x * d), z: Double(start.z + along.z * d))
            }
            roads.append(Map3DBaseMap.Road(kind: kind, isRamp: false, points: points, bounds: regionBounds))
        }
        for edge in kept.keys.sorted() {
            if let last = run.last, last.horizontal == edge.horizontal, last.line == edge.line, last.along + 1 == edge.along, kept[last] == kept[edge] {
                run.append(edge)
            } else {
                flush()
                run = [edge]
            }
        }
        flush()
        var taken = Set<Map3DScene.ChunkKey>()
        addRoads(roads, taking: &taken)
        for index in state.streets.crossings.indices {
            state.streets.crossings[index].region = look.streets
            state.streets.crossings[index].gateFeet = addLevelCrossing(state.streets.crossings[index])
        }
        registerLevelCrossings(state.streets.crossings[...])
        addRelayBoxes(state.streets.crossings)
        addCrossingSigns(state.streets.crossings)
    }

    /// Decision 438: on a real-world map, the player's own roads, which the
    /// base map does not have, laid as the base map's minor roads
    /// (``RoadCentreLines``). ROAD-JOIN-DRAW: with the pieces the buses
    /// take from a road's end to the base map's road beside it
    /// (``BusRoads/joins(ofEnds:)``), read from `baseMap`, so the road is
    /// seen to meet the street.
    mutating func addOwnRoads(baseMap: BaseMapTiles? = nil, frame: RealWorldFrame? = nil) {
        guard let built = world.roads?.built, !built.isEmpty else { return }
        let bounds = Map3DBaseMap.Bounds(minX: (region.minX - originX) / Self.metre, minZ: (region.minY - originY) / Self.metre,
                                         maxX: (region.maxX - originX) / Self.metre, maxZ: (region.maxY - originY) / Self.metre)
        // Decision 476: each road one lane through its cells' middles,
        // its corners rounded, as the 2D map draws it.
        func scene(_ point: PlanPoint) -> Map3DBaseMap.Point {
            Map3DBaseMap.Point(x: (Double(point.x) - originX) / Self.metre, z: (Double(point.y) - originY) / Self.metre)
        }
        var lines = RoadCentreLines.lines(of: built)
        if let baseMap, let frame {
            // Only the ends a join from could reach this scene.
            let reach = BusRoadNetwork.ownJoinReach * Double(WorldCoordinate.unitsPerMetre)
            let ends = RoadCentreLines.ends(of: built).filter { end in
                Double(end.x) >= region.minX - reach && Double(end.x) <= region.maxX + reach
                    && Double(end.y) >= region.minY - reach && Double(end.y) <= region.maxY + reach
            }
            if !ends.isEmpty { lines += BusRoads(tiles: baseMap, frame: frame).joins(ofEnds: ends) }
        }
        let roads = lines.compactMap { line -> Map3DBaseMap.Road? in
            guard line.count >= 2, line.contains(where: { contains(x: Double($0.x), y: Double($0.y)) }) else { return nil }
            return Map3DBaseMap.Road(kind: .minor, isRamp: false, points: line.map(scene), bounds: bounds)
        }
        if !roads.isEmpty {
            appendOwnRoadBeds(roads)
        }
        var taken = Set<Map3DScene.ChunkKey>()
        addRoads(roads, taking: &taken)
        if !roads.isEmpty {
            addRoadBedWalls(roads)
        }
    }

    /// Whether a street from `a` to `b`, reaching `reach` either side
    /// of its middle, comes within a metre of a station's building.
    func nearHouse(_ a: Map3DPoint, _ b: Map3DPoint, reach: Float) -> Bool {
        let span = Map3DPoint(b.x - a.x, 0, b.z - a.z), steps = max(1, Int((span.length / 2).rounded(.up)))
        return state.stations.houseFootprints.contains { corners in
            let middle = corners.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * 0.25
            guard let forward = (corners[1] - corners[0]).normalized, let side = (corners[3] - corners[0]).normalized else { return false }
            let depth = (corners[1] - corners[0]).length / 2 + reach + 1, wide = (corners[3] - corners[0]).length / 2 + reach + 1
            return (0...steps).contains { step in
                let d = a + span * (Float(step) / Float(steps)) - middle
                return abs(d.dot(forward)) < depth && abs(d.dot(side)) < wide
            }
        }
    }

    /// The level ends of `edge`, in the scene, west to east or north to
    /// south.
    func edgeEnds(_ edge: Map3DSeededStreets.Edge) -> (Map3DPoint, Map3DPoint) {
        if edge.horizontal {
            let z = Float(gridLine(edge.line, origin: originY))
            return (Map3DPoint(Float(gridLine(edge.along, origin: originX)), 0, z), Map3DPoint(Float(gridLine(edge.along + 1, origin: originX)), 0, z))
        }
        let x = Float(gridLine(edge.line, origin: originX))
        return (Map3DPoint(x, 0, Float(gridLine(edge.along, origin: originY))), Map3DPoint(x, 0, Float(gridLine(edge.along + 1, origin: originY))))
    }

    /// A level crossing's deck over the rails and its two ramps (at every
    /// distance, as the road is), and near, its stop lines and barriers.
    /// Decision 941: where the barriers' posts stand, for their booms.
    /// Decision 1901: no barriers over a light rail's track, so none
    /// stand; and no deck where its rails lie in the street.
    @discardableResult
    mutating func addLevelCrossing(_ crossing: Map3DLevelCrossing) -> [(end: Float, foot: Map3DPoint)] {
        let along = crossing.along, across = Map3DPoint(-along.z, 0, along.x)
        let half = crossing.halfWidth, top = crossing.deckTop
        let road = Map3DPalette.road(crossing.kind)
        // Decision 941: the deck the road's own surface, as the reference
        // lays it (`level-crossing.js`), with a rubber panel over each
        // track, the light grey of Taiwan's crossings.
        let deck = road
        let middle = Map3DPoint(crossing.point.x, 0, crossing.point.z)
        let base = Map3DPoint(middle.x, roadGround(at: Map3DBaseMap.Point(x: Double(middle.x), z: Double(middle.z)), onDeck: false), middle.z)
        var corners: [[Map3DPoint]] = []
        for end: Float in [-1, 1] {
            let near = middle + along * (end * crossing.deckHalfLength), far = middle + along * (end * crossing.rampEnd)
            let farY = roadGround(at: Map3DBaseMap.Point(x: Double(far.x), z: Double(far.z)), onDeck: false) + Self.lift(of: crossing.kind)
            corners.append([near + across * half + Map3DPoint(0, top, 0), near - across * half + Map3DPoint(0, top, 0),
                            far - across * half + Map3DPoint(0, farY, 0), far + across * half + Map3DPoint(0, farY, 0)])
        }
        let saved = target
        target = .base
        if !crossing.isFlush {
            mesh(at: base) { mesh in
                let deckCorners = [-1, 1].flatMap { (end: Float) in
                    [middle + along * (end * crossing.deckHalfLength) + across * (end * half), middle + along * (end * crossing.deckHalfLength) - across * (end * half)]
                }.map { Map3DPoint($0.x, top, $0.z) }
                let up = (deckCorners[1] - deckCorners[0]).cross(deckCorners[3] - deckCorners[0]).y > 0
                mesh.addFacet(up ? deckCorners : deckCorners.reversed(), color: deck)
                for panel in Map3DLevelCrossingDeck.panels(crossing) {
                    mesh.addFacet(Map3DLevelCrossingDeck.raised(panel, lift: Map3DLevelCrossingDeck.panelLift) { _, _ in top }, color: Self.crossingDeck)
                }
                for ramp in corners {
                    // Facing up whichever way the end lies.
                    let up = (ramp[1] - ramp[0]).cross(ramp[3] - ramp[0]).y > 0
                    mesh.addFacet(up ? ramp : ramp.reversed(), color: road)
                }
            }
        }
        target = .near
        var feet: [Float: Map3DPoint] = [:]
        var gates: [(end: Float, foot: Map3DPoint)] = []
        for end: Float in [-1, 1] where crossing.isGated {
            // Decision 267: 3.8 m from the track's middle across the track
            // (clear of its bed at any angle), at the carriageway's edge on
            // the right of the way in; on the deck or its ramp where it
            // reaches there.
            let foot = crossing.spot(end: end, fromTrack: Map3DLevelCrossing.barrier, fromMiddle: -end * (crossing.kind.width(ramp: false) / 2 + 0.6))
            let ground = roadGround(at: Map3DBaseMap.Point(x: Double(foot.x), z: Double(foot.z)), onDeck: false) + Self.sidewalkLift
            let stand = Map3DPoint(foot.x, ground + crossing.rise(x: foot.x, z: foot.z, road: ground), foot.z)
            // Decision 929: the studio's warning post, its lamps towards the
            // way in; decision 263's boxes below if there is no model.
            if addCrossingPost(at: stand, reach: across * end) {
                gates.append((end, stand))
            } else {
                feet[end] = stand
            }
        }
        // Decision 941: the yellow cross-hatching on the deck and its
        // ramps, from barrier to barrier, on the road's surface; decision
        // 1960: in Taiwan.
        let roadLift = Self.lift(of: crossing.kind)
        let isPainted = crossing.isGated || crossing.isLightRail
        let surface: [[Map3DPoint]] = (crossing.isHatched ? Map3DLevelCrossingDeck.hatch(crossing) : []).map { piece in
            Map3DLevelCrossingDeck.raised(piece, lift: Map3DLevelCrossingDeck.paintLift) { x, z in
                let road = roadGround(at: Map3DBaseMap.Point(x: Double(x), z: Double(z)), onDeck: false) + roadLift
                // Decision 1901: on the wider street the rails lie in,
                // where that is the higher.
                if crossing.isFlush { return max(road, streetFlushTop(at: Map3DBaseMap.Point(x: Double(x), z: Double(z)), near: crossing.point.y) ?? road) }
                return road + crossing.rise(x: x, z: z, road: road)
            }
        }
        // Decision 1901: no stop line of its own in the middle of the
        // street a tram runs along, whose junction has its own.
        let stopEnds = [Float(-1), 1].filter { end in
            guard isPainted else { return false }
            let line = middle + along * (end * (crossing.rampEnd + 1))
            return !crossing.isLightRail || !isInCrossStreet(Map3DBaseMap.Point(x: Double(line.x), z: Double(line.z)), along: along)
        }
        mesh(at: base) { mesh in
            for piece in surface { mesh.addFacet(piece, color: Map3DPalette.crossingHatch) }
            for end: Float in [-1, 1] {
                // A stop line across the way in, on the driver's right.
                let line = middle + along * (end * (crossing.rampEnd + 1))
                let lineY = Map3DPoint(0, base.y + Self.centreLineLift, 0)
                if stopEnds.contains(end) {
                    mesh.addBox(base: line + across * (-end * crossing.kind.width(ramp: false) / 4) + lineY, forward: along, length: 0.4,
                                width: crossing.kind.width(ramp: false) / 2, height: 0.02, top: Self.stopWhite, side: Self.stopWhite)
                }
                // A barrier on that side: a striped post and its boom,
                // raised, where no model of one stands.
                guard let ground = feet[end] else { continue }
                mesh.addBox(base: ground, forward: along, length: 0.3, width: 0.3, height: 1.2, top: Self.barrierBlack, side: Self.barrierYellow)
                for segment in 0..<4 {
                    mesh.addBox(base: ground + Map3DPoint(0, 1.2 + Float(segment), 0), forward: along, length: 0.12, width: 0.12, height: 1,
                                top: Self.stopWhite, side: segment.isMultiple(of: 2) ? Self.barrierRed : Self.stopWhite)
                }
                // The warning lights' post beside it, its two lamps red.
                let post = ground + along * (end * 0.8)
                mesh.addBox(base: post, forward: along, length: 0.14, width: 0.14, height: 3, top: Self.barrierBlack, side: Self.barrierBlack)
                mesh.addBox(base: post + Map3DPoint(0, 2.6, 0), forward: along, length: 0.25, width: 0.9, height: 0.3, top: Self.barrierBlack,
                            side: Self.barrierRed)
            }
        }
        target = saved
        return gates
    }

    /// Decision 1901: whether level point `p` lies in the lanes of a road
    /// on the ground that runs across `along` rather than along it.
    private func isInCrossStreet(_ p: Map3DBaseMap.Point, along: Map3DPoint) -> Bool {
        (state.roadBed.cells[Map3DRoadBed.key(p.x, p.z)] ?? []).contains { number, segment in
            let piece = state.roadBed.pieces[number]
            guard !piece.onBridge else { return false }
            let a = piece.points[segment - 1], b = piece.points[segment]
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 0.01, abs(dx * Double(along.x) + dz * Double(along.z)) / length < Self.streetRailCosine else { return false }
            return Map3DRoadBridges.nearest(p, a, b).distance <= piece.lanes
        }
    }

    static let stopWhite = Map3DColor.rgb(0xF4F4F0)
    static let crossingDeck = Map3DColor.rgb(0xB4B8C2)
    static let barrierYellow = Map3DColor.rgb(0xF2C94C)
    static let barrierBlack = Map3DColor.rgb(0x2B2E34)
    static let barrierRed = Map3DColor.rgb(0xD9473F)
}
