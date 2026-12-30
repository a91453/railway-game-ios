import GameCore

// Decision 2407: the Android map's viaduct piers keep off the track under
// them, as iOS's do (`Map3DPierTracks` there): moved along their own line,
// or made a portal over the track.

/// The company's track in the open round the scene's centre, asked for what
/// lies under a pier.
struct Scene3DPierTracks {
    /// Half the room a train running through needs, seen from above, metres.
    static let halfGauge: Float = 1.9
    /// Half a lower viaduct's deck, metres, and how far a pier keeps off it.
    static let halfDeck: Float = 2.8
    static let besideDeck: Float = 0.2
    /// How far under a pier's top the rails must lie to be under its deck,
    /// metres.
    static let under: Float = 1
    /// How far along its line a pier is moved at a time, and how far out a
    /// portal's leg reaches at most, metres.
    static let step: Float = 1
    static let portalReach: Float = 16
    /// Half a pier's foot along its line and across it, half a portal's
    /// leg, and its beam's height, metres.
    static let pier: (along: Float, across: Float) = (0.9, 1.5)
    static let leg: Float = 0.8
    static let beam: Float = 1.2
    static let cell: Float = 64

    /// Where a pier stands: how far along the line from the place asked
    /// for, and a portal's legs, as far left and right of it.
    struct Place: Equatable {
        var moved: Float = 0
        var legs: Legs?
        struct Legs: Equatable { let left: Float, right: Float }
    }

    struct Piece {
        let a: Point, b: Point
        let half: Float
    }
    struct Point { let x: Float, y: Float, z: Float }
    private struct Cell: Hashable { let column: Int, row: Int }

    private(set) var pieces: [Piece] = []
    private var cells: [Cell: [Int]] = [:]

    private static func cell(_ x: Float, _ z: Float) -> Cell {
        Cell(column: Int((x / cell).rounded(.down)), row: Int((z / cell).rounded(.down)))
    }

    mutating func add(_ a: Point, _ b: Point, half: Float) {
        // The furthest a piece reaches a pier's middle from.
        let pad = half + Self.pier.across + Self.pier.along
        let low = Self.cell(min(a.x, b.x) - pad, min(a.z, b.z) - pad), high = Self.cell(max(a.x, b.x) + pad, max(a.z, b.z) + pad)
        for row in low.row...high.row {
            for column in low.column...high.column { cells[Cell(column: column, row: row), default: []].append(pieces.count) }
        }
        pieces.append(Piece(a: a, b: b, half: half))
    }

    /// Whether a box `along` by `across` each way from (`x`, `z`), its
    /// length along level unit `forward`, its top at `top`, stands on
    /// track under it.
    func stands(x: Float, z: Float, top: Float, forward: (x: Float, z: Float), along: Float, across: Float) -> Bool {
        for index in cells[Self.cell(x, z)] ?? [] {
            let piece = pieces[index]
            let dx = piece.b.x - piece.a.x, dz = piece.b.z - piece.a.z, squared = dx * dx + dz * dz
            let share = squared > 0 ? min(max(((x - piece.a.x) * dx + (z - piece.a.z) * dz) / squared, 0), 1) : 0
            guard piece.a.y + (piece.b.y - piece.a.y) * share < top - Self.under else { continue }
            let ox = x - piece.a.x - dx * share, oz = z - piece.a.z - dz * share, off = (ox * ox + oz * oz).squareRoot()
            var reach = max(along, across)
            if off > 1e-4 {
                let nx = ox / off, nz = oz / off
                reach = abs(nx * forward.x + nz * forward.z) * along + abs(nz * forward.x - nx * forward.z) * across
            }
            if off < piece.half + reach { return true }
        }
        return false
    }

    /// Where the pier asked for at (`x`, `z`), its top at `top`, stands on a
    /// stretch that runs `room` metres each way from there along level unit
    /// `forward`: there; the nearest place along it off the track under it;
    /// a portal over that track; there, where none is.
    func place(x: Float, z: Float, top: Float, forward: (x: Float, z: Float), room: Float) -> Place {
        func isClear(_ moved: Float) -> Bool {
            !stands(x: x + forward.x * moved, z: z + forward.z * moved, top: top, forward: forward, along: Self.pier.along, across: Self.pier.across)
        }
        guard !isClear(0) else { return Place() }
        var moved = Self.step
        while moved <= room {
            for way in [moved, -moved] where isClear(way) { return Place(moved: way) }
            moved += Self.step
        }
        func leg(_ side: Float) -> Float? {
            var out = Self.leg
            while out <= Self.portalReach {
                if !stands(x: x - forward.z * side * out, z: z + forward.x * side * out, top: top, forward: forward, along: Self.leg, across: Self.leg) { return out }
                out += 0.5
            }
            return nil
        }
        guard let left = leg(-1), let right = leg(1) else { return Place() }
        return Place(legs: Place.Legs(left: left, right: right))
    }
}

extension Scene3DBuilder {
    /// Decision 2407: `world`'s track in the open that passes within
    /// `reach` metres of (`centerX`, `centerZ`), its rails as high as
    /// `addTracks` lays them.
    static func pierTracks(world: GameWorld, origin: (x: Double, y: Double), centerX: Float, centerZ: Float, reach: Float) -> Scene3DPierTracks {
        var tracks = Scene3DPierTracks()
        for edge in world.network.edges {
            guard let geometry = world.trackGeometry(of: edge.id) else { continue }
            let spans = edge.sectionSpans
            for index in 1..<max(geometry.points.count, 1) {
                let p = geometry.points[index - 1], q = geometry.points[index]
                let ax = Float((Double(p.x) - origin.x) / unitsPerMetre), az = Float((Double(p.y) - origin.y) / unitsPerMetre)
                let bx = Float((Double(q.x) - origin.x) / unitsPerMetre), bz = Float((Double(q.y) - origin.y) / unitsPerMetre)
                guard min(ax, bx) <= centerX + reach, max(ax, bx) >= centerX - reach,
                      min(az, bz) <= centerZ + reach, max(az, bz) >= centerZ - reach else { continue }
                let middle = (geometry.distances[index - 1] + geometry.distances[index]) / 2
                let kind = (spans.first { middle >= $0.start && middle <= $0.end } ?? spans.first)?.kind ?? .surface
                guard kind != .tunnel else { continue }
                let groundA = groundHeightMetres(world: world, worldX: Double(p.x), worldY: Double(p.y))
                let groundB = groundHeightMetres(world: world, worldX: Double(q.x), worldY: Double(q.y))
                let ay = max(Float(Double(p.z) / unitsPerMetre) + railLift, groundA + 0.45)
                let by = max(Float(Double(q.z) / unitsPerMetre) + railLift, groundB + 0.45)
                let raised = kind == .viaduct || kind == .bridge || ay - groundA > 3.5 || by - groundB > 3.5
                tracks.add(Scene3DPierTracks.Point(x: ax, y: ay, z: az), Scene3DPierTracks.Point(x: bx, y: by, z: bz),
                           half: raised ? Scene3DPierTracks.halfDeck + Scene3DPierTracks.besideDeck : Scene3DPierTracks.halfGauge)
            }
        }
        return tracks
    }
}

extension Scene3DMesh {
    /// Decision 2407: a portal over the track under a viaduct: a leg each
    /// side of it and a beam between them under the deck.
    mutating func addPierPortal(x: Float, z: Float, top: Float, bottom: Float, forward: (x: Float, z: Float), yaw: Float,
                               legs: Scene3DPierTracks.Place.Legs) {
        let half = Scene3DPierTracks.leg, under = top - Scene3DPierTracks.beam
        // The line's way left to right.
        let across = (x: -forward.z, z: forward.x)
        for out in [-legs.left, legs.right] {
            addBox(cx: x + across.x * out, cz: z + across.z * out, halfW: half, halfD: half, y0: bottom, y1: under, yaw: yaw,
                   wallColor: Scene3DPalette.pier, roofColor: Scene3DPalette.concrete, wallSurface: .concrete, roofSurface: .concrete)
        }
        let middle = (legs.right - legs.left) / 2
        addBox(cx: x + across.x * middle, cz: z + across.z * middle, halfW: Scene3DPierTracks.pier.along, halfD: (legs.left + legs.right) / 2 + half,
               y0: under, y1: top, yaw: yaw, wallColor: Scene3DPalette.pier, roofColor: Scene3DPalette.concrete,
               wallSurface: .concrete, roofSurface: .concrete)
    }
}
