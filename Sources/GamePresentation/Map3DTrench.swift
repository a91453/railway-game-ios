import GameCore

// Decision 375: the trench of track that runs below the drawn ground.
//
// The ground is drawn on the 64 m grid (``Map3DScene/Builder/drawnGround``),
// the track at its own height. Where that is under the ground (a cutting,
// a portal's approach, and surface track a little under the 64 m
// triangles), the ground, the base map's land and its roads lay over the
// bed, and the cab (84.1, the high-speed demo) saw a road and a white
// plane run into the hills instead of the rails. Each such stretch has a
// trench now: a floor beside the bed and grass slopes 1 : 1 or urban
// retaining walls up to the ground, cut out of everything laid on it. A road
// across a trench deep enough for a train stays as a bridge over it.
//
// The cut is the reference's (`Railway/taiwan-rail-reference-clean/source/rail-3d/integration/portal-clearance.js`,
// `outsidePortalClearance`): a polygon less convex corridors along the
// track's samples, each corridor's sides in turn keeping what lies outside
// them; here level, as the ground lies on its 64 m triangles. Its terrain
// is a fine mesh lowered along the track (`Railway/city_world_reference`'s
// `carve`), which a 64 m grid cannot follow, so the trench's slopes are
// drawn as faces of their own (gap: no reference draws them). The 1 : 1
// slope is the embankment's (``Map3DScene/Builder/addTrackPiece(_:kind:)``)
// and the tunnel's bank's.

/// Decision 375: the trenches of the whole network's track, laid out as a
/// scene lays them (``Map3DTrackCover``, so a chunk built apart cuts the
/// same ground).
struct Map3DTrenches: Sendable {
    /// One cross-section of a trench, at a sample of the track's centre
    /// line.
    struct Section: Sendable {
        enum Profile: Sendable, Equatable {
            case sloped
            case walled
        }

        /// The rails' middle (``Map3DScene/railLift`` over the track).
        let rail: Map3DPoint
        /// Level, a metre long, to the track's right.
        let across: Map3DPoint
        /// How far the floor reaches each side (against ``across``, then
        /// along it), metres.
        let floor: (minus: Float, plus: Float)
        /// The cut reaches the outside of the slope or wall, with a
        /// small overlap where two floors meet.
        let rim: (minus: Float, plus: Float)
        /// Decision 1429: only open rail cuttings opt into retaining walls.
        var profile: Profile = .sloped
        /// Decision 1196: whether this trench section belongs to an embedded
        /// track (suppressed wherever the track flushes onto a road).
        var isEmbedded: Bool = false
        /// Whether this section shares its trench edge with a neighboring track
        /// on each side (no embankment slope wall drawn there).
        var shared: (minus: Bool, plus: Bool) = (false, false)

        /// The floor's height: a little under the bed's top, so its sides
        /// show.
        var floorHeight: Float { rail.y - Map3DScene.Builder.bedDrop - Map3DTrenches.floorDrop }

        func edge(_ side: Float, _ reach: Float) -> Map3DPoint { rail + across * (side * reach) }
    }

    /// Decision 2348: a piece's floor, from the height at one end of it to
    /// that at the other; level where the two are the same place.
    struct Floor: Sendable {
        var from: Map3DPoint
        var to: Map3DPoint

        func height(x: Float, z: Float) -> Float {
            let way = to - from, length = way.x * way.x + way.z * way.z
            guard length > 0 else { return from.y }
            return from.y + way.y * min(max(((x - from.x) * way.x + (z - from.z) * way.z) / length, 0), 1)
        }
    }

    /// The runs of sections, each along one stretch of track.
    let runs: [[Section]]
    /// Where each run opens into a tunnel: at its first section, at its
    /// last; the trench's end there is closed round the portal.
    let portalEnds: [(first: Bool, last: Bool)]
    /// Decision 672: tunnel bore bank cuts (preserved when filtering runs).
    let bores: [[Section]]
    /// The corridors cut out of the ground: one convex piece between each
    /// two sections of a run, level, in scene metres, with the floor's
    /// height along it.
    let pieces: [(ring: [Map3DBaseMap.Point], floor: Float, along: Map3DPoint)]
    /// Decision 2348: each piece's floor along it (``pieces``' is the middle
    /// of its two ends).
    let floors: [Floor]
    /// Decision 2348: which of the ``pieces`` are the ``bores``'.
    let borePieces: Range<Int>
    /// The pieces by the ``Map3DTrackCover/cell`` squares their boxes touch.
    let cells: [Map3DScene.ChunkKey: [Int]]

    /// None.
    init() {
        runs = []
        portalEnds = []
        bores = []
        pieces = []
        floors = []
        borePieces = 0..<0
        cells = [:]
    }

    /// The floor's reach from the rails' middle (the bed's foot, 2.3 m,
    /// and a drain) and how far under the bed's top it lies, metres.
    static let floorReach: Float = 2.9
    static let floorDrop: Float = 0.3
    /// Width of the concrete coping outside the clear floor, metres.
    static let wallThickness: Float = 0.4
    /// Height plan, phase 3 (the audit of 2026-11-29: 14 stations'
    /// platforms under the ground beside them or cut into by the
    /// trench's slope, which rose from 2.9 m out while a side platform
    /// reaches 4.8 m, the High Speed Rail's 4.96 m): the floor's reach
    /// beside a platform, on a side whose ground would lie over it
    /// (``buriesPlatform(ground:rail:)``): the platform's outer edge and
    /// a drain behind it.
    static let platformReach: Float = 5.4
    /// How far along the track past a platform's end its trench stays
    /// that wide, metres, and then to the next sample of the track
    /// (``besidePlatform(_:platforms:)``).
    static let platformMargin: Float = 9
    /// Where across the track the ground is read for a platform's sake,
    /// metres from the rails' middle: its strip's two edges and its
    /// middle.
    static let platformStrip: [Float] = [floorReach, (floorReach + platformReach) / 2, platformReach]
    /// How far under a platform's top the ground beside may stand before
    /// the platform is cut into it, metres: lower ground only banks up
    /// against the platform's wall.
    static let platformBury: Float = 0.3

    /// Phase 3: whether ground at `ground` beside rails at `rail` would
    /// lie over a platform there (`top` metres over the rails;
    /// ``Map3DScene/Builder/platformHeight`` unless lowered for a tram
    /// stop or guideway).
    static func buriesPlatform(ground: Float, rail: Float, top: Float = Map3DScene.Builder.platformHeight) -> Bool {
        ground > rail + top - platformBury
    }
    /// How far apart two trenches' tracks may run and share one floor.
    static let shared: Float = 15
    /// Track whose bed's top lies less than this over the drawn ground is
    /// in a trench: the base map's land and roads lie up to 0.42 m over it.
    static let clearance: Float = 0.45
    /// A road across a trench this deep (the bed's top to the ground) is a
    /// bridge over it: a train and its overhead line under its deck.
    static let bridgeDepth: Float = 6.5

    /// `bores`: decision 672's runs along tunnels whose bank the ground is
    /// cut away round, cut as the trenches are but not drawn (the bank is
    /// the bore's, ``Map3DScene/Builder/addBore(_:into:)``).
    init(runs: [[Section]], portalEnds: [(first: Bool, last: Bool)], bores: [[Section]] = []) {
        self.runs = runs
        self.portalEnds = portalEnds
        self.bores = bores
        var pieces: [(ring: [Map3DBaseMap.Point], floor: Float, along: Map3DPoint)] = []
        var floors: [Floor] = [], firstBore: Int?
        for (index, run) in (runs + bores).enumerated() {
            if index == runs.count { firstBore = pieces.count }
            for (a, b) in zip(run, run.dropFirst()) {
                let corners = [a.edge(-1, a.rim.minus), b.edge(-1, b.rim.minus), b.edge(1, b.rim.plus), a.edge(1, a.rim.plus)]
                let ring = Self.hull(corners.map { Map3DBaseMap.Point(x: Double($0.x), z: Double($0.z)) })
                guard ring.count >= 3, let along = Map3DPoint(b.rail.x - a.rail.x, 0, b.rail.z - a.rail.z).normalized else { continue }
                pieces.append((ring, (a.floorHeight + b.floorHeight) / 2, along))
                floors.append(Floor(from: Map3DPoint(a.rail.x, a.floorHeight, a.rail.z), to: Map3DPoint(b.rail.x, b.floorHeight, b.rail.z)))
            }
        }
        borePieces = (firstBore ?? pieces.count)..<pieces.count
        // Where one run ends at another's end (spans meet at a node), their
        // end lines cross at the rails and leave a wedge open between them
        // on a bend: a piece of both lines closes it.
        var ends: [Map3DScene.ChunkKey: [(section: Section, along: Map3DPoint)]] = [:]
        for run in runs where run.count >= 2 {
            for (end, next) in [(run[0], run[1]), (run[run.count - 1], run[run.count - 2])] {
                guard let along = Map3DPoint(end.rail.x - next.rail.x, 0, end.rail.z - next.rail.z).normalized else { continue }
                let key = Map3DScene.ChunkKey(column: Int((end.rail.x * 10).rounded()), row: Int((end.rail.z * 10).rounded()))
                for other in ends[key] ?? [] {
                    let corners = [end.edge(-1, end.rim.minus), end.edge(1, end.rim.plus), other.section.edge(-1, other.section.rim.minus),
                                   other.section.edge(1, other.section.rim.plus)]
                    let ring = Self.hull(corners.map { Map3DBaseMap.Point(x: Double($0.x), z: Double($0.z)) })
                    guard ring.count >= 3 else { continue }
                    pieces.append((ring, (end.floorHeight + other.section.floorHeight) / 2, along))
                    let low = Map3DPoint(end.rail.x, min(end.floorHeight, other.section.floorHeight), end.rail.z)
                    floors.append(Floor(from: low, to: low))
                }
                ends[key, default: []].append((end, along))
            }
        }
        var cells: [Map3DScene.ChunkKey: [Int]] = [:]
        for (index, piece) in pieces.enumerated() {
            let xs = piece.ring.map(\.x), zs = piece.ring.map(\.z)
            let low = Map3DTrackCover.key(x: Float(xs.min()!), z: Float(zs.min()!)), high = Map3DTrackCover.key(x: Float(xs.max()!), z: Float(zs.max()!))
            for row in low.row...high.row {
                for column in low.column...high.column { cells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(index) }
            }
        }
        self.pieces = pieces
        self.floors = floors
        self.cells = cells
    }

    /// Decision 1241: ground cutout openings (for example, open-stair
    /// underground station exits) punched out of terrain and base-map streets.
    /// Decision 2348: `lowFloors`, the lowest thing drawn in each, where that
    /// is not its floor.
    init(cutouts: [(ring: [Map3DBaseMap.Point], floor: Float, along: Map3DPoint)], lowFloors lowest: [Float]? = nil) {
        runs = []
        portalEnds = []
        bores = []
        var pieces: [(ring: [Map3DBaseMap.Point], floor: Float, along: Map3DPoint)] = []
        var cells: [Map3DScene.ChunkKey: [Int]] = [:]
        var floors: [Floor] = []
        for (at, cutout) in cutouts.enumerated() {
            let ring = Self.hull(cutout.ring)
            guard ring.count >= 3 else { continue }
            let xs = ring.map(\.x), zs = ring.map(\.z)
            let index = pieces.count
            pieces.append((ring, cutout.floor, cutout.along))
            let level = Map3DPoint(0, lowest?[at] ?? cutout.floor, 0)
            floors.append(Floor(from: level, to: level))
            let low = Map3DTrackCover.key(x: Float(xs.min()!), z: Float(zs.min()!))
            let high = Map3DTrackCover.key(x: Float(xs.max()!), z: Float(zs.max()!))
            for row in low.row...high.row {
                for column in low.column...high.column {
                    cells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(index)
                }
            }
        }
        self.pieces = pieces
        self.floors = floors
        borePieces = 0..<0
        self.cells = cells
    }

    var isEmpty: Bool { pieces.isEmpty }

    /// Decision 1196: removes embedded-track trench sections where `drop` holds
    /// (typically where the embedded track flushes onto a road carriageway),
    /// keeping non-embedded trenches, off-road embedded cuttings, and tunnel bores.
    func withoutEmbedded(_ drop: (Map3DPoint) -> Bool) -> Map3DTrenches {
        guard runs.contains(where: { $0.first?.isEmbedded == true }) else { return self }
        var keptRuns: [[Section]] = []
        var keptEnds: [(first: Bool, last: Bool)] = []
        var changed = false
        for (run, ends) in zip(runs, portalEnds) {
            guard run.first?.isEmbedded == true else {
                keptRuns.append(run)
                keptEnds.append(ends)
                continue
            }
            var current: [Section] = []
            var startedAtZero = true
            for (index, section) in run.enumerated() {
                if drop(section.rail) {
                    changed = true
                    if current.count >= 2 {
                        keptRuns.append(current)
                        keptEnds.append((startedAtZero && ends.first, false))
                    }
                    current = []
                    startedAtZero = false
                } else {
                    if current.isEmpty { startedAtZero = index == 0 }
                    current.append(section)
                }
            }
            if current.count >= 2 {
                keptRuns.append(current)
                keptEnds.append((startedAtZero && ends.first, ends.last))
            }
        }
        return changed ? Map3DTrenches(runs: keptRuns, portalEnds: keptEnds, bores: bores) : self
    }

    /// Height plan, phase 3: which samples of `line` (a stretch of track)
    /// run beside one of `platforms` (the centre lines of the platforms
    /// on its edge) or within ``platformMargin`` of its end, seen from
    /// above, and the sample before and after those: a trench cut for a
    /// platform closes beyond the platform's end, not along it.
    static func besidePlatform(_ line: [Map3DPoint], platforms: [[Map3DPoint]]) -> [Bool] {
        guard !platforms.isEmpty else { return Array(repeating: false, count: line.count) }
        let near = line.map { point in
            let p = Map3DBaseMap.Point(x: Double(point.x), z: Double(point.z))
            return platforms.contains { platform in
                zip(platform, platform.dropFirst()).contains { a, b in
                    Map3DRoadBridges.nearest(p, Map3DBaseMap.Point(x: Double(a.x), z: Double(a.z)), Map3DBaseMap.Point(x: Double(b.x), z: Double(b.z)))
                        .distance <= Double(platformMargin)
                }
            }
        }
        return line.indices.map { index in (max(0, index - 1)...min(line.count - 1, index + 1)).contains { near[$0] } }
    }

    /// The pieces whose boxes may meet the box from (`minX`, `minZ`) to
    /// (`maxX`, `maxZ`), in order.
    func pieces(minX: Double, minZ: Double, maxX: Double, maxZ: Double) -> [Int] {
        guard !cells.isEmpty else { return [] }
        let low = Map3DTrackCover.key(x: Float(minX), z: Float(minZ)), high = Map3DTrackCover.key(x: Float(maxX), z: Float(maxZ))
        var found = Set<Int>()
        for row in low.row...high.row {
            for column in low.column...high.column { found.formUnion(cells[Map3DScene.ChunkKey(column: column, row: row)] ?? []) }
        }
        return found.sorted()
    }

    /// Decision 2608: whether ``pieces(minX:minZ:maxX:maxZ:)`` would find any,
    /// without listing them.
    func hasPiece(minX: Double, minZ: Double, maxX: Double, maxZ: Double) -> Bool {
        guard !cells.isEmpty else { return false }
        let low = Map3DTrackCover.key(x: Float(minX), z: Float(minZ)), high = Map3DTrackCover.key(x: Float(maxX), z: Float(maxZ))
        for row in low.row...high.row {
            for column in low.column...high.column {
                if let found = cells[Map3DScene.ChunkKey(column: column, row: row)], !found.isEmpty { return true }
            }
        }
        return false
    }

    /// The piece holding level point `p`, if one does (preferring the lowest
    /// floor where adjacent trench pieces overlap).
    func piece(at p: Map3DBaseMap.Point) -> Int? {
        pieces(minX: p.x, minZ: p.z, maxX: p.x, maxZ: p.z)
            .filter { Self.holds(pieces[$0].ring, p) }
            .min { pieces[$0].floor < pieces[$1].floor }
    }

    /// Whether convex `ring` (counter-clockwise, x east and z south) holds
    /// `p`.
    static func holds(_ ring: [Map3DBaseMap.Point], _ p: Map3DBaseMap.Point) -> Bool {
        guard var a = ring.last else { return true }
        for b in ring {
            if (b.x - a.x) * (p.z - a.z) - (b.z - a.z) * (p.x - a.x) < -1e-9 { return false }
            a = b
        }
        return true
    }

    /// How far `p` is inside the edge from `a` to `b` of a ring turning as
    /// ``hull(_:)``'s do (less than 0 outside it).
    static func inside(_ a: Map3DBaseMap.Point, _ b: Map3DBaseMap.Point) -> (Map3DBaseMap.Point) -> Double {
        { p in (b.x - a.x) * (p.z - a.z) - (b.z - a.z) * (p.x - a.x) }
    }

    /// The convex hull of `points`, turning one way (Andrew's monotone
    /// chain).
    static func hull(_ points: [Map3DBaseMap.Point]) -> [Map3DBaseMap.Point] {
        let sorted = points.sorted { $0.x != $1.x ? $0.x < $1.x : $0.z < $1.z }
        guard sorted.count >= 3 else { return sorted }
        func turn(_ o: Map3DBaseMap.Point, _ a: Map3DBaseMap.Point, _ b: Map3DBaseMap.Point) -> Double {
            (a.x - o.x) * (b.z - o.z) - (a.z - o.z) * (b.x - o.x)
        }
        var lower: [Map3DBaseMap.Point] = [], upper: [Map3DBaseMap.Point] = []
        for p in sorted {
            while lower.count >= 2, turn(lower[lower.count - 2], lower[lower.count - 1], p) <= 1e-9 { lower.removeLast() }
            lower.append(p)
        }
        for p in sorted.reversed() {
            while upper.count >= 2, turn(upper[upper.count - 2], upper[upper.count - 1], p) <= 1e-9 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    /// `polygon` (convex) less the pieces `near`: convex pieces of it, `nil`
    /// when none of them meets it.
    func cut(_ polygon: [Map3DBaseMap.Point], by near: [Int]) -> [[Map3DBaseMap.Point]]? {
        var parts = [polygon]
        var touched = false
        for index in near {
            let ring = pieces[index].ring
            var next: [[Map3DBaseMap.Point]] = []
            for part in parts {
                // Each side of the piece in turn: what lies outside it is
                // kept, the rest goes on to the next side; what is left
                // at the end is in the piece.
                var rest = part
                var outside: [[Map3DBaseMap.Point]] = []
                for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                    let keep = Self.inside(a, b)
                    let out = Map3DScene.Builder.clip(rest, { -keep($0) })
                    if out.count >= 3, abs(Map3DScene.Builder.area(out)) > 1e-4 { outside.append(out) }
                    rest = Map3DScene.Builder.clip(rest, keep)
                    if rest.count < 3 || abs(Map3DScene.Builder.area(rest)) <= 1e-4 { break }
                }
                if rest.count >= 3, abs(Map3DScene.Builder.area(rest)) > 1e-4 {
                    touched = true
                    next += outside
                } else {
                    next.append(part)
                }
            }
            parts = next
        }
        return touched ? parts : nil
    }
}

extension Map3DTrackCover {
    /// Decision 1429: one urban core in the scene's metres: its middle and
    /// how far round it a rail cutting stands between retaining walls.
    private struct UrbanCore {
        let centre: Map3DPoint
        let radius: Float
    }

    /// Decisions 1429 and 2422: the approximate urban cores of a street
    /// region's maps, each as latitude, longitude and radius in metres.
    /// Hong Kong's is round West Kowloon. Japan's hold both its maps: Osaka,
    /// Kyoto and Sannomiya, then Hakata and Kokura. Taiwan's are Taipei,
    /// Banqiao, Nangang to Xizhi, Taichung and Kaohsiung. The radii of
    /// decision 2422's seven follow the tunnel mouths in the city and stop
    /// short of the hills.
    static func urbanPlaces(_ streets: Map3DStreetRegion) -> [(Double, Double, Float)] {
        switch streets {
        case .hongKong:
            [(22.3037, 114.1650, 8_000)]
        case .japan:
            [(34.7027, 135.4970, 8_000), (34.9858, 135.7587, 8_000), (34.6946, 135.1953, 8_000),
             (33.5895973, 130.4203736, 8_000), (33.8869182, 130.8832203, 3_000)]
        case .taiwan:
            [(25.0478, 121.5170, 7_000), (25.0143, 121.4637, 2_500), (25.0550, 121.6346, 800),
             (24.13732601, 120.68671829, 4_000), (22.639446, 120.302565, 7_000)]
        case .finland:
            []
        }
    }

    /// ``urbanPlaces(_:)`` in the scene: projected once for the network,
    /// independent of the tiles a chunk has loaded. None on a map with no
    /// place on the Earth.
    private static func urbanCentres(_ builder: Map3DScene.Builder) -> [UrbanCore] {
        guard let frame = RealWorldFrame(world: builder.world) else { return [] }
        return urbanPlaces(builder.look.streets).map { latitude, longitude, radius in
            let p = frame.worldPosition(latitude: latitude, longitude: longitude)
            return UrbanCore(centre: builder.point(x: p.x, y: p.y, height: 0), radius: radius)
        }
    }

    /// Decision 375: the sections of `line` (a stretch of track at the
    /// rails' height, `grounds` the drawn ground under it) that run in a
    /// trench, in runs; each run one section wider each way, where the
    /// trench comes up to the ground.
    static func trenchRuns(_ line: [Map3DPoint], grounds: [Float]) -> [ClosedRange<Int>] {
        let low = line.indices.map { line[$0].y - Map3DScene.Builder.bedDrop < grounds[$0] + Map3DTrenches.clearance }
        var runs: [ClosedRange<Int>] = []
        var index = 0
        while index < line.count {
            guard low[index] else { index += 1; continue }
            var end = index
            while end + 1 < line.count, low[end + 1] { end += 1 }
            runs.append(max(0, index - 1)...min(line.count - 1, end + 1))
            index = end + 1
        }
        return runs
    }

    /// Decision 375: `lines`' trenches, `builder`'s drawn ground round
    /// them: each section's floor and rim, the floor shared halfway to a
    /// trench beside. Height plan, phase 3: `platform`, the sides of each
    /// sample of a line where a platform would lie under the ground
    /// (``Map3DTrenches/buriesPlatform(ground:rail:)``), where the floor
    /// reaches ``Map3DTrenches/platformReach`` on the sides marked.
    static func trenches(_ lines: [(line: [Map3DPoint], runs: [ClosedRange<Int>], opens: (first: Bool, last: Bool), platform: [(minus: Bool, plus: Bool)], isEmbedded: Bool)],
                         bores: [[Map3DTrenches.Section]] = [], builder: inout Map3DScene.Builder) -> Map3DTrenches {
        // Every trench's centre line, to find one beside.
        var segments: [(a: Map3DPoint, b: Map3DPoint)] = []
        var cells: [Map3DScene.ChunkKey: [Int]] = [:]
        for (line, runs, _, _, _) in lines {
            for run in runs {
                for index in run.dropFirst() {
                    let a = line[index - 1], b = line[index]
                    let low = key(x: min(a.x, b.x) - Map3DTrenches.shared, z: min(a.z, b.z) - Map3DTrenches.shared)
                    let high = key(x: max(a.x, b.x) + Map3DTrenches.shared, z: max(a.z, b.z) + Map3DTrenches.shared)
                    for row in low.row...high.row {
                        for column in low.column...high.column { cells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(segments.count) }
                    }
                    segments.append((a, b))
                }
            }
        }
        func beside(_ point: Map3DPoint, across: Map3DPoint) -> (minus: Float?, plus: Float?) {
            var minus: Float?, plus: Float?
            for index in Set(cells[key(x: point.x, z: point.z)] ?? []) {
                let (a, b) = segments[index]
                let along = Map3DPoint(b.x - a.x, 0, b.z - a.z)
                let squared = along.dot(along)
                guard squared > 0 else { continue }
                let share = min(max(Map3DPoint(point.x - a.x, 0, point.z - a.z).dot(along) / squared, 0), 1)
                let on = a + (b - a) * share
                guard abs(point.y - on.y) <= rise else { continue }
                let gap = Map3DPoint(on.x - point.x, 0, on.z - point.z)
                let distance = gap.length, sideways = gap.dot(across)
                guard distance > reach, distance <= Map3DTrenches.shared, abs(sideways) >= distance * 0.9 else { continue }
                let span = distance * distance / abs(sideways)
                if sideways > 0 { plus = min(plus ?? span, span) } else { minus = min(minus ?? span, span) }
            }
            return (minus, plus)
        }
        var runs: [[Map3DTrenches.Section]] = []
        var portalEnds: [(first: Bool, last: Bool)] = []
        let centres = urbanCentres(builder)
        for (line, lineRuns, opens, platform, isEmbedded) in lines {
            let across = Map3DMesh.acrossDirections(line)
            // Phase 3: where the track itself lies in the ground (as
            // `trenchRuns` reads it); elsewhere in a run, but for the
            // sample each side of that, only a platform's side is cut.
            let own: [Bool] = platform.contains { $0.minus || $0.plus }
                ? line.map { $0.y - Map3DScene.Builder.bedDrop < builder.drawnGround(x: $0.x, z: $0.z) + Map3DTrenches.clearance }
                : []
            for run in lineRuns {
                var sections: [Map3DTrenches.Section] = []
                for index in run {
                    let rail = line[index], side = beside(rail, across: across[index])
                    // Decision 2422: a tram's track in the street, a hand's
                    // breadth deep, keeps its banks.
                    let urban = !isEmbedded && centres.contains { centre in
                        let dx = rail.x - centre.centre.x, dz = rail.z - centre.centre.z
                        return dx * dx + dz * dz <= centre.radius * centre.radius
                    }
                    let floorHeight = rail.y - Map3DScene.Builder.bedDrop - Map3DTrenches.floorDrop
                    let forPlatform = !own.isEmpty && !(max(0, index - 1)...min(line.count - 1, index + 1)).contains { own[$0] }
                    func ground(_ sign: Float, _ reach: Float) -> Float {
                        let edge = rail + across[index] * (sign * reach)
                        return builder.drawnGround(x: edge.x, z: edge.z)
                    }
                    func reach(_ sign: Float, _ shared: Float?) -> (floor: Float, rim: Float) {
                        // Phase 3: beside a platform, on a side whose
                        // ground would lie over it, wide enough for the
                        // platform; elsewhere as any trench (the
                        // platform's own walls reach the ground there),
                        // and no trench at all on the other side of track
                        // that is cut only for its platform (a hillside:
                        // the ground there falls away under the floor).
                        let wide = sign < 0 ? platform[index].minus : platform[index].plus
                        if forPlatform, !wide { return (0, 0) }
                        if let shared {
                            let floor = shared / 2
                            // Keep a small overlap in the ground cutout (`rim`) past
                            // the midline so curved chords and constant-width
                            // platform edges do not drop into an uncut terrain sliver.
                            return (floor, min(floor + 0.5, shared))
                        }
                        let floor = wide ? Map3DTrenches.platformReach : Map3DTrenches.floorReach
                        if urban {
                            // Taper the coping where the floor emerges.
                            let depth = max(0, ground(sign, floor) - floorHeight)
                            return (floor, floor + min(depth, Map3DTrenches.wallThickness))
                        }
                        // Out 1 : 1 to the ground at the rim: twice, from
                        // the ground at the floor's edge and then at the
                        // rim that gives.
                        var rim = floor
                        for _ in 0..<2 { rim = floor + max(0, ground(sign, rim) - floorHeight) }
                        return (floor, rim)
                    }
                    let minus = reach(-1, side.minus), plus = reach(1, side.plus)
                    let sharedMinus = side.minus != nil && (!forPlatform || platform[index].minus)
                    let sharedPlus = side.plus != nil && (!forPlatform || platform[index].plus)
                    sections.append(.init(rail: rail, across: across[index], floor: (minus.floor, plus.floor), rim: (minus.rim, plus.rim),
                                          profile: urban ? .walled : .sloped, isEmbedded: isEmbedded, shared: (sharedMinus, sharedPlus)))
                }
                runs.append(sections)
                portalEnds.append((opens.first && run.lowerBound == 0, opens.last && run.upperBound == line.count - 1))
            }
        }
        return Map3DTrenches(runs: runs, portalEnds: portalEnds, bores: bores)
    }
}

extension Map3DScene.Builder {
    // MARK: Cutting what lies on the ground

    /// Decision 375: `polygon` (convex, level) less the trenches: convex
    /// pieces of it, or `nil` when no trench meets it.
    /// Decision 834: and less the motorways' cuttings, unless not
    /// `roadCuts` (a motorway's own lanes, which lie in them).
    func outsideTrenches(_ polygon: [Map3DBaseMap.Point], roadCuts: Bool = true, roadBedCuts: Bool = true) -> [[Map3DBaseMap.Point]]? {
        var parts: [[Map3DBaseMap.Point]]?
        var list = [trackCover.trenches]
        if roadCuts { list.append(state.roadGrade.cuts) }
        if roadBedCuts { list.append(state.roadBed.cuts) }
        if !state.underground.exitCuts.isEmpty { list.append(state.underground.exitCuts) }
        if !state.terraces.cuts.isEmpty { list.append(state.terraces.cuts) }
        for trenches in list where !trenches.isEmpty {
            var next: [[Map3DBaseMap.Point]] = [], touched = false
            for part in parts ?? [polygon] {
                guard let first = part.first else { continue }
                var box = (minX: first.x, minZ: first.z, maxX: first.x, maxZ: first.z)
                for p in part {
                    box = (min(box.minX, p.x), min(box.minZ, p.z), max(box.maxX, p.x), max(box.maxZ, p.z))
                }
                let near = trenches.pieces(minX: box.minX, minZ: box.minZ, maxX: box.maxX, maxZ: box.maxZ)
                if !near.isEmpty, let cut = trenches.cut(part, by: near) {
                    touched = true
                    next += cut
                } else {
                    next.append(part)
                }
            }
            if touched { parts = next }
        }
        return parts
    }

    /// Decision 375: `triangles` of `points` (laid `lift` over the drawn
    /// ground) less the trenches, each cut triangle's pieces laid as the
    /// rest are.
    mutating func outsideTrenches(_ points: [Map3DPoint], triangles: [Int], lift: Float, roadCuts: Bool = true,
                                  roadBedCuts: Bool = true, level: Bool = false) -> (points: [Map3DPoint], triangles: [Int]) {
        guard !points.isEmpty else { return (points, triangles) }
        let xs = points.map { Double($0.x) }, zs = points.map { Double($0.z) }
        var all = [trackCover.trenches]
        if roadCuts { all.append(state.roadGrade.cuts) }
        if roadBedCuts { all.append(state.roadBed.cuts) }
        if !state.underground.exitCuts.isEmpty { all.append(state.underground.exitCuts) }
        if !state.terraces.cuts.isEmpty { all.append(state.terraces.cuts) }
        guard all.contains(where: { !$0.pieces(minX: xs.min()!, minZ: zs.min()!, maxX: xs.max()!, maxZ: zs.max()!).isEmpty }) else {
            return (points, triangles)
        }
        var kept = points, keptTriangles: [Int] = []
        var index = 0
        while index + 2 < triangles.count {
            let corner = triangles[index..<(index + 3)]
            index += 3
            guard let pieces = outsideTrenches(corner.map { Map3DBaseMap.Point(x: Double(points[$0].x), z: Double(points[$0].z)) },
                                               roadCuts: roadCuts, roadBedCuts: roadBedCuts) else {
                keptTriangles += corner
                continue
            }
            // Decision 865: a road on its bed (`level`) keeps its own
            // triangle's heights, not the ground's.
            let (a, b, c) = (points[corner[corner.startIndex]], points[corner[corner.startIndex + 1]], points[corner[corner.startIndex + 2]])
            let across = Double(b.z - c.z) * Double(a.x - c.x) + Double(c.x - b.x) * Double(a.z - c.z)
            for piece in pieces {
                let start = kept.count
                for p in piece {
                    let x = Float(p.x), z = Float(p.z)
                    if level, abs(across) > 1e-9 {
                        let u = (Double(b.z - c.z) * (p.x - Double(c.x)) + Double(c.x - b.x) * (p.z - Double(c.z))) / across
                        let v = (Double(c.z - a.z) * (p.x - Double(c.x)) + Double(a.x - c.x) * (p.z - Double(c.z))) / across
                        kept.append(Map3DPoint(x, Float(u * Double(a.y) + v * Double(b.y) + (1 - u - v) * Double(c.y)), z))
                    } else {
                        kept.append(Map3DPoint(x, drawnGround(x: x, z: z) + lift, z))
                    }
                }
                keptTriangles += Self.fan(piece.count).map { $0 + start }
            }
        }
        return (kept, keptTriangles)
    }

    /// The triangles of a fan round `ring` (convex), for ``Map3DMesh/addFlat``.
    static func fan(_ count: Int) -> [Int] {
        count < 3 ? [] : (1..<(count - 1)).flatMap { [0, $0, $0 + 1] }
    }

    // MARK: The trench

    /// Decision 375: each trench in the region: its floor, slopes or walls
    /// to the drawn ground (cut where the ground's triangles meet, as a
    /// road is), and round a portal its end, closed to the ground over
    /// the portal's head wall.
    mutating func addTrenches() {
        addTrenches(trackCover.trenches)
        // Decision 834: the motorways' cuttings, drawn as the track's.
        addTrenches(state.roadGrade.cuts)
        // Decision 2061: a landmark's ravine, drawn as the track's cuttings.
        addTerraceBeds()
    }

    private mutating func addTrenches(_ trenches: Map3DTrenches) {
        for (number, run) in trenches.runs.enumerated() {
            guard run.contains(where: { section in
                contains(x: originX + Double(section.rail.x) * Self.metre, y: originY + Double(section.rail.z) * Self.metre)
            }) else { continue }
            for (a, b) in zip(run, run.dropFirst()) {
                let middle = (a.rail + b.rail) * 0.5
                var built = Map3DMesh()
                for side: Float in [-1, 1] {
                    let floorA = side < 0 ? a.floor.minus : a.floor.plus, floorB = side < 0 ? b.floor.minus : b.floor.plus
                    let rimA = side < 0 ? a.rim.minus : a.rim.plus, rimB = side < 0 ? b.rim.minus : b.rim.plus
                    // The floor, from the rails' middle out.
                    let floor = [a.edge(side, 0), a.edge(side, floorA), b.edge(side, floorB), b.edge(side, 0)].enumerated().map { index, p in
                        Map3DPoint(p.x, (index < 2 ? a.floorHeight : b.floorHeight), p.z)
                    }
                    // (None on the side of track cut only for a platform
                    // on its other side.)
                    if floorA > 0.01 || floorB > 0.01 {
                        built.addFlat(floor, triangles: [0, 1, 2, 0, 2, 3], color: Map3DPalette.embankment, paint: Self.bank)
                    }
                    let sharedA = side < 0 ? a.shared.minus : a.shared.plus, sharedB = side < 0 ? b.shared.minus : b.shared.plus
                    guard !(sharedA && sharedB), rimA > floorA + 0.01 || rimB > floorB + 0.01 else { continue }
                    // Split both profiles at the outer rim's crossings
                    // with the ground grid and its diagonals. The overlap
                    // of two floors is for clipping only.
                    let walled = a.profile == .walled || b.profile == .walled
                    let footA = a.edge(side, floorA), footB = b.edge(side, floorB)
                    let topA = walled && sharedA ? footA : a.edge(side, rimA)
                    let topB = walled && sharedB ? footB : b.edge(side, rimB)
                    let cuts = splits(from: Map3DBaseMap.Point(x: Double(topA.x), z: Double(topA.z)), to: Map3DBaseMap.Point(x: Double(topB.x), z: Double(topB.z)))
                    func top(_ t: Float) -> Map3DPoint {
                        let p = topA + (topB - topA) * t
                        return Map3DPoint(p.x, drawnGround(x: p.x, z: p.z), p.z)
                    }
                    func foot(_ t: Float) -> Map3DPoint {
                        let p = footA + (footB - footA) * t
                        return Map3DPoint(p.x, a.floorHeight + (b.floorHeight - a.floorHeight) * t, p.z)
                    }
                    // The inside face stands directly over the foot.
                    // Taper the coping to zero at a grass slope, and
                    // the whole wall to zero at a shared or absent side.
                    func wall(_ t: Float) -> (foot: Map3DPoint, crest: Map3DPoint, rim: Map3DPoint) {
                        let base = foot(t)
                        if (t == 0 && (sharedA || floorA == 0)) || (t == 1 && (sharedB || floorB == 0)) {
                            return (base, base, base)
                        }
                        let rim = top(t)
                        let start = a.profile == .walled ? footA : topA
                        let end = b.profile == .walled ? footB : topB
                        let p = start + (end - start) * t
                        return (base, Map3DPoint(p.x, rim.y, p.z), rim)
                    }
                    for step in 1..<cuts.count {
                        let t0 = Float(cuts[step - 1]), t1 = Float(cuts[step])
                        guard t1 - t0 > 1e-6 else { continue }
                        guard walled else {
                            built.addQuad(foot(t0), foot(t1), top(t1), top(t0), color: Map3DPalette.embankment, paint: Self.bank)
                            continue
                        }
                        let first = wall(t0), last = wall(t1)
                        let look = Map3DElevatedLook.roadBridge
                        if side < 0 {
                            built.addQuad(first.foot, last.foot, last.crest, first.crest, color: look.colour, paint: look.paint)
                        } else {
                            built.addQuad(last.foot, first.foot, first.crest, last.crest, color: look.colour, paint: look.paint)
                        }
                        built.addFlat([first.crest, last.crest, last.rim, first.rim], triangles: [0, 1, 2, 0, 2, 3],
                                      color: look.colour, paint: look.paint)
                    }
                }
                mesh(at: middle) { $0.append(built) }
            }
            let opens = trenches.portalEnds[number]
            if opens.first, let first = run.first { addTrenchEnd(first) }
            if opens.last, let last = run.last { addTrenchEnd(last) }
        }
    }

    /// The end of a trench at a portal, facing back along it: the ground
    /// from rim to rim down to the floor, but where the portal's head wall
    /// stands (``portalShoulder`` past the opening, up to
    /// ``portalOverRoof`` over its roof).
    private mutating func addTrenchEnd(_ section: Map3DTrenches.Section) {
        let rimMinus = section.edge(-1, section.rim.minus), rimPlus = section.edge(1, section.rim.plus)
        // The portal closes against the inside faces, below the coping.
        let reach = section.profile == .walled ? section.floor : section.rim
        // (across, height) round the end, as the trench's cross-section.
        let outline: [Map3DBaseMap.Point] = [
            .init(x: Double(-reach.minus), z: Double(drawnGround(x: rimMinus.x, z: rimMinus.z))),
            .init(x: Double(-section.floor.minus), z: Double(section.floorHeight)),
            .init(x: Double(section.floor.plus), z: Double(section.floorHeight)),
            .init(x: Double(reach.plus), z: Double(drawnGround(x: rimPlus.x, z: rimPlus.z))),
        ]
        let wall = Double(Self.boreHalfWidth + Self.portalShoulder)
        let top = Double(section.rail.y + Self.boreCrown + Self.portalOverRoof)
        let parts = [Self.clipRings([outline], by: [{ -wall - $0.x }]), Self.clipRings([outline], by: [{ $0.x - wall }]),
                     Self.clipRings([outline], by: [{ $0.x + wall }, { wall - $0.x }, { $0.z - top }])]
        var built = Map3DMesh()
        for part in parts {
            guard let ring = part.first, ring.count >= 3 else { continue }
            let corners = ring.map { section.rail + section.across * Float($0.x) + Map3DPoint(0, Float($0.z) - section.rail.y, 0) }
            built.addFacet(corners, color: Map3DPalette.embankment, paint: Self.bank)
        }
        mesh(at: section.rail) { $0.append(built) }
    }
}
