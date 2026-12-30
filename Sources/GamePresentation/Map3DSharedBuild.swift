import Foundation
import GameCore

/// Decision 876: the centre line of every stretch of a network's track as
/// the 3D map draws it (``Map3DScene/Builder/sample(_:from:to:)``), worked
/// out once for everything that lays it.
///
/// A scene samples the whole network, not its region's track: the ground
/// is levelled under all of it, the tunnels are found along all of it. A
/// block of chunks built apart (decision 358) did the same again, five
/// times over (the levelled ground, the cells kept plain, the track, the
/// track cover and a station's room), so a block's time grew with the
/// network, not with what is in it: 0.2 s of a block's 1.0 s in Taipei
/// with fifteen lines bought. The samples are the same whatever the
/// region, so they are made once and kept with the scene's track cover
/// (``Map3DSharedBuild``), each stretch with its box, so a block reads
/// only the stretches that reach it.
struct Map3DTrackSamples: Sendable {
    /// One section of an edge (``TrackEdge/sectionSpans``).
    struct Span: Sendable {
        let kind: TrackSectionKind
        let start: Int64
        let end: Int64
        /// Its centre line; of a span with no length, as it is sampled.
        let line: [WorldCoordinate]
        /// The box of `line`, world units; none (`minX` over `maxX`) for
        /// an empty line.
        let minX: Int64, minY: Int64, maxX: Int64, maxY: Int64

        init(_ span: Stretch, line: [WorldCoordinate]) {
            kind = span.kind
            start = span.start
            end = span.end
            self.line = line
            var low = (x: Int64.max, y: Int64.max), high = (x: Int64.min, y: Int64.min)
            for coordinate in line {
                low = (min(low.x, coordinate.x), min(low.y, coordinate.y))
                high = (max(high.x, coordinate.x), max(high.y, coordinate.y))
            }
            (minX, minY, maxX, maxY) = (low.x, low.y, high.x, high.y)
        }

        /// Whether a point of `line` can lie in `region` grown by
        /// `margin` world units each way, its edges included: its box
        /// meets it. A span this is false of has no point there.
        func reaches(_ region: WorldRegion, by margin: Double = 0) -> Bool {
            minX <= maxX && Double(maxX) >= region.minX - margin && Double(minX) <= region.maxX + margin
                && Double(maxY) >= region.minY - margin && Double(minY) <= region.maxY + margin
        }
    }

    /// Each edge's spans, as `snapshot.edges` and ``TrackEdge/sectionSpans``
    /// order them.
    let edges: [[Span]]
    /// Decision 1100: the nodes where a drawn tunnel meets the open
    /// (``drawnStretches(_:)``).
    let portals: Set<TrackNodeID>
    /// The 64 m cells the track runs through, by column and row: those
    /// whose ground stays the world's (``Map3DLevelledGround``).
    let cells: Set<Map3DScene.ChunkKey>
    /// Decision 2468: the height of the highest rail in each of ``cells``,
    /// world units: a cell whose track is all deep in a tunnel does not hold
    /// its ground (``Map3DLevelledGround/holding(_:corner:)``).
    let highest: [Map3DScene.ChunkKey: Int64]
    /// What tells the snapshot these are of (``mark(of:)``).
    let mark: Int

    init(_ snapshot: RailwaySnapshot) {
        let cell = Double(Land.cellLength)
        var highest: [Map3DScene.ChunkKey: Int64] = [:]
        let drawn = Self.drawnStretches(snapshot)
        portals = drawn.portals
        edges = zip(snapshot.edges, drawn.edges).map { alignment, stretches in
            stretches.map { span in
                guard span.end > span.start else { return Span(span, line: []) }
                let line = Map3DScene.Builder.sample(alignment.geometry, from: span.start, to: span.end)
                for coordinate in line {
                    let key = Map3DScene.ChunkKey(column: Int((Double(coordinate.x) / cell).rounded(.down)),
                                                  row: Int((Double(coordinate.y) / cell).rounded(.down)))
                    highest[key] = max(highest[key] ?? coordinate.z, coordinate.z)
                }
                return Span(span, line: line)
            }
        }
        self.highest = highest
        cells = Set(highest.keys)
        mark = Self.mark(of: snapshot)
    }

    /// What carries one stretch of an edge, by distance from its `from`
    /// node, as the 3D map draws it (``drawnStretches(_:)``).
    struct Stretch: Equatable, Sendable {
        var kind: TrackSectionKind
        var start: Int64
        var end: Int64
    }

    /// Decision 1100: how far out a tunnel is drawn at most, past its
    /// portal, along the tunnel of a track beside it, in metres.
    static let portalStagger: Double = 100
    /// Decision 1100: how far across another track's tunnel may run and be
    /// beside a track, in metres: ``Map3DScene/Builder/portals(_:)``'s 11.
    static let besideReach: Double = 11

    /// Decision 1100: each edge's stretches (``TrackEdge/sectionSpans``)
    /// as the 3D map draws them, and the nodes where a drawn tunnel meets
    /// the open (as ``RailwaySnapshot/Node/isTunnelPortal``, of these).
    ///
    /// The two tracks of a double line are two edges whose tunnels the
    /// game finds apart, from the ground over each, so one track's tunnel
    /// can begin tens of metres further in than its neighbour's (the
    /// Yilan Line bought: 22 of its 45 portals, 16 m to 74 m). The
    /// portals then stood apart, and between them the track still in the
    /// open had its cutting's slope rising 1 : 1 through the other
    /// track's bore, and that bore's wall stood a metre from its rails:
    /// from the cab, a hillside fallen across the line. Here the inner
    /// track's tunnel is drawn out to its neighbour's portal, over the
    /// ground (not a viaduct or bridge) and on through a node only one
    /// other edge meets, so the two open under one head wall and share
    /// one bore. Only the drawing: the game's own sections (what the
    /// track cost, the train's way) are unchanged.
    static func drawnStretches(_ snapshot: RailwaySnapshot) -> (edges: [[Stretch]], portals: Set<TrackNodeID>) {
        let original = snapshot.edges.map { $0.edge.sectionSpans.map { Stretch(kind: $0.kind, start: $0.start, end: $0.end) } }
        var portals = Set(snapshot.nodes.filter(\.isTunnelPortal).map(\.id))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        // The edges at each node: their index and whether it is their `from`.
        var meeting: [TrackNodeID: [(edge: Int, isFrom: Bool)]] = [:]
        for (index, alignment) in snapshot.edges.enumerated() {
            meeting[alignment.edge.from, default: []].append((index, true))
            meeting[alignment.edge.to, default: []].append((index, false))
        }
        // Every other edge's tunnels, as level pieces in metres, by the
        // 32 m squares they reach: what runs beside an opening.
        struct Bore {
            let edge: Int
            let ax: Double, ay: Double, az: Double, bx: Double, by: Double, bz: Double
        }
        var bores: [Bore] = []
        var squares: [Map3DScene.ChunkKey: [Int]] = [:]
        let square = 32.0
        func key(_ x: Double, _ y: Double) -> Map3DScene.ChunkKey {
            Map3DScene.ChunkKey(column: Int((x / square).rounded(.down)), row: Int((y / square).rounded(.down)))
        }
        for (edge, alignment) in snapshot.edges.enumerated() {
            for span in original[edge] where span.kind == .tunnel && span.end > span.start {
                let line = Map3DScene.Builder.sample(alignment.geometry, from: span.start, to: span.end)
                for (a, b) in zip(line, line.dropFirst()) {
                    let bore = Bore(edge: edge, ax: Double(a.x) / metre, ay: Double(a.y) / metre, az: Double(a.z) / metre,
                                    bx: Double(b.x) / metre, by: Double(b.y) / metre, bz: Double(b.z) / metre)
                    let reach = besideReach
                    let low = key(min(bore.ax, bore.bx) - reach, min(bore.ay, bore.by) - reach)
                    let high = key(max(bore.ax, bore.bx) + reach, max(bore.ay, bore.by) + reach)
                    for row in low.row...high.row {
                        for column in low.column...high.column { squares[Map3DScene.ChunkKey(column: column, row: row), default: []].append(bores.count) }
                    }
                    bores.append(bore)
                }
            }
        }
        // Whether another edge's tunnel runs beside the track at `location`
        // on `edge`: within ``besideReach`` across, about as high, and
        // along it (either way).
        func besideTunnel(_ location: TrackLocation, edge: Int) -> Bool {
            let x = Double(location.position.x) / metre, y = Double(location.position.y) / metre, z = Double(location.position.z) / metre
            let dx = Double(location.direction.dx), dy = Double(location.direction.dy), length = (dx * dx + dy * dy).squareRoot()
            guard length > 0 else { return false }
            for index in squares[key(x, y)] ?? [] {
                let bore = bores[index]
                guard bore.edge != edge else { continue }
                let ux = bore.bx - bore.ax, uy = bore.by - bore.ay, squared = ux * ux + uy * uy
                guard squared > 0, abs(ux * dx + uy * dy) / (squared.squareRoot() * length) >= 0.94 else { continue }
                // Beside the piece itself, not past an end of it (past
                // the tunnel's last piece is past its portal), but for a
                // metre's slack: on the outside of a bend, a point beside
                // the joint of two pieces is past the end of both.
                let share = ((x - bore.ax) * ux + (y - bore.ay) * uy) / squared, slack = 1 / squared.squareRoot()
                guard share >= -slack, share <= 1 + slack else { continue }
                let px = bore.ax + ux * share, py = bore.ay + uy * share, pz = bore.az + (bore.bz - bore.az) * share
                // Not the track's own tunnel, met again past a node: the
                // track beside is a track's width away at least.
                let across = ((x - px) * (x - px) + (y - py) * (y - py)).squareRoot()
                if across > 2, across < besideReach, abs(z - pz) < 3 { return true }
            }
            return false
        }
        // From each opening of a tunnel to the open air (as
        // ``Map3DScene/Builder/portalEnds(_:)`` finds them) outwards, the
        // ground the track runs over while another track's tunnel runs
        // beside it, a step at a time.
        var painted: [Int: [(start: Int64, end: Int64)]] = [:]
        var touched = Set<TrackNodeID>()
        let step = Int64(metre), longest = Int64(portalStagger * metre)
        for (edge, alignment) in snapshot.edges.enumerated() {
            let spans = original[edge]
            for (index, span) in spans.enumerated() where span.kind == .tunnel && span.end > span.start {
                let opensAtStart = index == 0 ? portals.contains(alignment.edge.from) : spans[index - 1].kind != .tunnel
                let opensAtEnd = index == spans.count - 1 ? portals.contains(alignment.edge.to) : spans[index + 1].kind != .tunnel
                for (opens, atStart) in [(opensAtStart, true), (opensAtEnd, false)] where opens {
                    var on = edge, backward = atStart, at = atStart ? span.start : span.end, walked: Int64 = 0
                    var pieces: [(edge: Int, start: Int64, end: Int64)] = []
                    var nodes: [TrackNodeID] = []
                    walk: while walked < longest {
                        let geometry = snapshot.edges[on].geometry
                        if backward ? at == 0 : at == geometry.length {
                            // On through the node at the edge's end, if one
                            // other edge meets it.
                            let node = backward ? snapshot.edges[on].edge.from : snapshot.edges[on].edge.to
                            let others = (meeting[node] ?? []).filter { $0.edge != on }
                            guard others.count == 1, let other = others.first else { break }
                            nodes.append(node)
                            on = other.edge
                            backward = !other.isFrom
                            at = other.isFrom ? 0 : snapshot.edges[other.edge].geometry.length
                            continue
                        }
                        // Over the ground only, and only while a tunnel
                        // runs beside.
                        let next = backward ? max(at - step, 0) : min(at + step, geometry.length)
                        let low = min(at, next), high = max(at, next)
                        guard original[on].allSatisfy({ $0.end <= low || $0.start >= high || $0.kind.structure == .surface }),
                              besideTunnel(geometry.location(at: next), edge: on) else { break walk }
                        pieces.append((on, low, high))
                        walked += high - low
                        at = next
                    }
                    for piece in pieces { painted[piece.edge, default: []].append((piece.start, piece.end)) }
                    touched.formUnion(nodes)
                }
            }
        }
        var stretches = original
        for (edge, pieces) in painted {
            for piece in pieces {
                var next: [Stretch] = []
                for span in stretches[edge] {
                    let low = max(span.start, piece.start), high = min(span.end, piece.end)
                    guard span.kind != .tunnel, low < high else { next.append(span); continue }
                    if span.start < low { next.append(Stretch(kind: span.kind, start: span.start, end: low)) }
                    next.append(Stretch(kind: .tunnel, start: low, end: high))
                    if high < span.end { next.append(Stretch(kind: span.kind, start: high, end: span.end)) }
                }
                stretches[edge] = next
            }
            // One stretch of each run of tunnel.
            var merged: [Stretch] = []
            for span in stretches[edge] {
                if let last = merged.last, last.kind == .tunnel, span.kind == .tunnel, last.end == span.start {
                    merged[merged.count - 1].end = span.end
                } else {
                    merged.append(span)
                }
            }
            stretches[edge] = merged
            let alignment = snapshot.edges[edge]
            for piece in pieces {
                if piece.start == 0 { touched.insert(alignment.edge.from) }
                if piece.end == alignment.geometry.length { touched.insert(alignment.edge.to) }
            }
        }
        // The nodes the drawing changed: a portal where a drawn tunnel and
        // a drawn stretch in the open meet.
        for node in touched {
            let kinds = (meeting[node] ?? []).compactMap { $0.isFrom ? stretches[$0.edge].first?.kind : stretches[$0.edge].last?.kind }
            if kinds.contains(.tunnel) && kinds.contains(where: { $0 != .tunnel }) { portals.insert(node) } else { portals.remove(node) }
        }
        return (stretches, portals)
    }

    /// A number that differs between two snapshots whose track differs,
    /// read from each edge's ends, length, points' count and sections, not
    /// from every point: a few microseconds for a thousand edges. The same
    /// only within one run of the program (it is hashed).
    static func mark(of snapshot: RailwaySnapshot) -> Int {
        var hasher = Hasher()
        hasher.combine(snapshot.edges.count)
        for alignment in snapshot.edges {
            let edge = alignment.edge, geometry = alignment.geometry
            hasher.combine(edge.id)
            hasher.combine(edge.from)
            hasher.combine(edge.to)
            hasher.combine(geometry.points.count)
            hasher.combine(geometry.length)
            hasher.combine(geometry.points.first)
            hasher.combine(geometry.points.last)
            hasher.combine(geometry.startHeight)
            hasher.combine(geometry.endHeight)
            for span in edge.sectionSpans {
                hasher.combine(span.kind)
                hasher.combine(span.start)
                hasher.combine(span.end)
            }
        }
        return hasher.finalize()
    }
}

/// Decision 876: what every build of one scene works out the same
/// whatever its region, kept with the scene's track cover
/// (``Map3DTrackCover/shared``) so the scene and each block of chunks
/// built apart after it (``Map3DScene/chunks(_:of:world:snapshot:skyline:baseMap:cityTiles:footprints:heights:landCover:lineBands:railways:temples:noBuild:trackCover:detail:detailAhead:facades:)``,
/// two at a time on the streamer's threads) work it out once between
/// them: the network's samples, the real lines' boxes on the map, their
/// timetables' runs and track assignment, the screen doors' plan, the
/// trains calling at each station and the underground
/// stations.
///
/// Nothing here changes what is built: each is what the build worked out
/// itself before, keyed by what it was worked out from, and a build
/// handed something else (another snapshot, another world) works its own
/// out as before.
final class Map3DSharedBuild: @unchecked Sendable {
    private let lock = NSLock()

    // MARK: The network

    private var samples: Map3DTrackSamples?

    /// `snapshot`'s samples: those kept when they are of it, or made (and
    /// kept, when none were).
    func samples(of snapshot: RailwaySnapshot) -> Map3DTrackSamples {
        let mark = Map3DTrackSamples.mark(of: snapshot)
        lock.lock()
        defer { lock.unlock() }
        if let samples, samples.mark == mark { return samples }
        let made = Map3DTrackSamples(snapshot)
        if samples == nil { samples = made }
        return made
    }

    /// The box of each of `snapshot`'s edges' points in the scene whose
    /// origin is (`originX`, `originY`), seen from above: for the track's
    /// own index (``Map3DRealTrains/PlayerTrack``), which then reads only
    /// the edges near what asks.
    private var edgeBoxes: (mark: Int, originX: Double, originY: Double, boxes: [Map3DRealTrains.PlayerTrack.Box])?

    func edgeBoxes(of snapshot: RailwaySnapshot, originX: Double, originY: Double,
                   point: (WorldCoordinate) -> Map3DPoint) -> [Map3DRealTrains.PlayerTrack.Box] {
        let mark = Map3DTrackSamples.mark(of: snapshot)
        lock.lock()
        defer { lock.unlock() }
        if let edgeBoxes, edgeBoxes.mark == mark, edgeBoxes.originX == originX, edgeBoxes.originY == originY { return edgeBoxes.boxes }
        let boxes = snapshot.edges.map { Map3DRealTrains.PlayerTrack.Box($0.geometry.points.map(point)) }
        if edgeBoxes == nil { edgeBoxes = (mark, originX, originY, boxes) }
        return boxes
    }

    // MARK: The guideways

    private var guideways: (key: Int, edges: [TrackEdgeID: Map3DGuideway.Kind])?

    /// Decision 947: the edges of `snapshot`'s track that are guideways in
    /// `world` (``Map3DGuideway/edges(in:)``): those kept when they are of
    /// the same track, or read (and kept, when none were).
    func guideways(of snapshot: RailwaySnapshot, world: GameWorld) -> [TrackEdgeID: Map3DGuideway.Kind] {
        var hasher = Hasher()
        hasher.combine(Map3DTrackSamples.mark(of: snapshot))
        hasher.combine(Map3DGuidewaySignature(world: world))
        let key = hasher.finalize()
        lock.lock()
        if let guideways, guideways.key == key {
            lock.unlock()
            return guideways.edges
        }
        lock.unlock()
        let made = Map3DGuideway.edges(in: world)
        lock.lock()
        defer { lock.unlock() }
        guideways = (key, made)
        return made
    }

    // MARK: The kinds of track

    private var trackKinds: (key: Int, edges: [TrackEdgeID: Map3DTrackKind], lightRail: Set<TrackEdgeID>)?

    /// Decision 964: the kind of each edge of `snapshot`'s track that is
    /// not ballast in `world` (``Map3DTrackKind/edges(in:)``): those kept
    /// when they are of the same track and trains, or worked out.
    func trackKinds(of snapshot: RailwaySnapshot, world: GameWorld) -> [TrackEdgeID: Map3DTrackKind] {
        keptTrackKinds(of: snapshot, world: world).edges
    }

    /// Decision 1901: the light rails' and street trams' edges of
    /// `snapshot`'s track (``Map3DTrackKind/lightRailEdges(in:kinds:)``),
    /// kept with ``trackKinds(of:world:)``.
    func lightRailEdges(of snapshot: RailwaySnapshot, world: GameWorld) -> Set<TrackEdgeID> {
        keptTrackKinds(of: snapshot, world: world).lightRail
    }

    private func keptTrackKinds(of snapshot: RailwaySnapshot, world: GameWorld)
        -> (key: Int, edges: [TrackEdgeID: Map3DTrackKind], lightRail: Set<TrackEdgeID>) {
        var hasher = Hasher()
        hasher.combine(Map3DTrackSamples.mark(of: snapshot))
        hasher.combine(Map3DTrackKindSignature(world: world))
        let quadSignature = Map3DQuadTrackSignature(world: world)
        if !quadSignature.isEmpty { hasher.combine(quadSignature) }
        let key = hasher.finalize()
        lock.lock()
        if let trackKinds, trackKinds.key == key {
            lock.unlock()
            return trackKinds
        }
        lock.unlock()
        let edges = Map3DTrackKind.edges(in: world)
        let made = (key: key, edges: edges, lightRail: Map3DTrackKind.lightRailEdges(in: world, kinds: edges))
        lock.lock()
        defer { lock.unlock() }
        trackKinds = made
        return made
    }

    // MARK: The high-speed track

    private var highSpeed: (key: Int, edges: Set<TrackEdgeID>)?

    /// Decision 1359: the edges of `world`'s high-speed track
    /// (``Map3DScene/Builder/highSpeedTrack(in:)``), shared across the scene
    /// and every streamed block instead of recomputing every line's shortest
    /// path on each block.
    func highSpeedTrack(in world: GameWorld) -> Set<TrackEdgeID> {
        guard world.lines.contains(where: \.isHighSpeed) else { return [] }
        var hasher = Hasher()
        hasher.combine(world.network)
        for line in world.lines {
            hasher.combine(line.id)
            hasher.combine(line.isHighSpeed)
            hasher.combine(line.isRing)
            hasher.combine(line.stops)
            hasher.combine(line.routePreferences)
            hasher.combine(line.performance)
            hasher.combine(line.patterns.count)
            for pattern in line.patterns {
                hasher.combine(pattern.calls)
                hasher.combine(pattern.routePreferences)
            }
        }
        let key = hasher.finalize()
        lock.lock()
        if let highSpeed, highSpeed.key == key {
            lock.unlock()
            return highSpeed.edges
        }
        lock.unlock()
        let made = Map3DScene.Builder.highSpeedTrack(in: world)
        lock.lock()
        defer { lock.unlock() }
        highSpeed = (key, made)
        return made
    }

    // MARK: The underground stations

    /// What tells the underground stations of a snapshot laid in a scene:
    /// its track (``Map3DTrackSamples/mark(of:)``), its platforms in
    /// tunnels, whole (a platform is added to a tunnel without its track
    /// changing), and the scene's origin. The same only within one run of
    /// the program (it is hashed).
    struct UndergroundKey: Equatable {
        let track: Int, platforms: Int
        let originX: Double, originY: Double
        /// Decision 1060: the high-speed stations' stopping tracks.
        var stopping = Map3DStoppingTracks()

        init(_ snapshot: RailwaySnapshot, originX: Double, originY: Double) {
            track = Map3DTrackSamples.mark(of: snapshot)
            var hasher = Hasher()
            for platform in snapshot.platforms where platform.structure == .tunnel { hasher.combine(platform) }
            platforms = hasher.finalize()
            (self.originX, self.originY) = (originX, originY)
        }
    }

    private var underground: (key: UndergroundKey, stations: Map3DUndergroundStations)?

    /// Decision 876 (later): the underground platforms and their stations' boxes
    /// of `snapshot` in the scene whose origin is (`originX`, `originY`)
    /// (``Map3DUndergroundStations/init(_:point:cover:)``, `make`): laid
    /// from the whole network and the whole track cover, the same
    /// whatever the region, so those kept when they are of it, or made
    /// (and kept, when none were).
    func undergroundStations(of snapshot: RailwaySnapshot, originX: Double, originY: Double, stopping: Map3DStoppingTracks = Map3DStoppingTracks(),
                             make: () -> Map3DUndergroundStations) -> Map3DUndergroundStations {
        var key = UndergroundKey(snapshot, originX: originX, originY: originY)
        key.stopping = stopping
        lock.lock()
        defer { lock.unlock() }
        if let underground, underground.key == key { return underground.stations }
        let made = make()
        if underground == nil { underground = (key, made) }
        return made
    }

    // MARK: The real lines

    /// A box on the map, world units.
    struct Box: Sendable {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity

        init() {}

        init(_ points: some Sequence<(x: Double, y: Double)>) {
            for point in points {
                minX = min(minX, point.x); maxX = max(maxX, point.x)
                minY = min(minY, point.y); maxY = max(maxY, point.y)
            }
        }

        /// Whether a point of what the box is of can lie in the box
        /// (`minX`...`maxX`, `minY`...`maxY`), its edges included.
        func meets(minX: Double, minY: Double, maxX: Double, maxY: Double) -> Bool {
            self.maxX >= minX && self.minX <= maxX && self.maxY >= minY && self.minY <= maxY
        }
    }

    /// What tells the real railways and the frame they are laid by.
    struct RealKey: Equatable {
        let lines: Int, operations: Int, tracks: Int
        let middleX: Double, middleY: Double
        let latitude: Double, longitude: Double

        init(_ railways: RealRailways, frame: RealWorldFrame) {
            lines = railways.lines.count
            operations = railways.operations?.orderedSystems.reduce(0) { $0 + $1.lines.count } ?? 0
            tracks = railways.tracks?.tracks.count ?? 0
            (middleX, middleY) = (frame.middleX, frame.middleY)
            (latitude, longitude) = (frame.anchor.latitudeDegrees, frame.anchor.longitudeDegrees)
        }
    }

    private var realKey: RealKey?
    private var lineBoxes: [Box]?
    private var trackBoxes: [Box]?
    private var operationBoxes: [String: Box] = [:]
    private var operationLines: [String: RealTrainTraffic.Line?] = [:]
    private var operationLegs: [String: [String: [Map3DRealTrains.Leg]]] = [:]

    /// Whether what is kept of the real railways is `key`'s: the first to
    /// ask sets it, and a build with other railways keeps nothing.
    private func holds(_ key: RealKey) -> Bool {
        if realKey == nil { realKey = key }
        return realKey == key
    }

    /// The box of each of `railways`' lines on the map (``RealRailways/lines``).
    func lineBoxes(of railways: RealRailways, frame: RealWorldFrame) -> [Box] {
        func made() -> [Box] {
            railways.lines.map { line in Box(line.points.lazy.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }) }
        }
        lock.lock()
        defer { lock.unlock() }
        guard holds(RealKey(railways, frame: frame)) else { return made() }
        if let lineBoxes { return lineBoxes }
        let boxes = made()
        lineBoxes = boxes
        return boxes
    }

    /// The box of each of `tracks`' real tracks on the map
    /// (``RealRailTracks/tracks``), `key`'s railways'.
    func trackBoxes(of tracks: RealRailTracks, key: RealKey, frame: RealWorldFrame) -> [Box] {
        func made() -> [Box] {
            tracks.tracks.map { track in
                Box(track.points.lazy.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) })
            }
        }
        lock.lock()
        defer { lock.unlock() }
        guard holds(key) else { return made() }
        if let trackBoxes { return trackBoxes }
        let boxes = made()
        trackBoxes = boxes
        return boxes
    }

    /// The box of `line` of `system` on the map: its shape and its
    /// stations.
    func box(of line: RealOperationLine, system: String, key: RealKey, frame: RealWorldFrame) -> Box {
        func made() -> Box {
            var box = Box(line.shape.lazy.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) })
            let stations = Box(line.stations.lazy.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) })
            box.minX = min(box.minX, stations.minX); box.maxX = max(box.maxX, stations.maxX)
            box.minY = min(box.minY, stations.minY); box.maxY = max(box.maxY, stations.maxY)
            return box
        }
        let name = "\(system):\(line.id)"
        lock.lock()
        defer { lock.unlock() }
        guard holds(key) else { return made() }
        if let box = operationBoxes[name] { return box }
        let box = made()
        operationBoxes[name] = box
        return box
    }

    /// `line` of `system` with its trains (``RealTrainTraffic/line(_:of:in:)``),
    /// `nil` when it has none: the same whatever part of it a region sees.
    func trafficLine(_ line: RealOperationLine, system: String, key: RealKey, operations: RealRailwayOperations) -> RealTrainTraffic.Line? {
        let name = "\(system):\(line.id)"
        lock.lock()
        defer { lock.unlock() }
        guard holds(key) else { return RealTrainTraffic.line(line, of: system, in: operations) }
        if let made = operationLines[name] { return made }
        let made = RealTrainTraffic.line(line, of: system, in: operations)
        operationLines[name] = made
        return made
    }

    /// The legs of `line`'s trains on the tracks they are assigned
    /// (``Map3DRealTrains/legs(of:traffic:dispatch:operations:)``).
    func legs(of line: RealTrainTraffic.Line, key: RealKey, make: () -> [String: [Map3DRealTrains.Leg]]) -> [String: [Map3DRealTrains.Leg]] {
        let name = "\(line.system):\(line.line.id)"
        lock.lock()
        defer { lock.unlock() }
        guard holds(key) else { return make() }
        if let made = operationLegs[name] { return made }
        let made = make()
        operationLegs[name] = made
        return made
    }

    // MARK: The world's trains

    /// What tells the world the trains' plans are of: its clock and how
    /// much it holds of what they read.
    struct WorldKey: Equatable {
        let clock: GameClock
        let trains: Int, lines: Int, stations: Int, acquisitions: Int

        init(_ world: GameWorld) {
            clock = world.clock
            trains = world.trains.count
            lines = world.lines.count
            stations = world.stations.count
            acquisitions = world.acquisitions.count
        }
    }

    private var worldKey: WorldKey?
    private var screenDoors: Map3DScreenDoors.Plan?
    private var calling: [StationID: (formations: [Map3DPlatformProps.Formation], metro: Int)]?

    private func holds(_ key: WorldKey) -> Bool {
        if worldKey == nil { worldKey = key }
        return worldKey == key
    }

    /// The screen doors' plan of `world` (``Map3DScreenDoors/Plan``).
    func screenDoors(of world: GameWorld) -> Map3DScreenDoors.Plan {
        lock.lock()
        defer { lock.unlock() }
        guard holds(WorldKey(world)) else { return Map3DScreenDoors.Plan(world: world) }
        if let screenDoors { return screenDoors }
        let plan = Map3DScreenDoors.Plan(world: world)
        screenDoors = plan
        return plan
    }

    /// The trains calling at each station of `world`
    /// (``Map3DScene/Builder/callingFormations()``).
    func calling(in world: GameWorld, make: () -> [StationID: (formations: [Map3DPlatformProps.Formation], metro: Int)])
        -> [StationID: (formations: [Map3DPlatformProps.Formation], metro: Int)] {
        lock.lock()
        defer { lock.unlock() }
        guard holds(WorldKey(world)) else { return make() }
        if let calling { return calling }
        let made = make()
        calling = made
        return made
    }
}
