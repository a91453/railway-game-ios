import GameCore

/// Decision 359: the player's track in a scene's space, where it runs in a
/// tunnel, and the ground the scene draws over or under it.
///
/// The scene draws nothing of a tunnel (no bed, rails, walls or roof), so a
/// train in one stood on nothing, and where the tunnel is shallow (near a
/// portal, or a tunnel the player laid only a few metres down) its roof
/// stood out of the ground. Its cars are not drawn there, as the real
/// trains' are not (decision 339), and the camera following it stays over
/// the ground (``Map3DFollow``), in a tunnel and in a cutting the 64 m
/// ground squares cover.
///
/// All of the network's track, not only the scene's region's: a train
/// is drawn wherever it runs, and a streamed chunk (decision 358) has no
/// scene of its own.
public struct Map3DTrackCover: Sendable {
    /// A piece of track between two samples of its centre line, at the
    /// rails' height (``Map3DScene/railLift`` over the track's), with the
    /// drawn ground at both ends. `opensBefore` and `opensAfter` mark an
    /// end where what carries it changes (at a portal) or the track ends:
    /// nothing past it is on this piece.
    struct Piece: Sendable {
        let a: Map3DPoint
        let b: Map3DPoint
        let groundA: Float
        let groundB: Float
        let opensBefore: Bool
        let opensAfter: Bool
        let isTunnel: Bool
        /// Decision 391: on a viaduct or bridge, which a road may pass
        /// under.
        var isViaduct = false
        /// Decision 407: how deep its girder is, metres, at least the
        /// railway's (decision 391's clearance).
        var girderDepth = Map3DScene.Builder.girderDepth
        /// Decision 1055: embedded track (``Map3DTrackKind/embedded``, a
        /// tram's), whose rails lie in a street's surface where it runs
        /// along one (``Map3DScene/Builder/streetRail(at:along:within:)``).
        var isEmbedded = false
        /// Decision 1971: how wide the deck it is laid on is, metres, for
        /// the marker posts in a viaduct's parapet; `nil` where none stand
        /// beside it (a guideway's beam, a street's rails).
        var markerDeck: Float? = Map3DScene.Builder.deckWidth

        /// Decision 391: how far under its bed a road passing under keeps
        /// its surface: the girder, then Taiwan's 4.6 m for a road.
        var underViaduct: Float { girderDepth + 4.6 }
    }

    /// Decision 1196: one segment of an embedded surface track flushed to
    /// `Map3DRoadBed`, stored so moving tram cars (`Map3DTrains`) and diamond
    /// wing rails sit on the exact drawn rail top.
    struct FlushSegment: Sendable {
        let a: Map3DPoint
        let b: Map3DPoint
    }

    let pieces: [Piece]
    /// The pieces by the ``cell`` squares their boxes touch.
    let cells: [Map3DScene.ChunkKey: [Int]]
    /// Decision 375: the trenches of the track below the drawn ground.
    var trenches: Map3DTrenches
    /// Decision 394: where each tunnel opens to the open air, on the rails
    /// (``Map3DScene/Builder/portalEnds(_:)``), for the cab view in a
    /// tunnel (``Map3DUnderground``).
    public let openings: [Map3DPoint]
    /// Decision 876: what the scene this is of and the blocks of chunks
    /// built apart with it work out once between them.
    let shared: Map3DSharedBuild
    /// Decision 1196: flushed embedded surface rail segments and their spatial
    /// index (empty when no embedded track is flushed onto a road).
    var flushSegments: [FlushSegment] = []
    var flushCells: [Map3DScene.ChunkKey: [Int]] = [:]
    /// Decision 2349: how the player's track leans on its curves: what the
    /// scene, and the blocks built with this, lay its rails by and stand the
    /// trains on it by.
    var cant = Map3DSceneCant()

    /// The squares the pieces are found by, in metres.
    static let cell: Float = 32
    /// How far from the centre line, seen from above, a point on the rails
    /// is on it, in metres: under half a track's spacing (4 m), so a
    /// surface track beside a portal is not in the tunnel.
    static let reach: Float = 1.5
    /// How far above or below the tunnel's rails a point is still on them,
    /// in metres: under the 8 m two tracks crossing stand apart
    /// (``TrackStructure/clearance``).
    static let rise: Float = 2

    /// No track.
    public init() {
        pieces = []
        cells = [:]
        trenches = Map3DTrenches()
        openings = []
        shared = Map3DSharedBuild()
    }

    /// `snapshot`'s track, laid out as `builder` lays it.
    init(_ snapshot: RailwaySnapshot, builder: inout Map3DScene.Builder) {
        var pieces: [Piece] = []
        // Decision 1100: where the drawn tunnels meet the open.
        let portals = builder.shared.samples(of: snapshot).portals
        var trenchLines: [(line: [Map3DPoint], runs: [ClosedRange<Int>], opens: (first: Bool, last: Bool), platform: [(minus: Bool, plus: Bool)], isEmbedded: Bool)] = []
        // Height plan, phase 3: the platforms beside each edge, so its
        // trench is cut wide enough to hold them.
        var platforms: [TrackEdgeID: [[Map3DPoint]]] = [:]
        for platform in snapshot.platforms where platform.points.count > 1 && platform.structure != .tunnel {
            platforms[platform.platform.edge, default: []].append(platform.points.map { builder.point($0) + Map3DScene.Builder.lifted })
        }
        // Platform side & neighboring track index, built once when a platform's side is asked.
        var sidesCache: Map3DScene.Builder.PlatformSidesCache?
        // Decision 672: the bores whose bank the ground is cut away round.
        var bores: [[Map3DTrenches.Section]] = []
        let fast = builder.highSpeedTrack()
        // Decision 876: the builder's samples, kept with this for the
        // blocks built with it.
        shared = builder.shared
        let samples = builder.shared.samples(of: snapshot)
        let kinds = builder.trackKinds(of: snapshot)
        let guided = builder.guideways(of: snapshot).edges
        for (edge, alignment) in snapshot.edges.enumerated() {
            let spans = samples.edges[edge]
            let viaduct: Map3DViaduct = fast.contains(alignment.edge.id) ? .highSpeed : .railway
            let lowTop = guided[alignment.edge.id]?.platformTop ?? (kinds[alignment.edge.id] == .embedded ? Map3DTramStop.top : Map3DScene.Builder.platformHeight)
            for (number, span) in spans.enumerated() where span.end > span.start {
                let line = span.line.map { builder.point($0) + Map3DScene.Builder.lifted }
                guard line.count > 1 else { continue }
                var grounds = line.map { builder.drawnGround(x: $0.x, z: $0.z) }
                // Decision 375: where the track runs in a trench, its
                // floor is the ground the camera stays over.
                if span.kind != .tunnel {
                    // Height plan, phase 3: beside a platform, a side
                    // whose ground would lie over the platform is cut
                    // too, though the track itself lies clear of it
                    // (on the ground: a viaduct's platform is on its
                    // deck, over the ground).
                    let raised = span.kind == .viaduct || span.kind == .bridge
                    let beside = Map3DTrenches.besidePlatform(line, platforms: raised ? [] : platforms[alignment.edge.id] ?? [])
                    var buried = [(minus: Bool, plus: Bool)](repeating: (false, false), count: line.count)
                    var over = grounds
                    if beside.contains(true) {
                        let across = Map3DMesh.acrossDirections(line)
                        func sampleBuried(_ index: Int, sign: Float, top: Float) -> Bool {
                            // Read here and halfway to the samples
                            // before and after, the ground between them
                            // being no straight line.
                            let rails = [index - 1, index + 1].filter(line.indices.contains).map { (line[index] + line[$0]) * 0.5 } + [line[index]]
                            return rails.contains { rail in
                                Map3DTrenches.platformStrip.contains { reach in
                                    let edge = rail + across[index] * (sign * reach)
                                    return Map3DTrenches.buriesPlatform(ground: builder.drawnGround(x: edge.x, z: edge.z), rail: rail.y, top: top)
                                }
                            }
                        }
                        for index in line.indices where beside[index] {
                            buried[index] = (sampleBuried(index, sign: -1, top: lowTop), sampleBuried(index, sign: 1, top: lowTop))
                        }
                        // Only on the side a platform stands on, found as
                        // it is placed (for the few stretches where the
                        // ground stands that high at all), checked against
                        // that platform's own top height.
                        if buried.contains(where: { $0.minus || $0.plus }) {
                            let cache = sidesCache ?? {
                                let built = builder.makePlatformSidesCache(snapshot)
                                sidesCache = built
                                return built
                            }()
                            let sided = builder.platformSides(on: alignment.edge.id, using: cache)
                            let candidate = buried
                            buried = [(minus: Bool, plus: Bool)](repeating: (false, false), count: line.count)
                            for entry in sided {
                                let near = Map3DTrenches.besidePlatform(line, platforms: [entry.line])
                                let sign: Float = entry.side < 0 ? -1 : 1
                                for index in line.indices where near[index] {
                                    if sign < 0, candidate[index].minus, sampleBuried(index, sign: -1, top: entry.top) {
                                        buried[index].minus = true
                                    } else if sign > 0, candidate[index].plus, sampleBuried(index, sign: 1, top: entry.top) {
                                        buried[index].plus = true
                                    }
                                }
                            }
                            for index in line.indices where buried[index].minus || buried[index].plus {
                                over[index] = max(over[index], line[index].y)
                            }
                        }
                    }
                    let runs = Self.trenchRuns(line, grounds: over)
                    if !runs.isEmpty {
                        // Where it opens into a tunnel, as `portalEnds` finds.
                        let first = number == 0 ? portals.contains(alignment.edge.from) : spans[number - 1].kind == .tunnel
                        let last = number == spans.count - 1 ? portals.contains(alignment.edge.to) : spans[number + 1].kind == .tunnel
                        trenchLines.append((line, runs, (first, last), buried, kinds[alignment.edge.id] == .embedded))
                        for run in runs {
                            for index in run { grounds[index] = min(grounds[index], line[index].y - Map3DScene.Builder.bedDrop) }
                        }
                    }
                }
                if span.kind == .tunnel { bores += Self.boreCuts(line, grounds: grounds) }
                // Decision 1971: the viaduct as the scene draws it.
                let drawn: Map3DViaduct = viaduct == .railway && kinds[alignment.edge.id]?.ridesMetroViaduct == true ? .metro : viaduct
                let markerDeck: Float? = guided[alignment.edge.id] != nil || kinds[alignment.edge.id] == .embedded ? nil : drawn.look(over: span.kind).deckWidth
                for index in 1..<line.count {
                    pieces.append(Piece(a: line[index - 1], b: line[index], groundA: grounds[index - 1], groundB: grounds[index],
                                        opensBefore: index == 1, opensAfter: index == line.count - 1, isTunnel: span.kind == .tunnel,
                                        isViaduct: span.kind == .viaduct || span.kind == .bridge,
                                        girderDepth: max(viaduct.look(over: span.kind).girderDepth, Map3DScene.Builder.girderDepth),
                                        isEmbedded: kinds[alignment.edge.id] == .embedded, markerDeck: markerDeck))
                }
            }
        }
        self.pieces = pieces
        cells = Self.cells(of: pieces)
        trenches = Self.trenches(trenchLines, bores: bores, builder: &builder)
        openings = builder.portalEnds(snapshot).map(\.point)
        cant = Map3DSceneCant(field: .of(builder.world), originX: builder.originX, originY: builder.originY)
    }

    /// `pieces` alone, no tunnel's opening nor trench among them.
    init(pieces: [Piece]) {
        self.pieces = pieces
        cells = Self.cells(of: pieces)
        trenches = Map3DTrenches()
        openings = []
        shared = Map3DSharedBuild()
    }

    /// ``cells`` for `pieces`.
    private static func cells(of pieces: [Piece]) -> [Map3DScene.ChunkKey: [Int]] {
        var cells: [Map3DScene.ChunkKey: [Int]] = [:]
        for (index, piece) in pieces.enumerated() {
            let pad = Self.reach
            let low = Self.key(x: min(piece.a.x, piece.b.x) - pad, z: min(piece.a.z, piece.b.z) - pad)
            let high = Self.key(x: max(piece.a.x, piece.b.x) + pad, z: max(piece.a.z, piece.b.z) + pad)
            for row in low.row...high.row {
                for column in low.column...high.column { cells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(index) }
            }
        }
        return cells
    }

    static func key(x: Float, z: Float) -> Map3DScene.ChunkKey {
        Map3DScene.ChunkKey(column: Int((x / cell).rounded(.down)), row: Int((z / cell).rounded(.down)))
    }

    public var isEmpty: Bool { pieces.isEmpty }

    /// Decision 672: the runs of `line` (a tunnel at the rails' height,
    /// `grounds` the drawn ground over it) whose bank the ground is cut
    /// away round (``Map3DScene/Builder/boreCutsGround(rails:grounds:)``),
    /// as sections reaching ``Map3DScene/Builder/boreCutReach`` each way.
    static func boreCuts(_ line: [Map3DPoint], grounds: [Float]) -> [[Map3DTrenches.Section]] {
        guard line.count > 1 else { return [] }
        let across = Map3DMesh.acrossDirections(line)
        let reach = Map3DScene.Builder.boreCutReach
        var runs: [[Map3DTrenches.Section]] = []
        var run: [Map3DTrenches.Section] = []
        func section(_ index: Int) -> Map3DTrenches.Section {
            Map3DTrenches.Section(rail: line[index], across: across[index], floor: (reach, reach), rim: (reach, reach))
        }
        for index in 1..<line.count {
            if Map3DScene.Builder.boreCutsGround(rails: (line[index - 1].y, line[index].y), grounds: (grounds[index - 1], grounds[index])) {
                if run.isEmpty { run.append(section(index - 1)) }
                run.append(section(index))
            } else if !run.isEmpty {
                runs.append(run)
                run = []
            }
        }
        if !run.isEmpty { runs.append(run) }
        return runs
    }

    /// The drawn ground's height at `point` on the rails, in metres, and
    /// whether it is in a tunnel; `nil` if it is on none of the track.
    public func ground(at point: Map3DPoint) -> (height: Float, inTunnel: Bool)? {
        if let flushY = embeddedRailY(at: point) {
            return (flushY - Map3DScene.Builder.embeddedFlushLift, false)
        }
        guard let near = cells[Self.key(x: point.x, z: point.z)] else { return nil }
        var best: (distance: Float, ground: Float, inTunnel: Bool)?
        for index in near {
            let piece = pieces[index]
            let along = Map3DPoint(piece.b.x - piece.a.x, 0, piece.b.z - piece.a.z)
            let squared = along.dot(along)
            guard squared > 0 else { continue }
            var share = Map3DPoint(point.x - piece.a.x, 0, point.z - piece.a.z).dot(along) / squared
            // Past an end where it stops is off it; past one where the
            // next piece goes on (the outside of a bend), at it.
            if share < 0 { if piece.opensBefore { continue } else { share = 0 } }
            if share > 1 { if piece.opensAfter { continue } else { share = 1 } }
            let on = piece.a + (piece.b - piece.a) * share
            let distance = Map3DPoint(point.x - on.x, 0, point.z - on.z).length
            guard distance <= Self.reach, abs(point.y - on.y) <= Self.rise else { continue }
            if best.map({ distance < $0.distance }) ?? true {
                best = (distance, piece.groundA + (piece.groundB - piece.groundA) * share, piece.isTunnel)
            }
        }
        return best.map { ($0.ground, $0.inTunnel) }
    }

    /// Whether `point` on the rails is in a tunnel.
    public func isInTunnel(_ point: Map3DPoint) -> Bool {
        ground(at: point)?.inTunnel ?? false
    }

    /// Decision 1196: records a flushed embedded surface rail polyline so
    /// moving tram cars and diamond crossings query the exact drawn rail top.
    mutating func recordEmbeddedFlush(_ line: [Map3DPoint]) {
        guard line.count >= 2 else { return }
        let pad = Self.reach
        for (a, b) in zip(line, line.dropFirst()) {
            let dx = b.x - a.x, dz = b.z - a.z
            guard dx * dx + dz * dz > 1e-6 else { continue }
            let index = flushSegments.count
            flushSegments.append(FlushSegment(a: a, b: b))
            let low = Self.key(x: min(a.x, b.x) - pad, z: min(a.z, b.z) - pad)
            let high = Self.key(x: max(a.x, b.x) + pad, z: max(a.z, b.z) + pad)
            for row in low.row...high.row {
                for column in low.column...high.column {
                    flushCells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(index)
                }
            }
        }
    }

    /// Decision 1196: merges flushed embedded segments from `other` whose
    /// midpoints satisfy `keep`, used by incremental scene rebuilds.
    mutating func mergeEmbeddedFlush(from other: Map3DTrackCover, keeping keep: (Map3DPoint) -> Bool) {
        guard !other.flushSegments.isEmpty else { return }
        let pad = Self.reach
        for seg in other.flushSegments {
            let mid = (seg.a + seg.b) * 0.5
            guard keep(mid) else { continue }
            let index = flushSegments.count
            flushSegments.append(seg)
            let low = Self.key(x: min(seg.a.x, seg.b.x) - pad, z: min(seg.a.z, seg.b.z) - pad)
            let high = Self.key(x: max(seg.a.x, seg.b.x) + pad, z: max(seg.a.z, seg.b.z) + pad)
            for row in low.row...high.row {
                for column in low.column...high.column {
                    flushCells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(index)
                }
            }
        }
    }

    /// Decision 1196: the drawn rail-top height of a flushed embedded surface
    /// track at `point` (horizontal match within ``reach``, vertical match
    /// within ``Map3DScene/Builder/embeddedFlushReach`` + 0.5 m so elevated
    /// viaducts above a street tram are never snapped down); `nil` if none.
    func embeddedRailY(at point: Map3DPoint) -> Float? {
        guard let near = flushCells[Self.key(x: point.x, z: point.z)] else { return nil }
        let verticalGuard = Map3DScene.Builder.embeddedFlushReach + 0.5
        var best: (distance: Float, y: Float)?
        for index in near {
            let seg = flushSegments[index]
            let dx = seg.b.x - seg.a.x, dz = seg.b.z - seg.a.z
            let squared = dx * dx + dz * dz
            guard squared > 1e-6 else { continue }
            let share = min(max(((point.x - seg.a.x) * dx + (point.z - seg.a.z) * dz) / squared, 0), 1)
            let on = seg.a + (seg.b - seg.a) * share
            let ox = point.x - on.x, oz = point.z - on.z
            let distance = (ox * ox + oz * oz).squareRoot()
            guard distance <= Self.reach, abs(point.y - on.y) <= verticalGuard else { continue }
            if best.map({ distance < $0.distance }) ?? true {
                best = (distance, on.y)
            }
        }
        return best?.y
    }
}
