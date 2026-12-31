import GameCore

// Decision 1051 (the road and rail height plan, phase 2, the owner on
// 2026-11-29: 「規則分開，查高共用」): one place answers "where is the
// ground, or the road, at this point".
//
// The height audits of 2026-11-29 (the private assets repository's
// `docs/audits/height-placement-2026-11-29/` and
// `docs/audits/road-height-placement-2026-11-29/`) found half their faults
// in things that each asked for a height their own way: the street
// furniture on the road's bed, a tunnel's mouth on the drawn ground, a
// parked scooter on the ground under its house's middle, the tram's rails
// and the street they run in each on its own. Four surfaces carry what
// stands on the map, and this layer answers for all four:
//
// - the **terrain**, the 64 m grid as the scene draws it
//   (``Map3DScene/Builder/drawnGround(x:z:)``);
// - a **roadbed**, a road's level bed over it
//   (``Map3DScene/Builder/roadGround(at:along:onDeck:beyond:)``, decision 865);
// - a **deck**, a road's bridge or its ramp up to one
//   (``Map3DScene/Builder/roadRise(at:along:onDeck:)``, decision 391);
// - a **cutting**, a trench the track or a motorway runs in
//   (``Map3DScene/Builder/cutting(at:)``, decisions 375 and 834; what
//   stands beside the track reads the ground with the trenches cut
//   out of it, ``Map3DScene/Builder/openGround(x:z:)``);
//
// and ``Map3DScene/Builder/roadSurface(at:along:onDeck:)`` says which of
// them a road is on and at what height. Where a road meets the track is
// registered and ruled in ``Map3DCrossings``.
//
// What it does not share is each one's rules: a line's ruling grade and a
// road class's grade, a gauge and a lane, a train's clearance and a
// lorry's stay where they were (``Map3DRoadBridges/grade(_:)``,
// ``Map3DRoadBed``, ``Map3DRoadGrade``, the track's own laying). This
// step moved the lookups here as they were, so every scene builds as it
// did (the digest ``Map3DMapLoadReportTests`` prints is the same before
// and after); the later phases (piers off the roads, clearance under the
// track, the tram's street, the platforms, the street furniture, the
// tunnel mouths) read their heights from it.
//
// Phase 4 (STREET-FURNITURE-FOOT, decision 865's later note of
// 2026-11-29): what stands beside a road asks
// ``Map3DScene/Builder/roadside(at:onDeck:)``, which answers with what
// the scene draws at the spot (the highest road's pavement, the ground
// beside a lane, a road's lanes), not with the nearest road's bed.

/// Decision 1051: the surfaces things stand on in the 3D scene.
enum Map3DSurfaces {
    /// Which surface a point is on.
    enum Kind: Hashable, Sendable, CaseIterable {
        /// The drawn ground, the 64 m grid.
        case terrain
        /// A road's bed: level across the road, filled over the ground.
        case roadbed
        /// A road's bridge deck, or a road lifted over the track.
        case deck
        /// A trench: the track's (decision 375) or a motorway's
        /// (decision 834), the road or the rails under the ground.
        case cutting
    }

    /// A surface's height at a point, metres over the sea, and which it
    /// is.
    struct Surface: Equatable, Sendable {
        let height: Float
        let kind: Kind
    }

    /// Where a thing beside a road stands
    /// (``Map3DScene/Builder/roadside(at:onDeck:)``).
    struct Roadside: Sendable {
        /// The height of its foot, metres over the sea.
        let height: Float
        /// The drawn ground under it where that lies a wall's height or
        /// more under its foot (it stands beside a filled road's wall, off
        /// the bed): what carries it has to come up from there.
        let ground: Float?
        /// In a road's lanes: how far inside their edge, metres, and the
        /// level way out of them.
        let lane: (inside: Double, out: Map3DBaseMap.Point)?
    }
}

extension Map3DScene.Builder {
    // MARK: Terrain

    /// The height of the ground as the scene draws it at scene point
    /// (`x`, `z`): the 64 m grid's corners, each square split from its
    /// north-west corner to its south-east one as ``addGround()``'s
    /// quads are.
    /// Decision 1051: moved here as it was from `Map3DSceneGround.swift`.
    mutating func drawnGround(x: Float, z: Float) -> Float {
        let cell = Double(Land.cellLength)
        let worldX = originX + Double(x) * Self.metre, worldY = originY + Double(z) * Self.metre
        let column = Int((worldX / cell).rounded(.down)), row = Int((worldY / cell).rounded(.down))
        let fx = Float(worldX / cell - Double(column)), fy = Float(worldY / cell - Double(row))
        let a = groundCorner(row: row, column: column), b = groundCorner(row: row + 1, column: column)
        let c = groundCorner(row: row + 1, column: column + 1), d = groundCorner(row: row, column: column + 1)
        // a (0, 0), b (0, 1), c (1, 1), d (1, 0) in (fx, fy): the
        // triangles a b c and a c d.
        return fy >= fx ? a + fx * (c - b) + fy * (b - a) : a + fx * (d - a) + fy * (c - d)
    }

    // MARK: Roadbed

    /// Decision 865: what a road's things stand on at level point `p`: its
    /// bed (``Map3DRoadBed/level(at:along:onDeck:beyond:)``), and the drawn
    /// ground where no road's bed reaches.
    /// Decision 1051: moved here as it was from `Map3DRoadBed.swift`.
    mutating func roadGround(at p: Map3DBaseMap.Point, along: (x: Double, z: Double)? = nil, onDeck: Bool, beyond: Double = 0.5) -> Float {
        if let bed = state.roadBed.level(at: p, along: along, onDeck: onDeck, beyond: beyond) { return bed }
        return drawnGround(x: Float(p.x), z: Float(p.z))
    }

    // MARK: Beside a road

    /// Decision 865's later note (STREET-FURNITURE-FOOT, the height
    /// plan's phase 4): where a thing beside a road (a light, a signal, a
    /// pole, a stop) stands at level point `p`, as the scene draws it
    /// there:
    ///
    /// - where a road's bed reaches, on the highest thing the roads draw
    ///   (``Map3DRoadBed/tops(at:onDeck:)``, each raised as its road is,
    ///   ``roadRise(at:along:onDeck:)``), a pavement; in a road's lanes
    ///   it says so (``Map3DSurfaces/Roadside/lane``), and what stands
    ///   there steps out of them or is left out; `nil` on a road raised
    ///   to a bridge (decision 391: none on a bridge or its ramp), but a
    ///   road raised ``overhead`` or more is passed over, and what stands
    ///   there stands under it;
    /// - off every bed, on the drawn ground: a lane or a service road has
    ///   no pavement, and what stands beside one stood 0.26 m over its
    ///   bed in the air; but beside a bed a wall's height
    ///   (``Map3DRoadBed/wall``) or more over the ground there, at the
    ///   road's height still, on a plinth from the ground
    ///   (``Map3DSurfaces/Roadside/ground``), so a signal is not metres
    ///   under the road it faces;
    /// - `nil` in a cutting off every bed, where the ground is not drawn.
    ///
    /// On a map with no beds (the seeded streets) the pavements lie on
    /// the ground, and so does this.
    mutating func roadside(at p: Map3DBaseMap.Point, onDeck: Bool) -> Map3DSurfaces.Roadside? {
        let ground = drawnGround(x: Float(p.x), z: Float(p.z))
        guard !state.roadBed.isEmpty else { return .init(height: ground + Self.sidewalkLift, ground: nil, lane: nil) }
        // Each road at its own height, raised as its middle is there (a
        // strip is as high across as its middle): the highest is what
        // shows. Past a road's end only where no road runs beside the
        // spot: the strip's last half width leans toward the road that
        // goes on from it, whose height is the one there.
        var top: (height: Float, rise: Float, lane: (inside: Double, out: Map3DBaseMap.Point)?)?
        let tops = state.roadBed.tops(at: p, onDeck: onDeck)
        let beside = tops.contains { !$0.past }
        for one in tops where !one.past || !beside {
            let rise = roadRise(at: one.on, along: one.way, onDeck: onDeck).rise
            // A road raised clear over the street is a deck overhead:
            // what stands here stands under it (decision 607).
            guard rise < Self.overhead else { continue }
            if let top, one.height + rise <= top.height { continue }
            top = (one.height + rise, rise, one.lane)
        }
        if let top {
            // Decision 391: none on a bridge or its ramp.
            guard top.rise < Self.propRise else { return nil }
            return .init(height: top.height, ground: nil, lane: top.lane)
        }
        guard onDeck || cutting(at: p, includeRoadBeds: false) == nil else { return nil }
        if let found = state.roadBed.found(at: p, along: nil, onDeck: onDeck, beyond: Self.besideBed) {
            let piece = state.roadBed.pieces[found.piece]
            let a = piece.points[found.index - 1], b = piece.points[found.index]
            let length = ((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z)).squareRoot()
            let on = Map3DRoadBridges.nearest(p, a, b).point
            let rise = roadRise(at: on, along: ((b.x - a.x) / length, (b.z - a.z) / length), onDeck: onDeck).rise
            let level = found.level + rise + Self.sidewalkLift
            if rise < Self.propRise, level - ground >= Map3DRoadBed.wall { return .init(height: level, ground: ground, lane: nil) }
        }
        return .init(height: ground, ground: nil, lane: nil)
    }

    /// A road raised this far over its bed, metres, is a deck overhead
    /// to what stands on the street below it (a road's clearance); one
    /// raised less (a ramp on its way up) leaves no room, and nothing
    /// stands there.
    static let overhead: Float = 4.5
    /// How far past a bed's edge what stands beside a road is still that
    /// road's, metres (as ``Map3DRoadBed``'s cells reach).
    static let besideBed = 2.5
    /// How far inside a road's lanes a piece of street furniture may be
    /// planned and still step out to their edge, metres; further in, it
    /// is left out.
    static let laneStep = 2.0
    /// How far past the lanes' edge it steps, metres.
    static let laneShoulder = 0.3

    /// Decision 865's later note (STREET-FURNITURE-FOOT): the foot of a
    /// piece of street furniture planned at level point `p`
    /// (``roadside(at:onDeck:)``): on the pavement or the ground there;
    /// planned in a road's lanes (another road's, where two run close or
    /// meet askew), stepped out to their edge, at most twice and
    /// ``laneStep`` each; beside a filled road's wall, on a plinth this
    /// draws. `nil` where it cannot stand: deep in a road, in a cutting,
    /// or (decision 2288) in the base map's water.
    mutating func furnitureFoot(at p: Map3DBaseMap.Point, onDeck: Bool) -> Map3DPoint? {
        var at = p
        for _ in 0...2 {
            guard let side = roadside(at: at, onDeck: onDeck) else { return nil }
            if let lane = side.lane {
                guard lane.inside <= Self.laneStep else { return nil }
                let step = lane.inside + Self.laneShoulder
                at = Map3DBaseMap.Point(x: at.x + lane.out.x * step, z: at.z + lane.out.z * step)
                continue
            }
            let foot = Map3DPoint(Float(at.x), side.height, Float(at.z))
            guard !isOverWater(foot) else { return nil }
            if side.ground != nil { addFurniturePlinth(under: foot, onDeck: onDeck) }
            return foot
        }
        return nil
    }

    /// The plinth under a piece of street furniture standing at `foot`
    /// beside a filled road's wall: a block in the wall's concrete from
    /// the wall's face out past the foot, down into the ground.
    private mutating func addFurniturePlinth(under foot: Map3DPoint, onDeck: Bool, look: Map3DElevatedLook = .roadBridge) {
        let p = Map3DBaseMap.Point(x: Double(foot.x), z: Double(foot.z))
        guard let found = state.roadBed.found(at: p, along: nil, onDeck: onDeck, beyond: Self.besideBed) else { return }
        let piece = state.roadBed.pieces[found.piece]
        let near = Map3DRoadBridges.nearest(p, piece.points[found.index - 1], piece.points[found.index])
        guard near.distance > piece.half else { return }
        let out = (x: (p.x - near.point.x) / near.distance, z: (p.z - near.point.z) / near.distance)
        // From a little inside the bed's edge to 0.3 m past the foot.
        let inner = piece.half - 0.05, outer = near.distance + 0.3
        let middle = Map3DBaseMap.Point(x: near.point.x + out.x * (inner + outer) / 2, z: near.point.z + out.z * (inner + outer) / 2)
        let length: Float = 0.6, width = Float(outer - inner)
        var low = Float.infinity
        for (across, along) in [(inner, -0.3), (inner, 0.3), (outer, -0.3), (outer, 0.3)] {
            low = min(low, drawnGround(x: Float(near.point.x + out.x * across - out.z * along), z: Float(near.point.z + out.z * across + out.x * along)))
        }
        let base = Map3DPoint(Float(middle.x), low - 0.1, Float(middle.z))
        let kept = sizing
        if target == .base { sizing = Map3DFarDetail.roadMarkings }
        defer { sizing = kept }
        mesh(at: foot) {
            $0.addBox(base: base, forward: Map3DPoint(Float(-out.z), 0, Float(out.x)), length: length, width: width, height: foot.y - base.y,
                      top: look.colour, side: look.colour, topPaint: look.paint, frontPaint: look.paint, flankPaint: look.paint)
        }
    }

    // MARK: Cutting

    /// Decision 1051: the trench holding level point `p`, the track's
    /// (decision 375) before a motorway's (decision 834): the height of
    /// its floor there (``Map3DTrenches/Section/floorHeight``, run
    /// between its two sections) and the way its track or road runs;
    /// `nil` outside every trench. Its ring reaches its rims, so `p` may
    /// be on a slope over the floor.
    func cutting(at p: Map3DBaseMap.Point, includeRoadBeds: Bool = true) -> (floor: Float, along: Map3DPoint, ofTrack: Bool)? {
        var list: [(Map3DTrenches, Bool)] = [(trackCover.trenches, true), (state.roadGrade.cuts, false)]
        if includeRoadBeds { list.append((state.roadBed.cuts, false)) }
        for (trenches, ofTrack) in list where !trenches.isEmpty {
            if let index = trenches.piece(at: p) { return (trenches.pieces[index].floor, trenches.pieces[index].along, ofTrack) }
        }
        return nil
    }

    /// Height plan, phase 3: the ground as it is drawn open to the sky at
    /// scene point (`x`, `z`), for what stands beside the track (a
    /// platform's walls): the drawn ground, and inside a trench no
    /// higher than its floor, the ground there being cut away (decisions
    /// 375 and 834). On a trench's slope that is under what is drawn,
    /// never over it, so a wall down to it leaves no gap.
    mutating func openGround(x: Float, z: Float) -> Float {
        let ground = drawnGround(x: x, z: z)
        guard let cut = cutting(at: Map3DBaseMap.Point(x: Double(x), z: Double(z))) else { return ground }
        return min(ground, cut.floor)
    }

    // MARK: A road's surface

    /// Decision 1051: the surface a road running along `along` (level, or
    /// any way when `nil`) is on at level point `p`, and its height under
    /// the road's own lift (``lift(of:)``): its bed or the drawn ground
    /// (``roadGround(at:along:onDeck:beyond:)``) and how far it is raised
    /// on a deck or lowered into a cutting there
    /// (``roadRise(at:along:onDeck:)``), as the road's own strips add
    /// them. Only a road `onDeck` (a bridge's) is on a bridge's deck.
    mutating func roadSurface(at p: Map3DBaseMap.Point, along: (x: Double, z: Double)?, onDeck: Bool) -> Map3DSurfaces.Surface {
        let bed = state.roadBed.level(at: p, along: along, onDeck: onDeck)
        let ground = bed ?? drawnGround(x: Float(p.x), z: Float(p.z))
        let raised = roadRise(at: p, along: along, onDeck: onDeck)
        let kind: Map3DSurfaces.Kind = raised.onBridge ? .deck : raised.rise < 0 ? .cutting : bed != nil || raised.rise > 0 ? .roadbed : .terrain
        return Map3DSurfaces.Surface(height: ground + raised.rise, kind: kind)
    }
}
