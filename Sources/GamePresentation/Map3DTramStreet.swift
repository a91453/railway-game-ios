import GameCore

// Decision 1055 (RAIL-ROAD-CROSSINGS-2, the height plan's D5): a tram's
// rails lie in the street's surface.
//
// Track is drawn ``Map3DScene/railLift`` (0.85 m) over its own height, so
// its bed's top clears the ground's cover; a road's surface is 0.28 to
// 0.36 m over its bed (``Map3DScene/Builder/lift(of:)``). Where a street
// tram's embedded track ran along inside a road, its rails and paving
// stood half a metre over the asphalt, a kerbed dike down the middle of
// the street (Kumamoto's Line A and B: 0.25 to 1.25 m at most places),
// where the real thing is one surface.
//
// The road gives way (as at a level crossing, decision 263): its bed
// (decision 865) is filled up to the rails' top less the road's own lift
// wherever embedded track on the ground runs along within its lanes, and
// comes down from there along its own line at the bed's ramp. The roads
// that meet it and the carriageway beside it are held up to it by the
// bed's own rules. Only track on the level: where the rails' bed stands
// an embankment's height over the road's (``Map3DRoadBridges/embankment``)
// the profile laid at purchase is what is wrong, and the road is left.
// A bed is only ever filled, so rails lower than the road stay lower.
//
// A street tram not yet bought (the real map's scenery) is drawn after the
// roads are laid, so there the rails give way: on the level in a road's
// lanes they are drawn at its surface (``Map3DScene/Builder/streetTop(at:along:)``).
// Presentation only: nothing of it is in the world or a save.

extension Map3DScene.Builder {
    /// How far off the road's own way embedded track may run and still be
    /// along it: 30 degrees, as a crossing is told from running alongside
    /// (``Map3DCrossings/roadMeetsTrack(sine:viaduct:bed:ground:roadLift:inTrench:)``).
    static let streetRailCosine: Double = 0.86

    /// Decision 1055: the top of the rails of the embedded track on the
    /// ground (not in a tunnel, not on a viaduct) running along `way`
    /// within `reach` metres of level point `p`: the nearest such
    /// track's; `nil` where there is none.
    func streetRail(at p: Map3DBaseMap.Point, along way: (x: Double, z: Double), within reach: Double) -> Float? {
        guard !trackCover.isEmpty else { return nil }
        let cell = Double(Map3DTrackCover.cell)
        let lowColumn = Int(((p.x - reach) / cell).rounded(.down)), highColumn = Int(((p.x + reach) / cell).rounded(.down))
        let lowRow = Int(((p.z - reach) / cell).rounded(.down)), highRow = Int(((p.z + reach) / cell).rounded(.down))
        var best: (distance: Double, rail: Float)?
        for row in lowRow...highRow {
            for column in lowColumn...highColumn {
                for index in trackCover.cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                    let piece = trackCover.pieces[index]
                    guard piece.isEmbedded, !piece.isTunnel, !piece.isViaduct else { continue }
                    let ax = Double(piece.a.x), az = Double(piece.a.z)
                    let dx = Double(piece.b.x) - ax, dz = Double(piece.b.z) - az
                    let squared = dx * dx + dz * dz
                    guard squared > 1e-6 else { continue }
                    let length = squared.squareRoot()
                    guard abs(dx * way.x + dz * way.z) / length >= Self.streetRailCosine else { continue }
                    let share = ((p.x - ax) * dx + (p.z - az) * dz) / squared
                    // Beside the piece itself: the next piece answers past
                    // its end.
                    guard share >= -0.02, share <= 1.02 else { continue }
                    let t = min(max(share, 0), 1)
                    let ex = p.x - (ax + dx * t), ez = p.z - (az + dz * t)
                    let distance = (ex * ex + ez * ez).squareRoot()
                    guard distance <= reach, distance < (best?.distance ?? .infinity) else { continue }
                    best = (distance, piece.a.y + (piece.b.y - piece.a.y) * Float(t))
                }
            }
        }
        return best?.rail
    }

    /// Decision 1055: the height a road's bed is filled to at level point
    /// `p`, running along `way`, so its surface (`lift` over its bed) is
    /// level with the rails of the embedded track along within `reach` of
    /// its middle, its bed `own` there without them; `nil` where no such
    /// track runs, where the rails are no higher than the road already
    /// is, and where they stand an embankment over it.
    func streetRailBed(at p: Map3DBaseMap.Point, along way: (x: Double, z: Double), within reach: Double, lift: Float, own: Float) -> Float? {
        guard let rail = streetRail(at: p, along: way, within: reach) else { return nil }
        let wanted = rail - lift
        guard wanted > own + 0.005, rail - Self.bedDrop - own < Map3DRoadBridges.embankment else { return nil }
        return wanted
    }

    /// Decision 1055: the surface of the road on the ground whose lanes
    /// level point `p` is in, running along `way`: its bed, raised or
    /// lowered as the road is there, and its own lift; `nil` off every
    /// road's lanes, on a bridge's ramp and in a cutting. Where the rails
    /// of a street tram not yet bought are drawn
    /// (``realTrack(_:system:structures:frame:clearOf:)``): the roads are
    /// laid before it, so there the rails give way.
    mutating func streetTop(at p: Map3DBaseMap.Point, along way: (x: Double, z: Double)) -> Float? {
        guard let found = state.roadBed.found(at: p, along: way, onDeck: false, beyond: 0) else { return nil }
        let piece = state.roadBed.pieces[found.piece]
        guard Map3DRoadBridges.nearest(p, piece.points[found.index - 1], piece.points[found.index]).distance <= piece.lanes else { return nil }
        let surface = roadSurface(at: p, along: way, onDeck: false)
        guard surface.kind == .roadbed || surface.kind == .terrain else { return nil }
        return surface.height + piece.lift
    }
}
