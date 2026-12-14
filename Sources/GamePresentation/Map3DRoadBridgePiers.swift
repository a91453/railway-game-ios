import GameCore

// MARK: - Piers and girders

/// Decision 391: how a raised deck's girder and piers are drawn. One look
/// now, the road bridge's; the track's viaducts (NEXT_PRIORITIES 10f) can
/// take another through the same calls.
struct Map3DElevatedLook: Sendable {
    /// The girder under the deck, metres, and the parapet over its edges.
    let girderDepth: Float
    let parapet: Float
    /// A pier every `pierSpacing` metres: a column `column` square, under a
    /// cap `capHeight` high, `capShare` of the deck's width across and
    /// `capAlong` along it.
    let pierSpacing: Float
    let column: Float
    let capHeight: Float
    let capShare: Float
    let capAlong: Float
    let colour: UInt32
    let paint: Map3DPaint

    /// The reference city's road viaduct (`regionTiles`: its deck 1.6 m
    /// deep, a pier every 38 m under a cap 1.1 m high and 0.85 of its
    /// width); the column 2 m square, the parapet 1 m.
    static let roadBridge = Map3DElevatedLook(girderDepth: 1.6, parapet: 1, pierSpacing: 38, column: 2, capHeight: 1.1, capShare: 0.85,
                                              capAlong: 1.6, colour: Map3DPalette.concrete, paint: Map3DScene.Builder.concrete)
}

extension Map3DMesh {
    /// Decision 391: a girder `look.girderDepth` deep under `deck` (the
    /// deck's top along its middle) and `width` wide, with its parapets:
    /// along the lines of `parapets` on each side (left, right of the
    /// way), or the whole deck's when `nil`.
    mutating func addGirder(along deck: [Map3DPoint], width: Float, look: Map3DElevatedLook, parapets: [[[Map3DPoint]]]? = nil) {
        guard deck.count > 1 else { return }
        addRibbon(along: deck, width: width, lift: -0.04, depth: look.girderDepth, top: look.colour, side: look.colour,
                  topPaint: look.paint, sidePaint: look.paint)
        // Its underside, which the camera sees from the street.
        let across = Self.acrossDirections(deck)
        for index in 1..<deck.count {
            let drop = Map3DPoint(0, -0.04 - look.girderDepth, 0), half = width / 2
            let a = deck[index - 1] + drop, b = deck[index] + drop
            addQuad(a - across[index - 1] * half, b - across[index] * half, b + across[index] * half, a + across[index - 1] * half,
                    color: look.colour, paint: look.paint)
        }
        for (number, side) in [Float(-1), 1].enumerated() {
            for run in parapets?[number] ?? [deck] {
                addRibbon(along: run, width: 0.3, offset: side * (width / 2 - 0.15), lift: look.parapet, depth: look.parapet + 0.04,
                          top: look.colour, side: look.colour, topPaint: look.paint, sidePaint: look.paint)
            }
        }
    }
}

/// Decision 1417: the piers of a scene's road bridges, asked for as each
/// deck is laid and stood together once all are, so two decks side by side
/// (a road's two carriageways, mapped apart) stand on one pier.
///
/// Each deck stood a column every span under its own middle, whatever lay
/// beside it: where two carriageways are mapped nearer than their decks
/// are wide, two columns stood side by side under one deck, their caps
/// through each other. Two piers of decks running the same way (either
/// direction), at one height, within ``reach`` across and half a span
/// along are one now: a column as much wider as they stand apart, under
/// the middle of one cap that reaches as far as both caps did. A road's
/// pier is never one with a railway viaduct's: the two are set out and
/// cleared apart (a deck's pier keeps off the track, a viaduct's off the
/// roads).
struct Map3DRoadBridgePiers: Sendable {
    /// A pier asked for: its foot on the ground under the deck's middle,
    /// the deck's top there (the road's lift taken off), the way the deck
    /// runs, how wide the deck is, and the point whose chunk draws it (its
    /// stretch of the deck's).
    struct Request: Sendable {
        var foot: Map3DPoint
        var deckTop: Float
        var forward: Map3DPoint
        var width: Float
        var anchor: Map3DPoint
    }

    /// A pier as it stands: `column` across (a deck's own column, or one
    /// wider under two decks), under a cap `cap` across.
    struct Standing: Sendable {
        var foot: Map3DPoint
        var deckTop: Float
        /// The lower deck's top when it stands under two (the cap reaches
        /// from under the lower girder up to the higher), else `deckTop`.
        var lowTop: Float
        var forward: Map3DPoint
        var column: Float
        var cap: Float
        var anchor: Map3DPoint
        /// The requests it stands for: one, or the two it is shared by.
        var requests: [Int]
    }

    /// How far apart across two decks' piers are one, metres: a railway's
    /// (``Map3DViaduct/neighbourReach``), and from 1.5 m as a railway's
    /// (nearer is one deck drawn twice, or a link leaving it).
    static let reach: Float = Map3DViaduct.neighbourReach
    static let nearest: Float = 1.5
    /// How far the decks run from the same way, as a cosine: a railway's.
    static let parallel: Float = 0.9
    /// The requests by where they stand, metres a cell: three cells each
    /// way reach past half a span along and ``reach`` across.
    static let cell: Float = 24

    private(set) var requests: [Request] = []

    var isEmpty: Bool { requests.isEmpty }

    mutating func ask(_ request: Request) { requests.append(request) }

    static func key(_ p: Map3DPoint) -> Map3DScene.ChunkKey {
        Map3DScene.ChunkKey(column: Int((p.x / cell).rounded(.down)), row: Int((p.z / cell).rounded(.down)))
    }

    /// The piers as they stand, in the order asked: each request with the
    /// nearest along of those beside it (``reach``, ``parallel``, their
    /// decks' tops within a parapet's height, `look.parapet`, the measure
    /// two decks side by side are one deck by) as one pier, where a
    /// column that wide may stand at their middle (`ground`: the ground
    /// there, `nil` by the track, in a cutting or under a landmark
    /// bridge) with room under its cap; else each its own, as it was.
    func standing(look: Map3DElevatedLook, ground: (_ foot: Map3DPoint, _ column: Float) -> Float?) -> [Standing] {
        var cells: [Map3DScene.ChunkKey: [Int]] = [:]
        for (index, request) in requests.enumerated() { cells[Self.key(request.foot), default: []].append(index) }
        var used = [Bool](repeating: false, count: requests.count)
        var stood: [Standing] = []
        for (index, request) in requests.enumerated() where !used[index] {
            used[index] = true
            let alone = Standing(foot: request.foot, deckTop: request.deckTop, lowTop: request.deckTop, forward: request.forward, column: look.column,
                                 cap: request.width * look.capShare, anchor: request.anchor, requests: [index])
            guard let forward = Map3DPoint(request.forward.x, 0, request.forward.z).normalized else {
                stood.append(alone)
                continue
            }
            let across = Map3DPoint(-forward.z, 0, forward.x)
            var pair: (index: Int, lateral: Float, ahead: Float)?
            let home = Self.key(request.foot)
            for dc in -1...1 {
                for dr in -1...1 {
                    for other in cells[Map3DScene.ChunkKey(column: home.column + dc, row: home.row + dr)] ?? [] where !used[other] {
                        let candidate = requests[other]
                        guard abs(candidate.deckTop - request.deckTop) < look.parapet,
                              let way = Map3DPoint(candidate.forward.x, 0, candidate.forward.z).normalized,
                              abs(way.x * forward.x + way.z * forward.z) >= Self.parallel else { continue }
                        let offset = candidate.foot - request.foot
                        let lateral = offset.x * across.x + offset.z * across.z, ahead = abs(offset.x * forward.x + offset.z * forward.z)
                        guard abs(lateral) >= Self.nearest, abs(lateral) <= Self.reach, ahead <= look.pierSpacing / 2,
                              ahead < (pair?.ahead ?? .infinity) else { continue }
                        pair = (other, lateral, ahead)
                    }
                }
            }
            guard let pair else {
                stood.append(alone)
                continue
            }
            // One cap as far as both reached, and the column under its
            // middle, as much wider as the two stood apart.
            let other = requests[pair.index]
            let low = min(-request.width * look.capShare / 2, pair.lateral - other.width * look.capShare / 2)
            let high = max(request.width * look.capShare / 2, pair.lateral + other.width * look.capShare / 2)
            let between = (request.foot + other.foot) * 0.5
            let middle = between + across * ((low + high) / 2 - pair.lateral / 2)
            let column = look.column + abs(pair.lateral)
            let lowTop = min(request.deckTop, other.deckTop)
            guard let level = ground(middle, column), lowTop - 0.04 - look.girderDepth - look.capHeight - level > 0.3 else {
                stood.append(alone)
                continue
            }
            used[pair.index] = true
            stood.append(Standing(foot: Map3DPoint(middle.x, level, middle.z), deckTop: max(request.deckTop, other.deckTop), lowTop: lowTop,
                                  forward: request.forward, column: column, cap: high - low, anchor: request.anchor,
                                  requests: [index, pair.index]))
        }
        return stood
    }
}

extension Map3DMesh {
    /// Decision 391: a pier from `pier.foot` (on the ground) up to the
    /// girder under a deck at `pier.deckTop`, facing `pier.forward` (along
    /// the deck): a column under a cap. Decision 1417: one under two decks
    /// a column `pier.column` across under one cap `pier.cap` across, from
    /// under the lower deck's girder up to the higher's; a deck's own the
    /// same boxes as before.
    @discardableResult
    mutating func addPier(_ pier: Map3DRoadBridgePiers.Standing, look: Map3DElevatedLook) -> Bool {
        let under = pier.lowTop - 0.04 - look.girderDepth
        let cap = under - look.capHeight
        guard cap - pier.foot.y > 0.3 else { return false }
        addBox(base: pier.foot, forward: pier.forward, length: look.column, width: pier.column, height: cap - pier.foot.y, top: look.colour,
               side: look.colour, frontPaint: look.paint, flankPaint: look.paint, capped: false)
        addBox(base: Map3DPoint(pier.foot.x, cap, pier.foot.z), forward: pier.forward, length: look.capAlong, width: pier.cap,
               height: look.capHeight + (pier.deckTop - pier.lowTop), top: look.colour, side: look.colour, frontPaint: look.paint,
               flankPaint: look.paint)
        return true
    }
}

extension Map3DScene.Builder {
    /// Decision 391: under each raised road of `roads` (a bridge's deck, or
    /// a ramp onto one), what holds it up: a girder and piers where it
    /// stands clear of the ground, walls down to the ground where it is
    /// lower. Each tile's share, laid every ``raisedStep`` metres from the
    /// road's first point and a pier every ``Map3DElevatedLook/pierSpacing``
    /// from it, so a chunk built apart draws what the whole scene does.
    ///
    /// Decision 1417: the piers are asked for as the decks are laid and
    /// stood once all are (``Map3DRoadBridgePiers``), two decks' side by
    /// side as one.
    mutating func addRoadBridges(_ roads: [Map3DBaseMap.Road], look: Map3DElevatedLook = .roadBridge) {
        guard !state.roadBridges.isEmpty || !state.roadGrade.isEmpty else { return }
        typealias Point = Map3DBaseMap.Point
        var piers = Map3DRoadBridgePiers()
        for road in roads where road.points.count >= 2 {
            let xs = road.points.map(\.x), zs = road.points.map(\.z)
            guard nearRaisedRoad(from: Point(x: xs.min()!, z: zs.min()!), to: Point(x: xs.max()!, z: zs.max()!)) else { continue }
            let width = road.kind.width(ramp: road.isRamp) + (road.isRamp ? 0 : 2 * Self.sidewalk(of: road.kind))
            let lift = Self.lift(of: road.kind)
            // The road's middle every step, at its height, and whether it
            // is a deck clear of the ground there.
            struct Sample { let at: Point; let top: Map3DPoint; let rise: Float; let clear: Bool; let travelled: Double; let corner: Bool }
            var samples: [Sample] = []
            var travelled = 0.0
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                defer { travelled += length }
                guard length > 0.01 else { continue }
                let along = (x: dx / length, z: dz / length)
                let steps = max(1, Int((length / Self.raisedStep).rounded(.up)))
                for step in (samples.isEmpty ? 0 : 1)...steps {
                    let t = Double(step) / Double(steps)
                    let p = Point(x: a.x + dx * t, z: a.z + dz * t)
                    let raised = roadRise(at: p, along: along, onDeck: road.bridgeLevel > 0)
                    // Decision 865: on the road's bed.
                    let top = Map3DPoint(Float(p.x), roadGround(at: p, along: along, onDeck: road.bridgeLevel > 0) + lift + raised.rise, Float(p.z))
                    samples.append(Sample(at: p, top: top, rise: raised.rise, clear: raised.onBridge && raised.rise >= look.girderDepth + 0.5,
                                          travelled: travelled + length * t, corner: step == steps))
                }
            }
            // A parapet or wall on each side (left, right of the way) only
            // where no other road lies beside it at its height.
            let across = Map3DMesh.acrossDirections(samples.map(\.top))
            var open = [[Bool]](repeating: [true, true], count: samples.count)
            for (number, sample) in samples.enumerated() where sample.rise > 0.05 {
                for (index, side) in [Float(-1), 1].enumerated() {
                    let probe = sample.top + across[number] * (side * (width / 2 + Map3DRoadBridges.beside))
                    open[number][index] = !roadBeside(Point(x: Double(probe.x), z: Double(probe.z)), of: sample.at, at: sample.top.y, within: look.parapet)
                }
            }
            // Runs of the same kind in the same chunk, each step's middle
            // in the road's tile.
            var index = 1
            while index < samples.count {
                let a = samples[index - 1], b = samples[index]
                let middle = Point(x: (a.at.x + b.at.x) / 2, z: (a.at.z + b.at.z) / 2)
                guard a.rise > 0.05 || b.rise > 0.05, Map3DRoadMarkings.inside(middle, road.bounds) else {
                    index += 1
                    continue
                }
                let clear = a.clear && b.clear
                let chunk = key(of: Map3DPoint(Float(middle.x), 0, Float(middle.z)))
                var run = [a, b]
                index += 1
                while index < samples.count {
                    let c = samples[index - 1], d = samples[index]
                    let next = Point(x: (c.at.x + d.at.x) / 2, z: (c.at.z + d.at.z) / 2)
                    guard c.rise > 0.05 || d.rise > 0.05, (c.clear && d.clear) == clear, Map3DRoadMarkings.inside(next, road.bounds),
                          key(of: Map3DPoint(Float(next.x), 0, Float(next.z))) == chunk else { break }
                    run.append(d)
                    index += 1
                }
                // The girder and walls only where the deck or the ground
                // bends (``bends(_:)``), at the road's corners and the run's
                // ends: a straight stretch is one piece.
                let first = index - run.count
                func bent(_ number: Int) -> Bool {
                    let sample = samples[number]
                    let ground = sample.top.y - lift - sample.rise
                    return Self.bendScales.contains { scale in
                        guard number % scale == 0 else { return false }
                        guard number >= scale, number + scale < samples.count else { return true }
                        let before = samples[number - scale], after = samples[number + scale]
                        return Self.bends([before.top.y, sample.top.y, after.top.y])
                            || Self.bends([before.top.y - lift - before.rise, ground, after.top.y - lift - after.rise])
                    }
                }
                func laid(_ part: [Int]) -> [Map3DPoint] {
                    part.indices.filter { $0 == 0 || $0 == part.count - 1 || run[part[$0]].corner || bent(first + part[$0]) }.map { run[part[$0]].top }
                }
                let line = laid(Array(run.indices))
                // Each side's parapet or walls (left, right of the way) on
                // the stretches of the run where it stands, each laid as the
                // girder is; walls only a parapet's height or more over the
                // ground: lower, the road meets the ground it lies on.
                let barriers: [[[Map3DPoint]]] = (0..<2).map { side in
                    var stretches: [[Int]] = [], stretch: [Int] = []
                    for number in run.indices {
                        if open[first + number][side] && (clear || run[number].rise >= look.parapet) {
                            stretch.append(number)
                        } else {
                            if stretch.count > 1 { stretches.append(stretch) }
                            stretch = []
                        }
                    }
                    if stretch.count > 1 { stretches.append(stretch) }
                    return stretches.map(laid)
                }
                if clear {
                    var built = Map3DMesh()
                    built.addGirder(along: line, width: width, look: look, parapets: barriers)
                    // A pier wherever the road's way from its first point
                    // passes a spacing's middle, clear of the track.
                    let spacing = Double(look.pierSpacing)
                    for (c, d) in zip(run, run.dropFirst()) {
                        let mark = ((c.travelled / spacing - 0.5).rounded(.up) + 0.5) * spacing
                        guard mark < d.travelled || (mark == d.travelled && d.travelled == run.last!.travelled) else { continue }
                        let share = Float((mark - c.travelled) / max(d.travelled - c.travelled, 1e-9))
                        let top = c.top + (d.top - c.top) * share
                        // Decision 869: none under a deck its cables carry.
                        // Decision 944: nor under a landmark bridge's deck,
                        // which has its own.
                        guard let ground = roadPierGround(x: top.x, z: top.z, column: look.column) else { continue }
                        // Decision 1417: stood with the rest, once every
                        // deck is laid.
                        piers.ask(Map3DRoadBridgePiers.Request(foot: Map3DPoint(top.x, ground, top.z), deckTop: top.y - lift, forward: d.top - c.top,
                                                               width: width, anchor: Map3DPoint(Float(middle.x), 0, Float(middle.z))))
                    }
                    mesh(at: Map3DPoint(Float(middle.x), 0, Float(middle.z))) { $0.append(built) }
                    // Decision 1400: a clear night lends the overhead map only near one.
                    markRaisedDeck(along: line)
                } else {
                    addRampWalls(barriers, at: line[line.count / 2], width: width, look: look)
                }
            }
        }
        addRoadBridgePiers(piers, look: look)
    }

    /// The open ground under a road bridge's column at (`x`, `z`).
    /// No column stands by the track, in a rail, motorway or surveyed
    /// roadbed cutting, or under a suspension or landmark bridge.
    mutating func roadPierGround(x: Float, z: Float, column: Float) -> Float? {
        guard !nearTrack(x: x, z: z, within: column / 2 + 3),
              cutting(at: Map3DBaseMap.Point(x: Double(x), z: Double(z))) == nil,
              !hangsFromCables(x: x, z: z),
              !standsOnArchBridge(x: x, z: z) else { return nil }
        return openGround(x: x, z: z)
    }

    /// Decision 1417: `piers` stood (``Map3DRoadBridgePiers/standing(look:ground:)``),
    /// each in the chunk of its stretch of the deck.
    mutating func addRoadBridgePiers(_ piers: Map3DRoadBridgePiers, look: Map3DElevatedLook) {
        guard !piers.isEmpty else { return }
        let standing = piers.standing(look: look) { foot, column in roadPierGround(x: foot.x, z: foot.z, column: column) }
        // By the chunk that draws each, in the order they first come.
        var order: [Map3DScene.ChunkKey] = []
        var built: [Map3DScene.ChunkKey: (at: Map3DPoint, mesh: Map3DMesh)] = [:]
        for pier in standing {
            let chunk = key(of: pier.anchor)
            if built[chunk] == nil {
                order.append(chunk)
                built[chunk] = (pier.anchor, Map3DMesh())
            }
            if built[chunk]?.mesh.addPier(pier, look: look) == true {
                state.elevated.roadBridgePiers.append(pier.foot)
            }
        }
        for chunk in order {
            guard let part = built[chunk], !part.mesh.vertices.isEmpty else { continue }
            mesh(at: part.at) { $0.append(part.mesh) }
        }
    }

    /// Decision 391: the walls of a ramp (or a low deck) along the lines
    /// of `sides` (left, right of the way), its top's middle, from its
    /// edges down into the open ground, in the chunk `at` is in.
    mutating func addRampWalls(_ sides: [[[Map3DPoint]]], at: Map3DPoint, width: Float, look: Map3DElevatedLook) {
        var built = Map3DMesh()
        for (lines, side) in zip(sides, [Float(-1), 1]) {
            for line in lines where line.count > 1 {
                let across = Map3DMesh.acrossDirections(line)
                let edges = line.indices.map { line[$0] + across[$0] * (side * width / 2) + Map3DPoint(0, -0.04, 0) }
                let feet = edges.map { Map3DPoint($0.x, openGround(x: $0.x, z: $0.z) - 0.3, $0.z) }
                state.elevated.rampWallFeet.append(contentsOf: feet)
                for index in 1..<line.count {
                    // Facing out from the road.
                    let (a, b) = side > 0 ? (index - 1, index) : (index, index - 1)
                    built.addQuad(feet[a], feet[b], edges[b], edges[a], color: look.colour, paint: look.paint)
                }
            }
        }
        guard !built.vertices.isEmpty else { return }
        mesh(at: at) { $0.append(built) }
    }

    /// Decision 391: whether scene point (`x`, `z`) lies within `within`
    /// metres of the track out of a tunnel, seen from above.
    func nearTrack(x: Float, z: Float, within: Float) -> Bool {
        let low = Map3DTrackCover.key(x: x - within, z: z - within), high = Map3DTrackCover.key(x: x + within, z: z + within)
        for row in low.row...high.row {
            for column in low.column...high.column {
                for index in trackCover.cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                    let piece = trackCover.pieces[index]
                    guard !piece.isTunnel else { continue }
                    let on = Map3DRoadBridges.nearest(Map3DBaseMap.Point(x: Double(x), z: Double(z)), Map3DBaseMap.Point(x: Double(piece.a.x), z: Double(piece.a.z)),
                                                      Map3DBaseMap.Point(x: Double(piece.b.x), z: Double(piece.b.z)))
                    if on.distance <= Double(within) { return true }
                }
            }
        }
        return false
    }
}
