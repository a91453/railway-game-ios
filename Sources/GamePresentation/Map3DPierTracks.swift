import GameCore

// Decision 2407: a viaduct's pier keeps off the track under it.
//
// Where one line passes over another (the Shinkansen over the Midosuji Line
// at Shin-Osaka, Keihan over the Osaka Loop Line at Kyobashi, the Hanshin
// Namba Line over it at Nishikujo), the two decks stand a crossing's
// clearance apart, but the upper one's piers stood every span along it
// wherever that fell (decision 407), asked only of the roads (decision
// 1052): on the lower line's rails, with its trains driving through them.
//
// Now a pier is asked of the track under it as of the roads, and gives way
// the same ways (``Map3DScene/Builder/addPiers(_:of:)``): moved along its
// own line, stood to one side, or made a portal over the track. A
// guideway's column (``Map3DScene/Builder/addGuideway(_:kind:guideway:)``)
// is moved along its beam. The company's track on every map; a pier with
// no track under it stands where it did. Presentation only.

enum Map3DPierTracks {
    /// Half the room a train running through needs, seen from above, metres:
    /// half the 3.8 m of a Japanese or Taiwanese conventional line's
    /// structure gauge.
    static let halfGauge: Float = 1.9
    /// How far a pier keeps off the edge of the lower line's own deck,
    /// metres.
    static let besideDeck: Float = 0.2
    /// The room over the lower line's rails a cap hung over them leaves its
    /// trains, metres: a car (``Map3DTrains/carHeight``) and its wire. A
    /// pier whose cap comes lower keeps the cap off the track too, not only
    /// its foot.
    static let headroom: Float = 5.5
    /// How far under a pier's top the rails must lie to be under its deck,
    /// metres: not the rails of a track beside it on its way down.
    static let under: Float = 1
    /// How far along its beam a guideway's column may be moved, as a share
    /// of the metres between two.
    static let guidewaySlide: Float = 0.4

    /// Half of what `piece` takes of the ground under a deck: its deck
    /// where it is on a viaduct itself, a train's room elsewhere.
    static func half(of piece: Map3DTrackCover.Piece) -> Float {
        guard piece.isViaduct else { return halfGauge }
        return max(halfGauge, (piece.markerDeck ?? 0) / 2 + besideDeck)
    }
}

extension Map3DTrackCover {
    /// Decision 2407: whether a box `halfAlong` by `halfAcross` each way
    /// from `p`, its length along level unit `forward`, stands on track in
    /// the open whose rails are under `p`, or on that track's deck. With
    /// `over`, a box hung over the rails no higher than that, which only
    /// the trains' room need clear.
    func standsOnTrack(_ p: Map3DPoint, forward: Map3DPoint, halfAlong: Float, halfAcross: Float, over: Float? = nil) -> Bool {
        guard !pieces.isEmpty else { return false }
        // The widest deck's half (the High Speed Rail's 8.5 m) and the box.
        let reach = max(halfAlong, halfAcross) + 5
        let low = Self.key(x: p.x - reach, z: p.z - reach), high = Self.key(x: p.x + reach, z: p.z + reach)
        for row in low.row...high.row {
            for column in low.column...high.column {
                for index in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                    let piece = pieces[index]
                    guard !piece.isTunnel else { continue }
                    let dx = piece.b.x - piece.a.x, dz = piece.b.z - piece.a.z, squared = dx * dx + dz * dz
                    let share = squared > 0 ? min(max(((p.x - piece.a.x) * dx + (p.z - piece.a.z) * dz) / squared, 0), 1) : 0
                    let rail = piece.a + (piece.b - piece.a) * share
                    guard rail.y < p.y - Map3DPierTracks.under, p.y - rail.y < over ?? .infinity else { continue }
                    let ox = p.x - rail.x, oz = p.z - rail.z, off = (ox * ox + oz * oz).squareRoot()
                    // The box's reach towards the track, as
                    // ``Map3DPierRoads/depth(of:forward:halfAlong:halfAcross:)``.
                    var reach = max(halfAlong, halfAcross)
                    if off > 1e-4 {
                        let nx = ox / off, nz = oz / off
                        reach = abs(nx * forward.x + nz * forward.z) * halfAlong + abs(nz * forward.x - nx * forward.z) * halfAcross
                    }
                    if off < (over == nil ? Map3DPierTracks.half(of: piece) : Map3DPierTracks.halfGauge) + reach { return true }
                }
            }
        }
        return false
    }
}

extension Map3DViaduct.Pier {
    /// Decision 2407: half its cap (its head, on a column) along the line
    /// and across it, metres, under tracks `spread` apart, `foot` its foot
    /// (``foot(spread:tracks:columnHeight:)``), as ``Map3DScene/Builder/addPiers(_:of:)``
    /// draws it.
    func cap(along capAlong: Float, spread: Float, tracks: Int, foot: (along: Float, across: Float)) -> (along: Float, across: Float) {
        let across: Float = switch self {
        case let .wall(_, wide, cap): (max(cap, wide) + spread) / 2
        case let .column(_, _, head): (head + Self.widening(spread: spread, tracks: tracks)) / 2
        case let .round(_, cap): (cap + spread) / 2
        }
        return (max(capAlong / 2, foot.along), max(across, foot.across))
    }
}

extension Map3DScene.Builder {
    /// Decision 2407: whether a pier under `top` (its girders' bottom), its
    /// column `aside` metres across from it, stands on track under its
    /// deck, or hangs its cap in the way of that track's trains.
    func pierStandsOnTrack(_ top: Map3DPoint, forward: Map3DPoint, across: Map3DPoint, aside: Float = 0,
                           foot: (along: Float, across: Float), cap: (along: Float, across: Float), capDepth: Float) -> Bool {
        trackCover.standsOnTrack(top + across * aside, forward: forward, halfAlong: foot.along, halfAcross: foot.across)
            || trackCover.standsOnTrack(top, forward: forward, halfAlong: cap.along, halfAcross: cap.across + abs(aside),
                                        over: capDepth + Map3DPierTracks.headroom)
    }

    /// Decision 2407: how far along `path`, a guideway's beam, the column
    /// asked for at `distance` stands: there, or the nearest place either
    /// way off the track under it; there too where none is near.
    func guidewaySupport(at distance: Float, along path: Map3DStreetLife.Path, of kind: Map3DGuideway.Kind) -> Float {
        let size: (across: Float, along: Float) = kind == .suspended
            ? (Map3DGuideway.portalHalfSpan * 2 + Map3DGuideway.portalLeg, Map3DGuideway.portalLeg) : Map3DGuideway.column(of: kind)
        func isClear(_ distance: Float) -> Bool {
            let at = path.at(distance)
            guard let forward = Map3DPoint(at.along.x, 0, at.along.z).normalized else { return true }
            return !trackCover.standsOnTrack(at.point, forward: forward, halfAlong: size.along / 2, halfAcross: size.across / 2)
        }
        guard !isClear(distance) else { return distance }
        var moved: Float = 0.5
        while moved <= kind.supportSpacing * Map3DPierTracks.guidewaySlide {
            for place in [distance + moved, distance - moved] where place >= 0 && place <= path.length && isClear(place) { return place }
            moved += 0.5
        }
        return distance
    }
}
